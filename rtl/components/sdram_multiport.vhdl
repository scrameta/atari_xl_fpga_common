---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.sdram_pkg.all;

-- SDRAM controller with several ports, that uses all 4 banks and keeps a row open in each of them.
-- See sdram_pkg for how to use a port. 16-bit SDRAM, cas latency 3.
--
-- CLK_SDRAM is exactly twice CLK_SYSTEM, from the same PLL. All decisions are made on CLK_SYSTEM, and each of
-- its clocks has room for two SDRAM commands:
-- * slot a, the first half: a read or write. The burst length is 2, so its data takes exactly one CLK_SYSTEM,
--   and one can start in every clock.
-- * slot b, the second half: an activate or precharge for another bank, while the data flows. When there
--   is no read or write these can be in slot a too.
-- Reads and writes are chosen again each clock, so a port with priority gets in between the words of another
-- port's burst.
--
-- Priority: port 0 always goes first, as the Atari's cycles can't wait. Then the others in order, but one that
-- waits longer than its max_wait goes before the rest of them.
--
-- Refresh: these are counted when due. They are done when REFRESH is on (antic's refresh cycle, when the 6502
-- is stopped), when no port wants anything, or when 8 are due and port 0 wants nothing. At 12 they are forced.
--
-- The commands go from the decision straight to registers on CLK_SDRAM. They have a whole CLK_SYSTEM for
-- that, but the timing analysis has to be told, see sdram_multiport.sdc. With fast_command=0 there is a register
-- in between: it needs no exception, and all reads take one CLK_SYSTEM more.
--
-- The parts:
-- * sdram_port, one for each port: its requests and how long they wait
-- * sdram_bank, one for each bank: its open row and timers
-- * sdram_arbiter: which port and which bank have the commands of this clock
-- * sdram_refresh and sdram_init
-- * sdram_pins: the registers on CLK_SDRAM
ENTITY sdram_multiport IS
GENERIC
(
	ports : positive := 4;
	row_width : natural := 13;      -- 32MB: 13 and 9. 8MB: 12 and 8
	column_width : natural := 9;
	fast_command : natural := 1;
	max_wait : sdram_natural_array := (0=>32,1=>32,2=>32,3=>32); -- in CLK_SYSTEM, up to 255, one for each port. Not used for port 0

	-- The slowest of Samsung K4S561632E-75, ISSI IS42S16160J-6 and -7
	sdram_khz : natural := 115000;
	t_rcd_ns : natural := 20;
	t_rp_ns : natural := 20;
	t_ras_ns : natural := 45;
	t_rc_ns : natural := 65;
	t_rfc_ns : natural := 70;
	t_rrd_ns : natural := 15;
	t_refresh_ns : natural := 7800; -- 64ms/8192
	t_powerup_us : natural := 200
);
PORT
(
	CLK_SYSTEM : IN STD_LOGIC;
	CLK_SDRAM : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	REQ : IN sdram_request_array(0 to ports-1);
	RSP : OUT sdram_response_array(0 to ports-1);
	REFRESH : IN STD_LOGIC;          -- now is a good time
	READY : OUT STD_LOGIC;           -- the SDRAM is initialised

	SDRAM_ADDR : OUT STD_LOGIC_VECTOR(row_width-1 downto 0);
	SDRAM_DQ : INOUT STD_LOGIC_VECTOR(15 downto 0);
	SDRAM_BA0 : OUT STD_LOGIC;
	SDRAM_BA1 : OUT STD_LOGIC;
	SDRAM_CKE : OUT STD_LOGIC;
	SDRAM_CS_N : OUT STD_LOGIC;
	SDRAM_RAS_N : OUT STD_LOGIC;
	SDRAM_CAS_N : OUT STD_LOGIC;
	SDRAM_WE_N : OUT STD_LOGIC;
	SDRAM_ldqm : OUT STD_LOGIC;
	SDRAM_udqm : OUT STD_LOGIC
);
END sdram_multiport;

ARCHITECTURE vhdl OF sdram_multiport IS
	-- time in clocks of CLK_SDRAM
	function ticks(ns : natural) return natural is
	begin
		return (ns*(sdram_khz/1000)+999)/1000;
	end;
	constant t_write_pre : natural := 1+2;  -- write to precharge: the last data is 1 later, then tRDL=2
	constant t_read_write : natural := 6;   -- read to write, so that the SDRAM is off the bus
	constant refresh_clocks : natural := (t_refresh_ns*(sdram_khz/1000))/2000;
	constant powerup_clocks : natural := t_powerup_us*(sdram_khz/2000+1);

	-- ports
	signal head : sdram_request_array(0 to ports-1);
	signal following : sdram_request_array(0 to ports-1);
	signal aged : std_logic_vector(ports-1 downto 0);
	signal port_ready : std_logic_vector(ports-1 downto 0);
	signal any_waits : std_logic;

	-- banks
	signal row_open : std_logic_vector(3 downto 0);
	signal rows : sdram_row_array(0 to 3);
	signal bank_column_ready : std_logic_vector(3 downto 0);
	signal bank_row_ready : std_logic_vector(3 downto 0);
	signal bank_row_late : std_logic_vector(3 downto 0);
	signal bank_precharge_ready : std_logic_vector(3 downto 0);
	signal bank_activate_ready : std_logic_vector(3 downto 0);
	signal bank_write : std_logic_vector(3 downto 0);

	-- timers for all banks
	signal rrd_zero, rrd_one : std_logic;             -- until an activate, after an activate
	signal rrd_value : std_logic_vector(3 downto 0);
	signal write_ready : std_logic;                   -- until a write, after a read

	-- the choice of this clock
	signal column_port : std_logic_vector(ports-1 downto 0);
	signal column_bank : std_logic_vector(3 downto 0);
	signal column_any : std_logic;
	signal column_request : sdram_request_t;
	signal column_read : std_logic;
	signal column_write : std_logic;
	signal row_bank : std_logic_vector(3 downto 0);
	signal row_any : std_logic;
	signal row_addr : std_logic_vector(12 downto 0);
	signal row_slot : std_logic;
	signal row_activate : std_logic;

	-- refresh and initialisation
	signal stop : std_logic;
	signal refresh_go : std_logic;
	signal refresh_now : std_logic;
	signal precharge_all : std_logic;
	signal init_busy : std_logic;
	signal init_command : sdram_command_t;

	-- commands
	signal column_command : sdram_command_t;
	signal row_command : sdram_command_t;
	signal a_reg, a_next, a_out : sdram_command_t;
	signal b_reg, b_next, b_out : sdram_command_t;
	signal write_a_reg, write_a_next, write_a_out : sdram_write_t;

	-- reads on their way: the port of each
	signal read1_reg, read1_next : std_logic_vector(ports-1 downto 0);
	signal read2_reg, read2_next : std_logic_vector(ports-1 downto 0);
	signal read3_reg, read3_next : std_logic_vector(ports-1 downto 0);
	signal read4_reg, read4_next : std_logic_vector(ports-1 downto 0); -- only with fast_command=0
	signal rvalid_reg, rvalid_next : std_logic_vector(ports-1 downto 0);
	signal rdata_reg, rdata_next : std_logic_vector(31 downto 0);

	function encode(v : std_logic_vector(3 downto 0)) return std_logic_vector is
	begin
		return (v(3) or v(2))&(v(3) or v(1));
	end;
	function any(v : std_logic_vector(3 downto 0)) return std_logic is
	begin
		return v(3) or v(2) or v(1) or v(0);
	end;
BEGIN
	assert max_wait'length>=ports report "sdram_multiport: max_wait needs a value for each port" severity failure;
	assert refresh_clocks<=1023 and powerup_clocks<=65535 report "sdram_multiport: a time is too long" severity failure;

	-- register
	process(CLK_SYSTEM,RESET_N)
	begin
		if (RESET_N='0') then
			a_reg <= sdram_command_none;
			b_reg <= sdram_command_none;
			write_a_reg <= sdram_write_none;
			read1_reg <= (others=>'0');
			read2_reg <= (others=>'0');
			read3_reg <= (others=>'0');
			read4_reg <= (others=>'0');
			rvalid_reg <= (others=>'0');
			rdata_reg <= (others=>'0');
		elsif (CLK_SYSTEM'event and CLK_SYSTEM='1') then
			a_reg <= a_next;
			b_reg <= b_next;
			write_a_reg <= write_a_next;
			read1_reg <= read1_next;
			read2_reg <= read2_next;
			read3_reg <= read3_next;
			read4_reg <= read4_next;
			rvalid_reg <= rvalid_next;
			rdata_reg <= rdata_next;
		end if;
	end process;

	port_queue : for i in 0 to ports-1 generate
		queue : entity work.sdram_port
		GENERIC MAP
		(
			max_wait => max_wait(max_wait'low+i)
		)
		PORT MAP
		(
			CLK => CLK_SYSTEM,
			RESET_N => RESET_N,
			REQ => REQ(i),
			READY => port_ready(i),
			GRANT => column_port(i),
			HEAD => head(i),
			FOLLOWING => following(i),
			AGED => aged(i)
		);

		RSP(i).ready <= port_ready(i);
		RSP(i).rvalid <= rvalid_reg(i);
		RSP(i).rdata <= rdata_reg;
	end generate;

	bank_state : for b in 0 to 3 generate
		bank : entity work.sdram_bank
		GENERIC MAP
		(
			t_rcd => ticks(t_rcd_ns),
			t_rp => ticks(t_rp_ns),
			t_ras => ticks(t_ras_ns),
			t_rc => ticks(t_rc_ns),
			t_rfc => ticks(t_rfc_ns),
			t_write_pre => t_write_pre
		)
		PORT MAP
		(
			CLK => CLK_SYSTEM,
			RESET_N => RESET_N,
			ROW_CHANGE => row_bank(b),
			ROW_SLOT => row_slot,
			ROW_ADDR => row_addr,
			COLUMN_WRITE => bank_write(b),
			PRECHARGE_ALL => precharge_all,
			REFRESH => refresh_now,
			RRD_ZERO => rrd_zero,
			RRD_ONE => rrd_one,
			ROW_OPEN => row_open(b),
			ROW => rows(b),
			COLUMN_READY => bank_column_ready(b),
			ROW_READY => bank_row_ready(b),
			ROW_LATE => bank_row_late(b),
			PRECHARGE_READY => bank_precharge_ready(b),
			ACTIVATE_READY => bank_activate_ready(b)
		);

		bank_write(b) <= column_bank(b) and column_write;
	end generate;

	rrd_value <= sdram_left(ticks(t_rrd_ns),1) when row_slot='1' else sdram_left(ticks(t_rrd_ns),0);

	rrd_timer : entity work.sdram_timer
	PORT MAP(CLK=>CLK_SYSTEM, RESET_N=>RESET_N, LOAD=>row_activate, LOAD_VALUE=>rrd_value, ZERO=>rrd_zero, ONE=>rrd_one);

	write_timer : entity work.sdram_timer
	PORT MAP(CLK=>CLK_SYSTEM, RESET_N=>RESET_N, LOAD=>column_read, LOAD_VALUE=>sdram_left(t_read_write,0), ZERO=>write_ready, ONE=>open);

	-- choose the commands of this clock
	stop <= refresh_go or init_busy;

	arbiter : entity work.sdram_arbiter
	GENERIC MAP
	(
		ports => ports,
		row_width => row_width,
		column_width => column_width
	)
	PORT MAP
	(
		STOP => stop,
		HEAD => head,
		FOLLOWING => following,
		AGED => aged,
		ROW_OPEN => row_open,
		ROWS => rows,
		COLUMN_READY => bank_column_ready,
		ROW_READY => bank_row_ready,
		WRITE_READY => write_ready,
		COLUMN_PORT => column_port,
		COLUMN_BANK => column_bank,
		ROW_BANK => row_bank,
		ROW_ADDR => row_addr
	);

	-- read or write: the request of the port that was chosen
	process(head,column_port)
	begin
		column_request <= head(0);
		for i in 1 to ports-1 loop
			if (column_port(i)='1') then
				column_request <= head(i);
			end if;
		end loop;
	end process;

	column_any <= any(column_bank);
	column_read <= column_any and not(column_request.write);
	column_write <= column_any and column_request.write;

	column_command.command <= sdram_command_write when column_request.write='1' else sdram_command_read;
	column_command.ba <= encode(column_bank);
	column_command.addr <= std_logic_vector(resize(unsigned(column_request.addr(column_width downto 2)&'0'),13));

	write_a_next.enable <= column_write;
	write_a_next.data <= column_request.data;
	write_a_next.be <= column_request.be;

	-- activate or precharge: in the second half if there is a read or write, or if the bank isn't ready before
	row_any <= any(row_bank);
	row_activate <= any(row_bank and not(row_open));
	row_slot <= column_any or any(row_bank and bank_row_late);

	row_command.command <= sdram_command_activate when row_activate='1' else sdram_command_precharge;
	row_command.ba <= encode(row_bank);
	row_command.addr <= row_addr when row_activate='1' else (others=>'0');

	-- refresh: close all banks, then refresh
	any_waits_or : process(head)
		variable waits : std_logic;
	begin
		waits := '0';
		for i in 0 to ports-1 loop
			waits := waits or head(i).valid;
		end loop;
		any_waits <= waits;
	end process;

	refresh_control : entity work.sdram_refresh
	GENERIC MAP
	(
		refresh_clocks => refresh_clocks
	)
	PORT MAP
	(
		CLK => CLK_SYSTEM,
		RESET_N => RESET_N,
		INIT => init_busy,
		HINT => REFRESH,
		ATARI_WAITS => head(0).valid,
		ANY_WAITS => any_waits,
		GO => refresh_go,
		DONE => refresh_now
	);

	precharge_all <= '1' when refresh_go='1' and row_open/="0000" and bank_precharge_ready="1111" else '0';
	refresh_now <= '1' when refresh_go='1' and row_open="0000" and bank_activate_ready="1111" else '0';

	initialise : entity work.sdram_init
	GENERIC MAP
	(
		powerup_clocks => powerup_clocks
	)
	PORT MAP
	(
		CLK => CLK_SYSTEM,
		RESET_N => RESET_N,
		BUSY => init_busy,
		COMMAND => init_command
	);

	READY <= not(init_busy);

	-- slot a. At most one of these is on
	process(init_busy,init_command,precharge_all,refresh_now,column_any,column_command,row_any,row_slot,row_command)
	begin
		a_next <= sdram_command_none;
		if (init_busy='1') then
			a_next <= init_command;
		elsif (precharge_all='1') then
			a_next.command <= sdram_command_precharge;
			a_next.addr(10) <= '1';
		elsif (refresh_now='1') then
			a_next.command <= sdram_command_refresh;
		elsif (column_any='1') then
			a_next <= column_command;
		elsif (row_any='1' and row_slot='0') then
			a_next <= row_command;
		end if;
	end process;

	-- slot b
	b_next <= row_command when (row_any and row_slot)='1' else sdram_command_none;

	-- fast_command=0: through a register, so the data comes a clock later
	fast : if fast_command=1 generate
		a_out <= a_next;
		b_out <= b_next;
		write_a_out <= write_a_next;
		rvalid_next <= read3_reg;
	end generate;
	slow : if fast_command/=1 generate
		a_out <= a_reg;
		b_out <= b_reg;
		write_a_out <= write_a_reg;
		rvalid_next <= read4_reg;
	end generate;

	-- the port of each read, until its data comes
	read1_next <= column_port when column_read='1' else (others=>'0');
	read2_next <= read1_reg;
	read3_next <= read2_reg;
	read4_next <= read3_reg;

	pins : entity work.sdram_pins
	GENERIC MAP
	(
		row_width => row_width
	)
	PORT MAP
	(
		CLK_SYSTEM => CLK_SYSTEM,
		CLK_SDRAM => CLK_SDRAM,
		RESET_N => RESET_N,
		COMMAND_A => a_out,
		COMMAND_B => b_out,
		WRITE_A => write_a_out,
		READ_DATA => rdata_next,
		SDRAM_ADDR => SDRAM_ADDR,
		SDRAM_DQ => SDRAM_DQ,
		SDRAM_BA0 => SDRAM_BA0,
		SDRAM_BA1 => SDRAM_BA1,
		SDRAM_CKE => SDRAM_CKE,
		SDRAM_CS_N => SDRAM_CS_N,
		SDRAM_RAS_N => SDRAM_RAS_N,
		SDRAM_CAS_N => SDRAM_CAS_N,
		SDRAM_WE_N => SDRAM_WE_N,
		SDRAM_ldqm => SDRAM_ldqm,
		SDRAM_udqm => SDRAM_udqm
	);
END vhdl;

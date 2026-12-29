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
	constant t_rcd : natural := ticks(t_rcd_ns);
	constant t_rp : natural := ticks(t_rp_ns);
	constant t_ras : natural := ticks(t_ras_ns);
	constant t_rc : natural := ticks(t_rc_ns);
	constant t_rfc : natural := ticks(t_rfc_ns);
	constant t_rrd : natural := ticks(t_rrd_ns);
	constant t_read_pre : natural := 2;     -- read to precharge, without losing data
	constant t_write_pre : natural := 1+2;  -- write to precharge: the last data is 1 later, then tRDL=2
	constant t_read_write : natural := 6;   -- read to write, so that the SDRAM is off the bus
	constant t_mrs : natural := 2;
	constant refresh_clocks : natural := (t_refresh_ns*(sdram_khz/1000))/2000;
	constant powerup_clocks : natural := t_powerup_us*(sdram_khz/2000+1);

	subtype timer_t is natural range 0 to 15;
	type timer_array is array(0 to 3) of timer_t;

	-- a command in slot s (0=a,1=b) that needs t: what is left at slot a of the next clock
	function left_after(t : natural; s : natural) return timer_t is
	begin
		if (t+s>2) then
			return t+s-2;
		end if;
		return 0;
	end;
	function later(a : timer_t; b : timer_t) return timer_t is
	begin
		if (a>b) then
			return a;
		end if;
		return b;
	end;
	function to_sl(b : boolean) return std_logic is
	begin
		if (b) then
			return '1';
		end if;
		return '0';
	end;

	-- RAS_n,CAS_n,WE_n
	constant command_nop : std_logic_vector(2 downto 0) := "111";
	constant command_read : std_logic_vector(2 downto 0) := "101";
	constant command_write : std_logic_vector(2 downto 0) := "100";
	constant command_activate : std_logic_vector(2 downto 0) := "011";
	constant command_precharge : std_logic_vector(2 downto 0) := "010";
	constant command_refresh : std_logic_vector(2 downto 0) := "001";
	constant command_mode : std_logic_vector(2 downto 0) := "000";

	type command_t is record
		command : std_logic_vector(2 downto 0);
		ba : std_logic_vector(1 downto 0);
		addr : std_logic_vector(12 downto 0);
	end record;
	constant command_none : command_t := (command=>command_nop, ba=>"00", addr=>(others=>'0'));

	type write_t is record
		enable : std_logic;
		data : std_logic_vector(31 downto 0);
		be : std_logic_vector(3 downto 0);
	end record;
	constant write_none : write_t := (enable=>'0', data=>(others=>'0'), be=>"0000");

	-- address: bank & row & column & byte
	subtype row_t is std_logic_vector(row_width-1 downto 0);
	type row_array is array(0 to 3) of row_t;
	constant row_low : natural := column_width+1;
	constant bank_low : natural := column_width+1+row_width;
	function row_of(a : std_logic_vector(24 downto 2)) return row_t is
	begin
		return a(row_low+row_width-1 downto row_low);
	end;
	function bank_of(a : std_logic_vector(24 downto 2)) return natural is
	begin
		return to_integer(unsigned(a(bank_low+1 downto bank_low)));
	end;

	-- each port has the request being done, and the next one
	signal head_reg, head_next : sdram_request_array(0 to ports-1);
	signal wait_reg, wait_next : sdram_request_array(0 to ports-1);
	type beat_array is array(0 to ports-1) of unsigned(2 downto 0);
	signal beat_reg, beat_next : beat_array;
	type age_array is array(0 to ports-1) of unsigned(7 downto 0);
	signal age_reg, age_next : age_array;
	signal aged_reg, aged_next : std_logic_vector(ports-1 downto 0);

	-- banks
	signal open_reg, open_next : std_logic_vector(3 downto 0);
	signal row_reg, row_next : row_array;
	signal col_wait_reg, col_wait_next : timer_array;  -- until a read or write
	signal act_wait_reg, act_wait_next : timer_array;  -- until an activate, or a refresh
	signal pre_wait_reg, pre_wait_next : timer_array;  -- until a precharge
	signal rrd_wait_reg, rrd_wait_next : timer_t;      -- until an activate of any bank
	signal write_wait_reg, write_wait_next : timer_t;  -- until a write, after a read

	-- refresh
	signal refresh_count_reg, refresh_count_next : natural range 0 to refresh_clocks;
	signal refresh_due_reg, refresh_due_next : natural range 0 to 15;
	signal refresh_go_reg, refresh_go_next : std_logic;

	-- initialisation
	signal init_reg, init_next : std_logic;
	signal init_count_reg, init_count_next : natural range 0 to powerup_clocks+127;

	-- commands
	signal a_next, a_reg, a_out : command_t;
	signal b_next, b_reg, b_out : command_t;
	signal write_a_next, write_a_reg, write_a_out : write_t;

	-- reads on their way
	constant pipe_length : natural := 4-fast_command;
	type pipe_t is array(0 to pipe_length-1) of std_logic_vector(ports-1 downto 0);
	signal pipe_reg : pipe_t;
	signal read_port_next : std_logic_vector(ports-1 downto 0);
	signal rvalid_reg : std_logic_vector(ports-1 downto 0);
	signal rdata_reg : std_logic_vector(31 downto 0);

	-- CLK_SDRAM
	signal toggle_reg : std_logic;
	signal toggle_fast_reg : std_logic;
	signal second_reg : std_logic;                     -- the next edge is also one of CLK_SYSTEM
	signal pin_reg : command_t;
	signal b_second_reg : command_t;
	signal cke_reg : std_logic;
	signal cs_n_reg : std_logic;
	signal dqm_reg : std_logic_vector(1 downto 0);
	signal dqm_second_reg : std_logic_vector(1 downto 0);
	signal dq_out_reg : std_logic_vector(15 downto 0);
	signal dq_second_reg : std_logic_vector(15 downto 0);
	signal dq_output_reg : std_logic;
	signal dq_in_reg : std_logic_vector(15 downto 0);
	signal dq_in_last_reg : std_logic_vector(15 downto 0);
BEGIN
	assert max_wait'length>=ports report "sdram_multiport: max_wait needs a value for each port" severity failure;

	-- register
	process(CLK_SYSTEM,RESET_N)
	begin
		if (RESET_N='0') then
			head_reg <= (others=>sdram_request_none);
			wait_reg <= (others=>sdram_request_none);
			beat_reg <= (others=>(others=>'0'));
			age_reg <= (others=>(others=>'0'));
			aged_reg <= (others=>'0');
			open_reg <= (others=>'0');
			row_reg <= (others=>(others=>'0'));
			col_wait_reg <= (others=>0);
			act_wait_reg <= (others=>0);
			pre_wait_reg <= (others=>0);
			rrd_wait_reg <= 0;
			write_wait_reg <= 0;
			refresh_count_reg <= 0;
			refresh_due_reg <= 0;
			refresh_go_reg <= '0';
			init_reg <= '1';
			init_count_reg <= 0;
			a_reg <= command_none;
			b_reg <= command_none;
			write_a_reg <= write_none;
			pipe_reg <= (others=>(others=>'0'));
			rvalid_reg <= (others=>'0');
			rdata_reg <= (others=>'0');
			toggle_reg <= '0';
		elsif (CLK_SYSTEM'event and CLK_SYSTEM='1') then
			head_reg <= head_next;
			wait_reg <= wait_next;
			beat_reg <= beat_next;
			age_reg <= age_next;
			aged_reg <= aged_next;
			open_reg <= open_next;
			row_reg <= row_next;
			col_wait_reg <= col_wait_next;
			act_wait_reg <= act_wait_next;
			pre_wait_reg <= pre_wait_next;
			rrd_wait_reg <= rrd_wait_next;
			write_wait_reg <= write_wait_next;
			refresh_count_reg <= refresh_count_next;
			refresh_due_reg <= refresh_due_next;
			refresh_go_reg <= refresh_go_next;
			init_reg <= init_next;
			init_count_reg <= init_count_next;
			a_reg <= a_next;
			b_reg <= b_next;
			write_a_reg <= write_a_next;
			pipe_reg(0) <= read_port_next;
			for i in 1 to pipe_length-1 loop
				pipe_reg(i) <= pipe_reg(i-1);
			end loop;
			rvalid_reg <= pipe_reg(pipe_length-1);
			rdata_reg <= dq_in_reg&dq_in_last_reg;
			toggle_reg <= not(toggle_reg);
		end if;
	end process;

	-- choose the commands of this clock
	process(REQ,REFRESH,head_reg,wait_reg,beat_reg,age_reg,aged_reg,open_reg,row_reg,
		col_wait_reg,act_wait_reg,pre_wait_reg,rrd_wait_reg,write_wait_reg,
		refresh_count_reg,refresh_due_reg,refresh_go_reg,init_reg,init_count_reg)
		variable bank : natural range 0 to 3;
		variable hit : std_logic_vector(ports-1 downto 0);       -- the row is open
		variable ready_col : std_logic_vector(ports-1 downto 0); -- and the read or write can be now
		variable turning : std_logic;                            -- a write waits for the bus
		variable next_word : unsigned(2 downto 0);
		variable wanted : std_logic;
		variable claimed : std_logic_vector(3 downto 0);         -- banks that a port before this one works on
		variable found : std_logic;
		variable port_col : natural range 0 to ports-1;
		variable col_found : std_logic;
		variable row_found : std_logic;
		variable row_bank : natural range 0 to 3;
		variable row_slot : natural range 0 to 1;
		variable row_command : command_t;
		variable refreshing : std_logic;
		variable refresh_done : std_logic;
		variable busy : std_logic;
		variable last : std_logic;
		variable column : std_logic_vector(12 downto 0);
	begin
		head_next <= head_reg;
		wait_next <= wait_reg;
		beat_next <= beat_reg;
		open_next <= open_reg;
		row_next <= row_reg;
		refresh_go_next <= refresh_go_reg;
		init_next <= init_reg;
		init_count_next <= init_count_reg;

		a_next <= command_none;
		b_next <= command_none;
		write_a_next <= write_none;
		read_port_next <= (others=>'0');

		for b in 0 to 3 loop
			col_wait_next(b) <= left_after(col_wait_reg(b),0);
			act_wait_next(b) <= left_after(act_wait_reg(b),0);
			pre_wait_next(b) <= left_after(pre_wait_reg(b),0);
		end loop;
		rrd_wait_next <= left_after(rrd_wait_reg,0);
		write_wait_next <= left_after(write_wait_reg,0);

		busy := '0';
		for i in 0 to ports-1 loop
			bank := bank_of(head_reg(i).addr);
			hit(i) := head_reg(i).valid and open_reg(bank) and to_sl(row_reg(bank)=row_of(head_reg(i).addr));
			ready_col(i) := hit(i) and to_sl(col_wait_reg(bank)=0)
				and (not(head_reg(i).write) or to_sl(write_wait_reg=0));
			busy := busy or head_reg(i).valid;
		end loop;

		refreshing := refresh_go_reg or init_reg;
		refresh_done := '0';

		-- read or write
		col_found := '0';
		port_col := 0;
		turning := '0';
		claimed := (others=>'0');
		for pass in 0 to 1 loop
			for i in 0 to ports-1 loop
				bank := bank_of(head_reg(i).addr);
				if (col_found='0' and turning='0' and refreshing='0' and head_reg(i).valid='1' and (aged_reg(i)='1' or i=0 or pass=1)) then
					if (hit(i)='0') then
						claimed(bank) := '1'; -- it needs another row here, so the ports after it must not keep this one open
					elsif (claimed(bank)='1') then
						null;
					elsif (ready_col(i)='1') then
						col_found := '1';
						port_col := i;
					elsif (head_reg(i).write='1' and write_wait_reg/=0) then
						turning := '1'; -- reads of the ports after it would keep it waiting
					end if;
				end if;
			end loop;
		end loop;

		last := '0';
		if (col_found='1') then
			bank := bank_of(head_reg(port_col).addr);
			column := (others=>'0');
			column(column_width-1 downto 0) := head_reg(port_col).addr(column_width downto 2)&'0';
			a_next.ba <= std_logic_vector(to_unsigned(bank,2));
			a_next.addr <= column;
			if (head_reg(port_col).write='1') then
				a_next.command <= command_write;
				write_a_next <= (enable=>'1', data=>head_reg(port_col).data, be=>head_reg(port_col).be);
				pre_wait_next(bank) <= later(left_after(pre_wait_reg(bank),0),left_after(t_write_pre,0));
				last := '1';
			else
				a_next.command <= command_read;
				read_port_next(port_col) <= '1';
				pre_wait_next(bank) <= later(left_after(pre_wait_reg(bank),0),left_after(t_read_pre,0));
				write_wait_next <= left_after(t_read_write,0);
				last := to_sl(beat_reg(port_col)=unsigned(head_reg(port_col).len));
				beat_next(port_col) <= beat_reg(port_col)+1;
				-- next word, wrapped
				next_word := unsigned(head_reg(port_col).addr(4 downto 2))+1;
				for i in 0 to 2 loop
					if (head_reg(port_col).len(i)='1') then
						head_next(port_col).addr(2+i) <= next_word(i);
					end if;
				end loop;
			end if;
		end if;

		-- activate or precharge: first for the requests being done, then for those after them
		row_found := '0';
		row_bank := 0;
		row_slot := 0;
		row_command := command_none;
		if (col_found='1') then
			row_slot := 1;
		end if;
		claimed := (others=>'0');
		for pass in 0 to 2 loop
			for i in 0 to ports-1 loop
				if (pass<2) then
					bank := bank_of(head_reg(i).addr);
					wanted := head_reg(i).valid and to_sl((aged_reg(i)='1' or i=0)=(pass=0));
					found := hit(i);
				else
					bank := bank_of(wait_reg(i).addr);
					wanted := wait_reg(i).valid;
					found := open_reg(bank) and to_sl(row_reg(bank)=row_of(wait_reg(i).addr));
				end if;
				if (wanted='1' and claimed(bank)='0') then
					claimed(bank) := '1'; -- who comes later must not close it again
					if (found='0' and row_found='0' and refreshing='0' and (col_found='0' or bank_of(head_reg(port_col).addr)/=bank)) then
						if (open_reg(bank)='1') then
							if (pre_wait_reg(bank)<=1) then
								row_found := '1';
								if (pre_wait_reg(bank)=1) then
									row_slot := 1;
								end if;
								row_command.command := command_precharge;
							end if;
						else
							if (act_wait_reg(bank)<=1 and rrd_wait_reg<=1) then
								row_found := '1';
								if (act_wait_reg(bank)=1 or rrd_wait_reg=1) then
									row_slot := 1;
								end if;
								row_command.command := command_activate;
								if (pass<2) then
									row_command.addr(row_width-1 downto 0) := row_of(head_reg(i).addr);
								else
									row_command.addr(row_width-1 downto 0) := row_of(wait_reg(i).addr);
								end if;
							end if;
						end if;
						if (row_found='1') then
							row_bank := bank;
						end if;
					end if;
				end if;
			end loop;
		end loop;

		if (row_found='1') then
			row_command.ba := std_logic_vector(to_unsigned(row_bank,2));
			if (row_slot=0) then
				a_next <= row_command;
			else
				b_next <= row_command;
			end if;
			if (row_command.command=command_activate) then
				open_next(row_bank) <= '1';
				row_next(row_bank) <= row_command.addr(row_width-1 downto 0);
				col_wait_next(row_bank) <= left_after(t_rcd,row_slot);
				pre_wait_next(row_bank) <= left_after(t_ras,row_slot);
				act_wait_next(row_bank) <= left_after(t_rc,row_slot);
				rrd_wait_next <= left_after(t_rrd,row_slot);
			else
				open_next(row_bank) <= '0';
				act_wait_next(row_bank) <= later(left_after(act_wait_reg(row_bank),0),left_after(t_rp,row_slot));
			end if;
		end if;

		-- refresh: close all banks, then refresh
		if (refresh_go_reg='1') then
			if (open_reg/="0000") then
				if (pre_wait_reg(0)=0 and pre_wait_reg(1)=0 and pre_wait_reg(2)=0 and pre_wait_reg(3)=0) then
					a_next.command <= command_precharge;
					a_next.addr(10) <= '1';
					open_next <= (others=>'0');
					for b in 0 to 3 loop
						act_wait_next(b) <= later(left_after(act_wait_reg(b),0),left_after(t_rp,0));
					end loop;
				end if;
			elsif (act_wait_reg(0)=0 and act_wait_reg(1)=0 and act_wait_reg(2)=0 and act_wait_reg(3)=0) then
				a_next.command <= command_refresh;
				act_wait_next <= (others=>left_after(t_rfc,0));
				refresh_done := '1';
				refresh_go_next <= '0';
			end if;
		elsif (init_reg='0') then
			-- never while port 0 waits, unless it leaves no time at all. So at most one refresh is in its way
			if (refresh_due_reg>=12 or (head_reg(0).valid='0' and
				(refresh_due_reg>=8 or (refresh_due_reg>=1 and REFRESH='1') or (refresh_due_reg>=2 and busy='0')))) then
				refresh_go_next <= '1';
			end if;
		end if;

		-- count the refreshes that are due
		refresh_due_next <= refresh_due_reg;
		if (refresh_count_reg=refresh_clocks-1) then
			refresh_count_next <= 0;
			if (refresh_done='0' and refresh_due_reg/=15) then
				refresh_due_next <= refresh_due_reg+1;
			end if;
		else
			refresh_count_next <= refresh_count_reg+1;
			if (refresh_done='1') then
				refresh_due_next <= refresh_due_reg-1;
			end if;
		end if;

		-- initialisation: wait, precharge all, 8 refreshes, mode
		if (init_reg='1') then
			refresh_count_next <= 0;
			refresh_due_next <= 0;
			init_count_next <= init_count_reg+1;
			if (init_count_reg=powerup_clocks) then
				a_next.command <= command_precharge;
				a_next.addr(10) <= '1';
			end if;
			for i in 1 to 8 loop
				if (init_count_reg=powerup_clocks+8*i) then
					a_next.command <= command_refresh;
				end if;
			end loop;
			if (init_count_reg=powerup_clocks+80) then
				a_next.command <= command_mode;
				a_next.addr <= "0000000110001"; -- cas latency 3, sequential, burst of 2
			end if;
			if (init_count_reg=powerup_clocks+80+t_mrs) then
				init_next <= '0';
			end if;
		end if;

		-- ports: take the new requests, count how long they wait
		for i in 0 to ports-1 loop
			aged_next(i) <= aged_reg(i);
			if (age_reg(i)>=max_wait(max_wait'low+i)) then
				aged_next(i) <= '1';
			end if;
			age_next(i) <= age_reg(i)+1;
			if (age_reg(i)=255) then
				age_next(i) <= age_reg(i);
			end if;

			if (head_reg(i).valid='0' or (col_found='1' and port_col=i and last='1')) then
				age_next(i) <= (others=>'0');
				aged_next(i) <= '0';
				beat_next(i) <= (others=>'0');
				if (wait_reg(i).valid='1') then
					head_next(i) <= wait_reg(i);
					wait_next(i).valid <= '0';
				else
					head_next(i) <= REQ(i);
				end if;
			elsif (wait_reg(i).valid='0') then
				wait_next(i) <= REQ(i);
			end if;
		end loop;
	end process;

	-- fast_command=0: through a register
	a_out <= a_next when fast_command=1 else a_reg;
	write_a_out <= write_a_next when fast_command=1 else write_a_reg;
	b_out <= b_next when fast_command=1 else b_reg;

	-- CLK_SDRAM: slot a in the first half of CLK_SYSTEM, slot b in the second.
	-- What comes from CLK_SYSTEM is only taken when second_reg is on. The timing exceptions depend on that.
	process(CLK_SDRAM,RESET_N)
	begin
		if (RESET_N='0') then
			toggle_fast_reg <= '0';
			second_reg <= '0';
			pin_reg <= command_none;
			b_second_reg <= command_none;
			cke_reg <= '0';
			cs_n_reg <= '1';
			dqm_reg <= "11";
			dqm_second_reg <= "11";
			dq_out_reg <= (others=>'0');
			dq_second_reg <= (others=>'0');
			dq_output_reg <= '0';
			dq_in_reg <= (others=>'0');
			dq_in_last_reg <= (others=>'0');
		elsif (CLK_SDRAM'event and CLK_SDRAM='1') then
			toggle_fast_reg <= toggle_reg;
			second_reg <= toggle_reg xor toggle_fast_reg;

			cke_reg <= '1';
			cs_n_reg <= '0';
			if (second_reg='1') then
				pin_reg <= a_out;
				b_second_reg <= b_out;
				dq_output_reg <= write_a_out.enable;
				dq_out_reg <= write_a_out.data(15 downto 0);
				dq_second_reg <= write_a_out.data(31 downto 16);
				dqm_reg <= "00";
				dqm_second_reg <= "00";
				if (write_a_out.enable='1') then
					dqm_reg <= not(write_a_out.be(1 downto 0));
					dqm_second_reg <= not(write_a_out.be(3 downto 2));
				end if;
			else
				pin_reg <= b_second_reg;
				dq_out_reg <= dq_second_reg;
				dqm_reg <= dqm_second_reg;
			end if;

			dq_in_reg <= SDRAM_DQ;
			dq_in_last_reg <= dq_in_reg;
		end if;
	end process;

	-- output
	SDRAM_ADDR <= pin_reg.addr(row_width-1 downto 0);
	SDRAM_BA0 <= pin_reg.ba(0);
	SDRAM_BA1 <= pin_reg.ba(1);
	SDRAM_CKE <= cke_reg;
	SDRAM_CS_N <= cs_n_reg;
	SDRAM_RAS_N <= pin_reg.command(2);
	SDRAM_CAS_N <= pin_reg.command(1);
	SDRAM_WE_N <= pin_reg.command(0);
	SDRAM_ldqm <= dqm_reg(0);
	SDRAM_udqm <= dqm_reg(1);
	SDRAM_DQ <= dq_out_reg when dq_output_reg='1' else (others=>'Z');

	READY <= not(init_reg);

	process(wait_reg,rvalid_reg,rdata_reg)
	begin
		for i in 0 to ports-1 loop
			RSP(i).ready <= not(wait_reg(i).valid);
			RSP(i).rvalid <= rvalid_reg(i);
			RSP(i).rdata <= rdata_reg;
		end loop;
	end process;
END vhdl;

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

-- The pins of the SDRAM, on CLK_SDRAM. All outputs are straight from registers.
--
-- Each clock of CLK_SYSTEM has two slots: COMMAND_A with the first 16 bits of a write, then COMMAND_B with the
-- other 16. These inputs are only taken when second_reg is on, so they have two clocks of CLK_SDRAM to get here.
-- sdram_multiport.sdc tells the timing analysis that, and depends on the names of the registers.
ENTITY sdram_pins IS
GENERIC
(
	row_width : natural := 13
);
PORT
(
	CLK_SYSTEM : IN STD_LOGIC;
	CLK_SDRAM : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	COMMAND_A : IN sdram_command_t;
	COMMAND_B : IN sdram_command_t;
	WRITE_A : IN sdram_write_t;
	READ_DATA : OUT STD_LOGIC_VECTOR(31 downto 0);  -- to be registered on CLK_SYSTEM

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
END sdram_pins;

ARCHITECTURE vhdl OF sdram_pins IS
	-- CLK_SYSTEM
	signal toggle_reg, toggle_next : std_logic;

	-- CLK_SDRAM
	signal toggle_fast_reg, toggle_fast_next : std_logic;
	signal second_reg, second_next : std_logic;              -- the next edge is also one of CLK_SYSTEM

	signal pin_reg, pin_next : sdram_command_t;
	signal cke_reg, cke_next : std_logic;
	signal cs_n_reg, cs_n_next : std_logic;
	signal dqm_reg, dqm_next : std_logic_vector(1 downto 0);
	signal dq_out_reg, dq_out_next : std_logic_vector(15 downto 0);
	signal dq_in_reg, dq_in_next : std_logic_vector(15 downto 0);
	signal dq_in_last_reg, dq_in_last_next : std_logic_vector(15 downto 0);

	signal b_second_reg, b_second_next : sdram_command_t;

	-- loaded with second_reg as the enable
	signal dqm_second_reg, dqm_second_next : std_logic_vector(1 downto 0);
	signal dq_second_reg, dq_second_next : std_logic_vector(15 downto 0);
	signal dq_output_reg, dq_output_next : std_logic;

	signal dqm : std_logic_vector(3 downto 0);
BEGIN
	-- register
	process(CLK_SYSTEM,RESET_N)
	begin
		if (RESET_N='0') then
			toggle_reg <= '0';
		elsif (CLK_SYSTEM'event and CLK_SYSTEM='1') then
			toggle_reg <= toggle_next;
		end if;
	end process;

	process(CLK_SDRAM,RESET_N)
	begin
		if (RESET_N='0') then
			toggle_fast_reg <= '0';
			second_reg <= '0';
			pin_reg <= sdram_command_none;
			b_second_reg <= sdram_command_none;
			cke_reg <= '0';
			cs_n_reg <= '1';
			dqm_reg <= "11";
			dq_out_reg <= (others=>'0');
			dq_in_reg <= (others=>'0');
			dq_in_last_reg <= (others=>'0');
		elsif (CLK_SDRAM'event and CLK_SDRAM='1') then
			toggle_fast_reg <= toggle_fast_next;
			second_reg <= second_next;
			pin_reg <= pin_next;
			b_second_reg <= b_second_next;
			cke_reg <= cke_next;
			cs_n_reg <= cs_n_next;
			dqm_reg <= dqm_next;
			dq_out_reg <= dq_out_next;
			dq_in_reg <= dq_in_next;
			dq_in_last_reg <= dq_in_last_next;
		end if;
	end process;

	process(CLK_SDRAM,RESET_N)
	begin
		if (RESET_N='0') then
			dqm_second_reg <= "11";
			dq_second_reg <= (others=>'0');
			dq_output_reg <= '0';
		elsif (CLK_SDRAM'event and CLK_SDRAM='1') then
			if (second_reg='1') then
				dqm_second_reg <= dqm_second_next;
				dq_second_reg <= dq_second_next;
				dq_output_reg <= dq_output_next;
			end if;
		end if;
	end process;

	-- which half of CLK_SYSTEM is this?
	toggle_next <= not(toggle_reg);
	toggle_fast_next <= toggle_reg;
	second_next <= toggle_reg xor toggle_fast_reg;

	-- outputs: slot a, then slot b
	cke_next <= '1';
	cs_n_next <= '0';

	dqm <= not(WRITE_A.be) when WRITE_A.enable='1' else "0000";

	pin_next <= COMMAND_A when second_reg='1' else b_second_reg;
	dqm_next <= dqm(1 downto 0) when second_reg='1' else dqm_second_reg;
	dq_out_next <= WRITE_A.data(15 downto 0) when second_reg='1' else dq_second_reg;

	-- only once, also if CLK_SYSTEM stops before CLK_SDRAM, as it may when a board changes its PLL
	b_second_next <= COMMAND_B when second_reg='1' else sdram_command_none;
	dqm_second_next <= dqm(3 downto 2);
	dq_second_next <= WRITE_A.data(31 downto 16);
	dq_output_next <= WRITE_A.enable;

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

	-- inputs
	dq_in_next <= SDRAM_DQ;
	dq_in_last_next <= dq_in_reg;
	READ_DATA <= dq_in_reg&dq_in_last_reg;
END vhdl;

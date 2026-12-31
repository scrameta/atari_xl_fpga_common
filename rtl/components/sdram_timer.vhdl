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

-- Counts down to 0 by 2 in each clock, so it is in clocks of CLK_SDRAM. A load never makes it shorter.
ENTITY sdram_timer IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	LOAD : IN STD_LOGIC;
	LOAD_VALUE : IN STD_LOGIC_VECTOR(3 downto 0);

	ZERO : OUT STD_LOGIC;    -- over, now
	ONE : OUT STD_LOGIC      -- over in the second half of this clock
);
END sdram_timer;

ARCHITECTURE vhdl OF sdram_timer IS
	signal count_reg, count_next : std_logic_vector(3 downto 0);
	signal count_down : std_logic_vector(3 downto 0);
	signal longer : std_logic;
BEGIN
	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			count_reg <= (others=>'0');
		elsif (CLK'event and CLK='1') then
			count_reg <= count_next;
		end if;
	end process;

	-- next state
	count_down <= "0000" when count_reg(3 downto 1)="000" else std_logic_vector(unsigned(count_reg)-2);
	longer <= '1' when unsigned(LOAD_VALUE)>unsigned(count_down) else '0';
	count_next <= LOAD_VALUE when (LOAD and longer)='1' else count_down;

	-- output
	ZERO <= '1' when count_reg="0000" else '0';
	ONE <= '1' when count_reg="0001" else '0';
END vhdl;

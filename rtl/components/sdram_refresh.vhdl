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

-- Counts the refreshes that are due, and says when to do one.
ENTITY sdram_refresh IS
GENERIC
(
	refresh_clocks : natural := 448   -- one is due each of these, up to 1023
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	INIT : IN STD_LOGIC;              -- the SDRAM is not initialised yet
	HINT : IN STD_LOGIC;              -- now is a good time: antic's refresh cycle
	ATARI_WAITS : IN STD_LOGIC;       -- port 0 wants something
	ANY_WAITS : IN STD_LOGIC;         -- some port wants something

	GO : OUT STD_LOGIC;               -- no more commands: close the banks and refresh
	DONE : IN STD_LOGIC               -- the refresh is in this clock
);
END sdram_refresh;

ARCHITECTURE vhdl OF sdram_refresh IS
	signal count_reg, count_next : std_logic_vector(9 downto 0);
	signal due_reg, due_next : std_logic_vector(3 downto 0);
	signal go_reg, go_next : std_logic;

	signal another : std_logic;       -- one more is due
	signal start : std_logic;
	signal due1, due2, due8, due12 : std_logic;
BEGIN
	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			count_reg <= (others=>'0');
			due_reg <= (others=>'0');
			go_reg <= '0';
		elsif (CLK'event and CLK='1') then
			count_reg <= count_next;
			due_reg <= due_next;
			go_reg <= go_next;
		end if;
	end process;

	-- time
	another <= '1' when unsigned(count_reg)=refresh_clocks-1 else '0';
	count_next <= (others=>'0') when (another or INIT)='1' else std_logic_vector(unsigned(count_reg)+1);

	-- how many are due
	process(due_reg,another,DONE,INIT)
	begin
		due_next <= due_reg;
		if (INIT='1') then
			due_next <= (others=>'0');
		elsif (another='1' and DONE='0' and due_reg/="1111") then
			due_next <= std_logic_vector(unsigned(due_reg)+1);
		elsif (another='0' and DONE='1') then
			due_next <= std_logic_vector(unsigned(due_reg)-1);
		end if;
	end process;

	due12 <= due_reg(3) and due_reg(2);
	due8 <= due_reg(3);
	due2 <= due_reg(3) or due_reg(2) or due_reg(1);
	due1 <= due2 or due_reg(0);

	-- never while port 0 waits, unless it leaves no time at all. So at most one refresh is in its way
	start <= due12 or (not(ATARI_WAITS) and (due8 or (due1 and HINT) or (due2 and not(ANY_WAITS))));
	go_next <= not(DONE) when go_reg='1' else start and not(INIT);

	-- output
	GO <= go_reg;
END vhdl;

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

-- A queue of 4: what the reads on their way are for. The first is always at the output.
ENTITY vbxe_sdram_order IS
GENERIC
(
	width : natural
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	PUSH : IN STD_LOGIC;                               -- not when full
	DATA_IN : IN STD_LOGIC_VECTOR(width-1 downto 0);
	POP : IN STD_LOGIC;
	DATA_OUT : OUT STD_LOGIC_VECTOR(width-1 downto 0);
	FULL : OUT STD_LOGIC
);
END vbxe_sdram_order;

ARCHITECTURE vhdl OF vbxe_sdram_order IS
	type entries_t is array(0 to 3) of std_logic_vector(width-1 downto 0);
	signal entry_reg, entry_next, moved : entries_t;
	signal used_reg, used_next, used_moved : std_logic_vector(4 downto 0); -- a bit for each. The last is always 0
BEGIN
	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			entry_reg <= (others=>(others=>'0'));
			used_reg <= (others=>'0');
		elsif (CLK'event and CLK='1') then
			entry_reg <= entry_next;
			used_reg <= used_next;
		end if;
	end process;

	-- all move up when the first leaves, then the new one goes in the first that is free
	used_moved <= '0'&used_reg(4 downto 1) when POP='1' else used_reg;
	moved <= entry_reg(1 to 3)&entry_reg(3) when POP='1' else entry_reg;

	entries : for i in 0 to 3 generate
		signal free : std_logic;
	begin
		first : if i=0 generate
			free <= not(used_moved(0));
		end generate;
		others_i : if i>0 generate
			free <= used_moved(i-1) and not(used_moved(i));
		end generate;
		entry_next(i) <= DATA_IN when (PUSH and free)='1' else moved(i);
		used_next(i) <= used_moved(i) or (PUSH and free);
	end generate;
	used_next(4) <= '0';

	-- output
	DATA_OUT <= entry_reg(0);
	FULL <= used_reg(3);
END vhdl;

---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- While the firmware's menu is open it sees the Atari's RAM, not VBXE's memory in it. This changes between two accesses, as an
-- access ends with the memory it started with. And the 6502's last one before the pause is still VBXE's.
LIBRARY ieee;
USE ieee.std_logic_1164.all;

ENTITY vbxe_hide IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	HALT : IN STD_LOGIC;
	VBXE_SWITCH : IN STD_LOGIC;
	CPU_FETCH : IN STD_LOGIC;
	IDLE_NEXT : IN STD_LOGIC; -- no access in the next clock, apart from a new one

	HIDE : OUT STD_LOGIC
);
END vbxe_hide;

ARCHITECTURE vhdl OF vbxe_hide IS
	signal hide_reg : std_logic;
	signal hide_next : std_logic;
BEGIN
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			hide_reg <= '0';
		elsif (CLK'event and CLK='1') then
			hide_reg <= hide_next;
		end if;
	end process;

	hide_next <= hide_reg when IDLE_NEXT='0' else HALT and VBXE_SWITCH and (hide_reg or not(CPU_FETCH));

	HIDE <= hide_reg;
END vhdl;

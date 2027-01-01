---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- Is this address the freezer's in its present state? As disable_atari of FreezerLogic, but that is after the choice of the
-- master, which is too late for the memory map. One for each master.
LIBRARY ieee;
USE ieee.std_logic_1164.all;

ENTITY freezer_area IS
PORT
(
	ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	WRITE_ENABLE : IN STD_LOGIC;

	FREEZER_ENABLE : IN STD_LOGIC;
	FREEZER_STATE : IN STD_LOGIC_VECTOR(2 downto 0); -- of FreezerLogic

	TAKE : OUT STD_LOGIC
);
END freezer_area;

ARCHITECTURE vhdl OF freezer_area IS
	signal vector_high : std_logic; -- it gives the high byte of the vectors when it starts
	signal memory : std_logic; -- its RAM and ROM at $0000-$3FFF
	signal control : std_logic; -- $D7xx
BEGIN
	vector_high <= '1' when ADDR(15 downto 3)="1111111111111" and ADDR(0)='1' and WRITE_ENABLE='0' else '0';
	memory <= not(ADDR(15) or ADDR(14));
	control <= '1' when ADDR(15 downto 8)=x"D7" else '0';

	process(FREEZER_ENABLE,FREEZER_STATE,vector_high,memory,control)
	begin
		TAKE <= '0';
		if (FREEZER_ENABLE='1') then
			case FREEZER_STATE is
				when "001" => -- half enabled
					TAKE <= vector_high;
				when "010" => -- startup
					TAKE <= vector_high or memory or control;
				when "100" => -- enabled
					TAKE <= memory or control;
				when "101" => -- temporarily disabled
					TAKE <= control;
				when others =>
			end case;
		end if;
	end process;
END vhdl;

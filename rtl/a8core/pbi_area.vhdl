---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- With the PBI limited to regions: does this address need a cycle on the real cartridge port/PBI?
-- All others are only for the core, so they never wait for the bus.
--   $8000-$BFFF  the cartridge, when RD4/RD5 say so
--   $D100-$D1FF  PBI
--   $D500-$D5FF  cartridge control, unless a cartridge is emulated
--   $D600-$D7FF  PBI, except VBXE's registers and the emulated freezer's $D7xx
--   $D800-$DFFF  the PBI device's ROM, when MPD says so
LIBRARY ieee;
USE ieee.std_logic_1164.all;

ENTITY pbi_area IS
PORT
(
	ADDR : IN STD_LOGIC_VECTOR(15 downto 0);

	-- from pbi6502: this area is not known to be only the core's
	BUS_8000 : IN STD_LOGIC;
	BUS_A000 : IN STD_LOGIC;
	BUS_D800 : IN STD_LOGIC;

	EMU_CART_ENABLE : IN STD_LOGIC;
	FREEZER_ACTIVE : IN STD_LOGIC;
	VBXE_SWITCH : IN STD_LOGIC;
	VBXE_REG_BASE : IN STD_LOGIC; -- 0 -> $D640, 1 -> $D740

	ON_BUS : OUT STD_LOGIC
);
END pbi_area;

ARCHITECTURE vhdl OF pbi_area IS
	signal vbxe_registers : std_logic;
BEGIN
	vbxe_registers <= '1' when VBXE_SWITCH='1' and ADDR(8)=VBXE_REG_BASE and ADDR(7 downto 6)="01" else '0';

	process(ADDR, BUS_8000, BUS_A000, BUS_D800, EMU_CART_ENABLE, FREEZER_ACTIVE, vbxe_registers)
	begin
		ON_BUS <= '0';
		case ADDR(15 downto 13) is
			when "100" =>
				ON_BUS <= BUS_8000;
			when "101" =>
				ON_BUS <= BUS_A000;
			when "110" =>
				case ADDR(12 downto 8) is
					when "10001" =>
						ON_BUS <= '1';
					when "10101" =>
						ON_BUS <= not(EMU_CART_ENABLE);
					when "10110" =>
						ON_BUS <= not(vbxe_registers);
					when "10111" =>
						ON_BUS <= not(vbxe_registers) and not(FREEZER_ACTIVE);
					when "11000"|"11001"|"11010"|"11011"|"11100"|"11101"|"11110"|"11111" =>
						ON_BUS <= BUS_D800;
					when others =>
				end case;
			when others =>
		end case;
	end process;
END vhdl;

---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- The address in SDRAM: from the memory map, or from the freezer or the emulated cartridge, which have their own banks.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;
USE work.address_decoder_pkg.all;

ENTITY sdram_address IS
GENERIC
(
	low_memory : integer := 0
);
PORT
(
	PLACE : IN memory_map_t;
	MEMORY_ADDRESS : IN STD_LOGIC_VECTOR(22 downto 0); -- from the map
	FREEZER_ROM : IN STD_LOGIC; -- else its RAM
	FREEZER_ADDRESS : IN STD_LOGIC_VECTOR(16 downto 0);
	CART_ADDRESS : IN STD_LOGIC_VECTOR(20 downto 0);

	SDRAM_ADDR : OUT STD_LOGIC_VECTOR(22 downto 0)
);
END sdram_address;

ARCHITECTURE vhdl OF sdram_address IS
	constant layout : sdram_layout_t := sdram_layout(low_memory);

	signal freezer_ram_address : std_logic_vector(22 downto 0);
	signal freezer_rom_address : std_logic_vector(22 downto 0);
	signal cart_memory_address : std_logic_vector(22 downto 0);
BEGIN
	freezer_ram_address <= layout.freezer_ram(22 downto 17)&FREEZER_ADDRESS;
	freezer_rom_address <= layout.freezer_rom(22 downto 16)&FREEZER_ADDRESS(15 downto 0);
	cart_memory_address <= std_logic_vector(unsigned(layout.cart) + unsigned(CART_ADDRESS(layout.cart_bits-1 downto 0)));

	SDRAM_ADDR <= freezer_rom_address when PLACE.freezer='1' and FREEZER_ROM='1' else
		freezer_ram_address when PLACE.freezer='1' else
		cart_memory_address when PLACE.cart='1' else
		MEMORY_ADDRESS;
END vhdl;

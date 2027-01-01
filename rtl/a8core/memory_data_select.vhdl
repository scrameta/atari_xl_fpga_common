---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- The data for the access in progress, and when it is complete. In order: the freezer and the PBI can take any access of the
-- Atari, VBXE's MEMAC any to its RAM, and the rest is as the memory map says.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE work.address_decoder_pkg.all;

ENTITY memory_data_select IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	PLACE : IN memory_map_t;
	MEMAC_TAKE : IN STD_LOGIC;
	PBI_TAKE : IN STD_LOGIC;
	FREEZER_MEMORY : IN STD_LOGIC; -- its RAM or ROM in SDRAM
	FREEZER_ITSELF : IN STD_LOGIC; -- with neither of these it reads $FF

	-- where there is no device the bus keeps what the last access of the 6502 or ANTIC left there
	BUS_COMPLETE : IN STD_LOGIC;
	WRITE_ENABLE : IN STD_LOGIC;
	WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);

	GTIA_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CACHE_GTIA_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	POKEY_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CACHE_POKEY_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	ANTIC_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CACHE_ANTIC_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	VBXE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CACHE_VBXE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	PIA_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CART_CONTROL_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	ROM_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	RAM_DATA : IN STD_LOGIC_VECTOR(15 downto 0);
	SDRAM_DATA : IN STD_LOGIC_VECTOR(31 downto 0);
	MEMAC_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	PBI_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	FREEZER_DATA : IN STD_LOGIC_VECTOR(7 downto 0);

	-- the other devices are always complete in the first clock
	ROM_COMPLETE : IN STD_LOGIC;
	RAM_COMPLETE : IN STD_LOGIC;
	SDRAM_COMPLETE : IN STD_LOGIC;
	POKEY_COMPLETE : IN STD_LOGIC;
	MEMAC_COMPLETE : IN STD_LOGIC;
	PBI_COMPLETE : IN STD_LOGIC;
	FREEZER_COMPLETE : IN STD_LOGIC;

	DATA : OUT STD_LOGIC_VECTOR(31 downto 0);
	COMPLETE : OUT STD_LOGIC
);
END memory_data_select;

ARCHITECTURE vhdl OF memory_data_select IS
	constant all_ones : std_logic_vector(7 downto 0) := x"FF";

	signal last_bus_reg : std_logic_vector(7 downto 0);
	signal last_bus_next : std_logic_vector(7 downto 0);

	signal chip_data : std_logic_vector(7 downto 0);
	signal memory_data : std_logic_vector(7 downto 0);
	signal map_data : std_logic_vector(7 downto 0);
	signal bus_data : std_logic_vector(7 downto 0);
	signal freezer_read : std_logic_vector(7 downto 0);

	signal map_complete : std_logic;
	signal freezer_done : std_logic;

	signal wide_ram : std_logic;
	signal wide_sdram : std_logic;
	signal cached : std_logic;
BEGIN
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			last_bus_reg <= (others=>'0');
		elsif (CLK'event and CLK='1') then
			last_bus_reg <= last_bus_next;
		end if;
	end process;

	last_bus_next <= last_bus_reg when BUS_COMPLETE='0' else WRITE_DATA when WRITE_ENABLE='1' else bus_data;

	-- one hot, so the order doesn't matter
	chip_data <= gate(PLACE.gtia, GTIA_DATA) or gate(PLACE.antic, ANTIC_DATA) or gate(PLACE.pokey, POKEY_DATA) or gate(PLACE.pia, PIA_DATA)
		or gate(PLACE.vbxe, VBXE_DATA) or gate(PLACE.cart_control, CART_CONTROL_DATA) or gate(PLACE.last_bus, last_bus_reg);
	memory_data <= gate(PLACE.ram, RAM_DATA(7 downto 0)) or gate(PLACE.rom, ROM_DATA) or gate(PLACE.sdram, SDRAM_DATA(7 downto 0));
	map_data <= MEMAC_DATA when MEMAC_TAKE='1' else chip_data or memory_data;
	freezer_read <= FREEZER_DATA when FREEZER_ITSELF='1' else SDRAM_DATA(7 downto 0) when FREEZER_MEMORY='1' else all_ones;

	bus_data <= freezer_read when PLACE.freezer='1' else PBI_DATA when PBI_TAKE='1' else map_data;
	DATA(7 downto 0) <= bus_data;

	-- More than 8 bits are for the firmware: all of the RAM and SDRAM, and from some chips what was last written
	cached <= PLACE.gtia or PLACE.antic or PLACE.pokey or PLACE.vbxe;
	wide_ram <= PLACE.ram and not(PLACE.atari);
	wide_sdram <= PLACE.sdram and not(PLACE.atari);
	DATA(15 downto 8) <= gate(PLACE.gtia, CACHE_GTIA_DATA) or gate(PLACE.antic, CACHE_ANTIC_DATA) or gate(PLACE.pokey, CACHE_POKEY_DATA)
		or gate(PLACE.vbxe, CACHE_VBXE_DATA) or gate(wide_ram, RAM_DATA(15 downto 8)) or gate(wide_sdram, SDRAM_DATA(15 downto 8))
		or gate(not(cached or wide_ram or wide_sdram), all_ones);
	DATA(31 downto 16) <= SDRAM_DATA(31 downto 16) when wide_sdram='1' else x"FFFF";

	map_complete <= MEMAC_COMPLETE when MEMAC_TAKE='1' else
		PLACE.instant or (PLACE.ram and RAM_COMPLETE) or (PLACE.rom and ROM_COMPLETE) or (PLACE.sdram and SDRAM_COMPLETE) or (PLACE.pokey and POKEY_COMPLETE);
	freezer_done <= FREEZER_COMPLETE when FREEZER_ITSELF='1' else SDRAM_COMPLETE or not(FREEZER_MEMORY);

	COMPLETE <= freezer_done when PLACE.freezer='1' else PBI_COMPLETE when PBI_TAKE='1' else map_complete;
END vhdl;

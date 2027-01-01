---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- Who can use what. The same for all boards and for both the Atari and the 5200:
--
--                    SDRAM       RAM        ROM        the Atari's 64K
--   the Atari        yes         yes        yes
--   the firmware     yes         yes        yes        yes
--
-- "The Atari" is address_decoder, with ANTIC and the 6502. RAM and ROM are SRAM, flash or block RAM, as the board has it.
-- Each memory has a memory_share, so one that is busy for the firmware doesn't stop the Atari elsewhere.
--
-- With firmware_sdram_port=1 the firmware has its own port to the SDRAM, for boards with sdram_multiport: then that is the one
-- to choose between it and the Atari, and here the SDRAM is only for the Atari.
--
-- VBXE has its own way to its RAM and isn't here.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE work.firmware_address_pkg.all;
USE work.memory_access_pkg.all;

ENTITY memory_masters IS
GENERIC
(
	ram_address_width : integer := 19;
	firmware_sdram_port : integer := 0 -- 1:the firmware's SDRAM is on the ports FIRMWARE_SDRAM_*
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-------------------------------------------------------------------------
	-- Master: the firmware, see firmware_address_pkg and firmware_port

	DMA_FETCH : IN STD_LOGIC;
	DMA_ADDR : IN firmware_address_t;
	DMA_READ_ENABLE : IN STD_LOGIC;
	DMA_32BIT_WRITE_ENABLE : IN STD_LOGIC;
	DMA_16BIT_WRITE_ENABLE : IN STD_LOGIC;
	DMA_8BIT_WRITE_ENABLE : IN STD_LOGIC;
	DMA_WRITE_DATA : IN STD_LOGIC_VECTOR(31 downto 0);
	MEMORY_READY_DMA : OUT STD_LOGIC;
	DMA_MEMORY_DATA : OUT STD_LOGIC_VECTOR(31 downto 0);

	-------------------------------------------------------------------------
	-- Master: the Atari, from address_decoder

	ATARI_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	ATARI_SDRAM_REQUEST : IN STD_LOGIC;
	ATARI_SDRAM_WRITE_ENABLE : IN STD_LOGIC;
	ATARI_SDRAM_ADDR : IN STD_LOGIC_VECTOR(22 downto 0);
	ATARI_SDRAM_COMPLETE : OUT STD_LOGIC;
	ATARI_RAM_REQUEST : IN STD_LOGIC;
	ATARI_RAM_WRITE_ENABLE : IN STD_LOGIC;
	ATARI_RAM_ADDR : IN STD_LOGIC_VECTOR(ram_address_width-1 downto 0);
	ATARI_RAM_COMPLETE : OUT STD_LOGIC;
	ATARI_ROM_REQUEST : IN STD_LOGIC;
	ATARI_ROM_WRITE_ENABLE : IN STD_LOGIC;
	ATARI_ROM_ADDR : IN STD_LOGIC_VECTOR(21 downto 0);
	ATARI_ROM_COMPLETE : OUT STD_LOGIC;

	-------------------------------------------------------------------------
	-- The Atari's 64K for other masters, to address_decoder

	ATARI_DMA_FETCH : OUT STD_LOGIC;
	ATARI_DMA_ADDR : OUT STD_LOGIC_VECTOR(15 downto 0);
	ATARI_DMA_WRITE_ENABLE : OUT STD_LOGIC;
	ATARI_DMA_WRITE_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	ATARI_DMA_READY : IN STD_LOGIC;
	ATARI_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	ATARI_CACHE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);

	-------------------------------------------------------------------------
	-- The memories. Their read data goes straight to the Atari too. A request is one clock, the rest stays until complete

	SDRAM_REQUEST : OUT STD_LOGIC;
	SDRAM_REQUEST_COMPLETE : IN STD_LOGIC;
	SDRAM_READ_ENABLE : OUT STD_LOGIC;
	SDRAM_WRITE_ENABLE : OUT STD_LOGIC;
	SDRAM_ADDR : OUT STD_LOGIC_VECTOR(22 downto 0);
	SDRAM_WRITE_DATA : OUT STD_LOGIC_VECTOR(31 downto 0);
	SDRAM_WIDTH : OUT STD_LOGIC_VECTOR(2 downto 0); -- 32,16,8 bits
	SDRAM_DATA : IN STD_LOGIC_VECTOR(31 downto 0);

	RAM_REQUEST : OUT STD_LOGIC;
	RAM_REQUEST_COMPLETE : IN STD_LOGIC;
	RAM_WRITE_ENABLE : OUT STD_LOGIC;
	RAM_ADDR : OUT STD_LOGIC_VECTOR(ram_address_width-1 downto 0);
	RAM_WRITE_DATA : OUT STD_LOGIC_VECTOR(15 downto 0);
	RAM_WIDTH_16BIT : OUT STD_LOGIC; -- 0:just 7-0
	RAM_DATA : IN STD_LOGIC_VECTOR(15 downto 0);

	ROM_REQUEST : OUT STD_LOGIC;
	ROM_REQUEST_COMPLETE : IN STD_LOGIC;
	ROM_WRITE_ENABLE : OUT STD_LOGIC;
	ROM_ADDR : OUT STD_LOGIC_VECTOR(21 downto 0);
	ROM_WRITE_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	ROM_DATA : IN STD_LOGIC_VECTOR(7 downto 0);

	-- the firmware's own port, with firmware_sdram_port=1. All until ready
	FIRMWARE_SDRAM_REQUEST : OUT STD_LOGIC;
	FIRMWARE_SDRAM_WRITE_ENABLE : OUT STD_LOGIC;
	FIRMWARE_SDRAM_ADDR : OUT STD_LOGIC_VECTOR(22 downto 0);
	FIRMWARE_SDRAM_WRITE_DATA : OUT STD_LOGIC_VECTOR(31 downto 0);
	FIRMWARE_SDRAM_WIDTH : OUT STD_LOGIC_VECTOR(2 downto 0);
	FIRMWARE_SDRAM_READY : IN STD_LOGIC := '0';
	FIRMWARE_SDRAM_READ_DATA : IN STD_LOGIC_VECTOR(31 downto 0) := (others=>'0')
);
END memory_masters;

ARCHITECTURE vhdl OF memory_masters IS
	-- what each master wants from each memory
	signal atari_sdram : memory_request_t;
	signal atari_ram : memory_request_t;
	signal atari_rom : memory_request_t;
	signal firmware_sdram : memory_request_t;
	signal firmware_sdram_complete : std_logic;
	signal firmware_sdram_data : std_logic_vector(31 downto 0);

	-- the masters besides the Atari, for each memory. 0=the firmware
	signal sdram_others : memory_request_array(0 to 0);
	signal sdram_others_complete : std_logic_vector(0 downto 0);
	signal ram_others : memory_request_array(0 to 0);
	signal ram_others_complete : std_logic_vector(0 downto 0);
	signal rom_others : memory_request_array(0 to 0);
	signal rom_others_complete : std_logic_vector(0 downto 0);

	-- what goes to the memories
	signal to_sdram : memory_request_t;
	signal to_ram : memory_request_t;
	signal to_rom : memory_request_t;
BEGIN
	-------------------------------------------------------------------------
	-- The masters

	process(ATARI_WRITE_DATA,ATARI_SDRAM_REQUEST,ATARI_SDRAM_WRITE_ENABLE,ATARI_SDRAM_ADDR,ATARI_RAM_REQUEST,ATARI_RAM_WRITE_ENABLE,
		ATARI_RAM_ADDR,ATARI_ROM_REQUEST,ATARI_ROM_WRITE_ENABLE,ATARI_ROM_ADDR)
	begin
		atari_sdram <= memory_request_none;
		atari_sdram.request <= ATARI_SDRAM_REQUEST;
		atari_sdram.write_enable <= ATARI_SDRAM_WRITE_ENABLE;
		atari_sdram.addr <= ATARI_SDRAM_ADDR;
		atari_sdram.write_data(7 downto 0) <= ATARI_WRITE_DATA;

		atari_ram <= memory_request_none;
		atari_ram.request <= ATARI_RAM_REQUEST;
		atari_ram.write_enable <= ATARI_RAM_WRITE_ENABLE;
		atari_ram.addr(ram_address_width-1 downto 0) <= ATARI_RAM_ADDR;
		atari_ram.write_data(7 downto 0) <= ATARI_WRITE_DATA;

		atari_rom <= memory_request_none;
		atari_rom.request <= ATARI_ROM_REQUEST;
		atari_rom.write_enable <= ATARI_ROM_WRITE_ENABLE;
		atari_rom.addr(21 downto 0) <= ATARI_ROM_ADDR;
		atari_rom.write_data(7 downto 0) <= ATARI_WRITE_DATA;
	end process;

	firmware : entity work.firmware_port
	port map (CLK=>CLK, RESET_N=>RESET_N,
		FETCH=>DMA_FETCH, ADDR=>DMA_ADDR, READ_ENABLE=>DMA_READ_ENABLE, WRITE_32BIT_ENABLE=>DMA_32BIT_WRITE_ENABLE,
		WRITE_16BIT_ENABLE=>DMA_16BIT_WRITE_ENABLE, WRITE_8BIT_ENABLE=>DMA_8BIT_WRITE_ENABLE, WRITE_DATA=>DMA_WRITE_DATA,
		READY=>MEMORY_READY_DMA, READ_DATA=>DMA_MEMORY_DATA,
		SDRAM_REQUEST=>firmware_sdram, SDRAM_COMPLETE=>firmware_sdram_complete, SDRAM_DATA=>firmware_sdram_data,
		RAM_REQUEST=>ram_others(0), RAM_COMPLETE=>ram_others_complete(0), RAM_DATA=>RAM_DATA,
		ROM_REQUEST=>rom_others(0), ROM_COMPLETE=>rom_others_complete(0), ROM_DATA=>ROM_DATA,
		ATARI_REQUEST=>ATARI_DMA_FETCH, ATARI_ADDR=>ATARI_DMA_ADDR, ATARI_WRITE_ENABLE=>ATARI_DMA_WRITE_ENABLE,
		ATARI_WRITE_DATA=>ATARI_DMA_WRITE_DATA, ATARI_READY=>ATARI_DMA_READY, ATARI_DATA=>ATARI_DATA,
		ATARI_CACHE_DATA=>ATARI_CACHE_DATA);

	-------------------------------------------------------------------------
	-- RAM and ROM

	ram_share : entity work.memory_share
	generic map (others_count=>1)
	port map (CLK=>CLK, RESET_N=>RESET_N, ATARI_REQUEST=>atari_ram, ATARI_COMPLETE=>ATARI_RAM_COMPLETE,
		OTHER_REQUEST=>ram_others, OTHER_COMPLETE=>ram_others_complete,
		MEMORY_REQUEST=>to_ram, MEMORY_COMPLETE=>RAM_REQUEST_COMPLETE);

	rom_share : entity work.memory_share
	generic map (others_count=>1)
	port map (CLK=>CLK, RESET_N=>RESET_N, ATARI_REQUEST=>atari_rom, ATARI_COMPLETE=>ATARI_ROM_COMPLETE,
		OTHER_REQUEST=>rom_others, OTHER_COMPLETE=>rom_others_complete,
		MEMORY_REQUEST=>to_rom, MEMORY_COMPLETE=>ROM_REQUEST_COMPLETE);

	RAM_REQUEST <= to_ram.request;
	RAM_WRITE_ENABLE <= to_ram.write_enable;
	RAM_ADDR <= to_ram.addr(ram_address_width-1 downto 0);
	RAM_WRITE_DATA <= to_ram.write_data(15 downto 0);
	RAM_WIDTH_16BIT <= to_ram.width(1);

	ROM_REQUEST <= to_rom.request;
	ROM_WRITE_ENABLE <= to_rom.write_enable;
	ROM_ADDR <= to_rom.addr(21 downto 0);
	ROM_WRITE_DATA <= to_rom.write_data(7 downto 0);

	-------------------------------------------------------------------------
	-- SDRAM

	sdram_shared : if firmware_sdram_port=0 generate
		sdram_others(0) <= firmware_sdram;
		firmware_sdram_complete <= sdram_others_complete(0);
		firmware_sdram_data <= SDRAM_DATA;

		sdram_share : entity work.memory_share
		generic map (others_count=>1)
		port map (CLK=>CLK, RESET_N=>RESET_N, ATARI_REQUEST=>atari_sdram, ATARI_COMPLETE=>ATARI_SDRAM_COMPLETE,
			OTHER_REQUEST=>sdram_others, OTHER_COMPLETE=>sdram_others_complete,
			MEMORY_REQUEST=>to_sdram, MEMORY_COMPLETE=>SDRAM_REQUEST_COMPLETE);

		FIRMWARE_SDRAM_REQUEST <= '0';
	end generate;

	sdram_not_shared : if firmware_sdram_port/=0 generate
		firmware_sdram_complete <= FIRMWARE_SDRAM_READY;
		firmware_sdram_data <= FIRMWARE_SDRAM_READ_DATA;

		to_sdram <= atari_sdram;
		ATARI_SDRAM_COMPLETE <= SDRAM_REQUEST_COMPLETE;

		FIRMWARE_SDRAM_REQUEST <= firmware_sdram.request;
	end generate;

	SDRAM_REQUEST <= to_sdram.request;
	SDRAM_READ_ENABLE <= not(to_sdram.write_enable);
	SDRAM_WRITE_ENABLE <= to_sdram.write_enable;
	SDRAM_ADDR <= to_sdram.addr;
	SDRAM_WRITE_DATA <= to_sdram.write_data;
	SDRAM_WIDTH <= to_sdram.width;

	FIRMWARE_SDRAM_WRITE_ENABLE <= firmware_sdram.write_enable;
	FIRMWARE_SDRAM_ADDR <= firmware_sdram.addr;
	FIRMWARE_SDRAM_WRITE_DATA <= firmware_sdram.write_data;
	FIRMWARE_SDRAM_WIDTH <= firmware_sdram.width;
END vhdl;

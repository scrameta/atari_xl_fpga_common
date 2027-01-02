---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- The Atari's address decoder: gives each access in its 64K to a memory or a chip, one at a time. For the memories it is one
-- of their masters, see memory_masters.
--
--   masters     ANTIC, DMA (the firmware, from firmware_port), 6502, PokeyMAX's sample RAM
--   maps        where an address is: atari_map (on the real MMU, mmu.vhdl) or atari5200_map.
--               ANTIC has its own copy, so both are ready before it is known who is next. ram_banks has the bank registers
--   arbiter     memory_arbiter chooses the master, and holds the access with its place until it is complete
--   devices     request and address to the one chosen, and memory_data_select gives back its data
--
-- pbi_cycles says which accesses are on the real bus instead. The freezer and the emulated cartridge are by Matthias Reichl.
-- With diagrams: doc/address-decoder/address-decoder.md
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.std_logic_misc.all;
USE work.address_decoder_pkg.all;

ENTITY address_decoder IS
GENERIC
(
	system : integer := system_atari; -- or system_5200, see address_decoder_pkg
	low_memory : integer := 0; -- 0=8MB of SDRAM, 1=1MB, 2=512KB, see sdram_layout in address_decoder_pkg
	internal_ram : integer := 0; -- bytes of RAM at RAM_ADDR, a power of 2. RAM banks above it are in SDRAM. 0=all in SDRAM
	ram_address_width : integer := 19; -- of RAM_ADDR. 21 for 2MB
	registered_decoder : integer := 0 -- 1: pipeline master+map and output data/ready (4 clocks for SRAM, ~9 LUT levels)
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-------------------------------------------------------------------------
	-- Masters. Each keeps its request, address and data until its MEMORY_READY. That is one clock, with the read data

	ANTIC_FETCH : IN STD_LOGIC;
	ANTIC_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	MEMORY_READY_ANTIC : OUT STD_LOGIC;

	CPU_FETCH : IN STD_LOGIC;
	CPU_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	CPU_WRITE_N : IN STD_LOGIC;
	CPU_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	MEMORY_READY_CPU : OUT STD_LOGIC;

	-- the firmware, in the Atari's 64K. Its request comes from a register, so it is decoded as late as the 6502's
	DMA_FETCH : IN STD_LOGIC;
	DMA_ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	DMA_WRITE_ENABLE : IN STD_LOGIC;
	DMA_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	MEMORY_READY_DMA : OUT STD_LOGIC;

	MEMORY_DATA : OUT STD_LOGIC_VECTOR(7 downto 0); -- for these three
	MEMORY_CACHE_DATA : OUT STD_LOGIC_VECTOR(7 downto 0); -- for the firmware: what was last written to the chip there

	-- PokeyMAX's sample RAM: 64K of SDRAM, low_memory=0 only. Read data on MEMORY_DATA (or SDRAM_DATA if registered_decoder=0)
	SAMPLE_RAM_REQUEST : IN STD_LOGIC := '0';
	SAMPLE_RAM_URGENT : IN STD_LOGIC := '0'; -- the 6502 waits until this is 0 again
	SAMPLE_RAM_ADDR : IN STD_LOGIC_VECTOR(15 downto 0) := (others=>'0');
	SAMPLE_RAM_WRITE_ENABLE : IN STD_LOGIC := '0';
	SAMPLE_RAM_WRITE_DATA : IN STD_LOGIC_VECTOR(7 downto 0) := (others=>'0');
	SAMPLE_RAM_READY : OUT STD_LOGIC;

	-------------------------------------------------------------------------
	-- Settings, and what the program has switched

	ATARI800MODE : IN STD_LOGIC := '0';
	RAM_SELECT : IN STD_LOGIC_VECTOR(2 downto 0); -- see address_decoder_pkg
	ROM_IN_RAM : IN STD_LOGIC; -- 1=the OS and BASIC are in SDRAM
	CART_SELECT : IN STD_LOGIC_VECTOR(5 downto 0); -- emulated cartridge, see cart_logic. 0=none
	COVOX_SWITCH : IN STD_LOGIC := '0'; -- 1=writes to $D6xx go to PokeyMAX's covox
	VBXE_SWITCH : IN STD_LOGIC := '0';
	VBXE_REG_BASE : IN STD_LOGIC := '0'; -- 0=$D640, 1=$D740
	PORTB : IN STD_LOGIC_VECTOR(7 downto 0);

	FREEZER_ENABLE : IN STD_LOGIC;
	FREEZER_ACTIVATE : IN STD_LOGIC;
	FREEZER_STATE_OUT : OUT STD_LOGIC_VECTOR(2 downto 0);

	-- For the firmware's menu. HALT is its request to pause the 6502. VBXE_HIDE follows it when no access that could be to
	-- VBXE's memory is going on. The 6502 has to stay paused until VBXE_HIDE is 0 again.
	HALT : IN STD_LOGIC := '0';
	VBXE_HIDE : OUT STD_LOGIC;

	-------------------------------------------------------------------------
	-- The access, for all devices

	PBI_ADDR : OUT STD_LOGIC_VECTOR(15 downto 0);
	WRITE_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);

	-------------------------------------------------------------------------
	-- Memories. A request is one clock, and its address and data stay until it is complete

	RAM_REQUEST : OUT STD_LOGIC;
	RAM_ADDR : OUT STD_LOGIC_VECTOR(ram_address_width-1 downto 0);
	RAM_WR_ENABLE : OUT STD_LOGIC;
	RAM_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	RAM_REQUEST_COMPLETE : IN STD_LOGIC;

	ROM_REQUEST : OUT STD_LOGIC;
	ROM_ADDR : OUT STD_LOGIC_VECTOR(21 downto 0);
	ROM_WR_ENABLE : OUT STD_LOGIC;
	ROM_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	ROM_REQUEST_COMPLETE : IN STD_LOGIC;

	SDRAM_REQUEST : OUT STD_LOGIC;
	SDRAM_ADDR : OUT STD_LOGIC_VECTOR(22 downto 0);
	SDRAM_WRITE_EN : OUT STD_LOGIC;
	SDRAM_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	SDRAM_REQUEST_COMPLETE : IN STD_LOGIC;

	-------------------------------------------------------------------------
	-- Chips. These take one clock, apart from PokeyMAX. CACHE_ is what was last written there, for the firmware

	GTIA_WR_ENABLE : OUT STD_LOGIC;
	GTIA_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CACHE_GTIA_DATA : IN STD_LOGIC_VECTOR(7 downto 0);

	ANTIC_WR_ENABLE : OUT STD_LOGIC;
	ANTIC_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CACHE_ANTIC_DATA : IN STD_LOGIC_VECTOR(7 downto 0);

	PIA_WR_ENABLE : OUT STD_LOGIC;
	PIA_RD_ENABLE : OUT STD_LOGIC; -- it has registers that a read clears
	PIA_DATA : IN STD_LOGIC_VECTOR(7 downto 0);

	POKEY_REQUEST : OUT STD_LOGIC;
	POKEY_ADDR : OUT STD_LOGIC_VECTOR(7 downto 0);
	POKEY_WRITE_N : OUT STD_LOGIC;
	POKEY_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CACHE_POKEY_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	POKEY_REQUEST_COMPLETE : IN STD_LOGIC;

	VBXE_WRITE_ENABLE : OUT STD_LOGIC;
	VBXE_SOFT_RESET : OUT STD_LOGIC; -- a write to GTIA at $D08x
	VBXE_DATA : IN STD_LOGIC_VECTOR(7 downto 0) := (others=>'1');
	CACHE_VBXE_DATA : IN STD_LOGIC_VECTOR(7 downto 0) := (others=>'1');

	-- VBXE's memory in the 64K. It says with MEMAC_CHECK if it takes this access, in the same clock
	MEMAC_ADDRESS : OUT STD_LOGIC_VECTOR(15 downto 0);
	MEMAC_CPU_ACCESS : OUT STD_LOGIC; -- or by DMA in its place
	MEMAC_ANTIC_ACCESS : OUT STD_LOGIC;
	MEMAC_CHECK : IN STD_LOGIC := '0';
	MEMAC_REQUEST : OUT STD_LOGIC;
	MEMAC_WRITE_ENABLE : OUT STD_LOGIC;
	MEMAC_DATA_WRITE : OUT STD_LOGIC_VECTOR(7 downto 0);
	MEMAC_DATA_READ : IN STD_LOGIC_VECTOR(7 downto 0) := (others=>'0');
	MEMAC_REQUEST_COMPLETE : IN STD_LOGIC := '0';

	-------------------------------------------------------------------------
	-- PBI and cartridge port

	PBI_REQUEST : OUT STD_LOGIC;
	PBI_BUS_ADDR : OUT STD_LOGIC_VECTOR(15 downto 0); -- PBI_ADDR, or ANTIC's when it asks for the bus early
	PBI_WR_ENABLE : OUT STD_LOGIC;
	PBI_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	PBI_REQUEST_COMPLETE : IN STD_LOGIC;
	PBI_RELEASE : IN STD_LOGIC := '0'; -- instead of complete: nothing answered
	PBI_MPD_N : IN STD_LOGIC;

	-- which accesses are on the bus: with PBI_REGIONS=0 those with PBI_TAKEOVER, with 1 those to the regions, see pbi_area
	PBI_TAKEOVER : IN STD_LOGIC;
	PBI_REGIONS : IN STD_LOGIC := '0';
	PBI_WINDOW : IN STD_LOGIC := '0'; -- a bus cycle can start now
	PBI_BUS_8000 : IN STD_LOGIC := '0'; -- these may be external
	PBI_BUS_A000 : IN STD_LOGIC := '0';
	PBI_BUS_D800 : IN STD_LOGIC := '0';
	PBI_CPU_WAIT : OUT STD_LOGIC; -- the 6502 waits for the next bus cycle, and the memory is free

	CART_RD5 : IN STD_LOGIC;
	CART_TRIG3_OUT : OUT STD_LOGIC; -- a cartridge at $A000, real or emulated

	-- Bank and emulated cartridge state for the 6502 cache map table
	CPU_BANK_OUT : OUT STD_LOGIC_VECTOR(8 downto 0);
	CPU_BANK_ENABLE_OUT : OUT STD_LOGIC;
	CPU_SELF_TEST_IN_BANK_OUT : OUT STD_LOGIC;
	CPU_BASIC_OUT : OUT STD_LOGIC;
	CPU_CART_ENABLE_OUT : OUT STD_LOGIC;
	CPU_CART_RD4_OUT : OUT STD_LOGIC;
	CPU_CART_RD5_OUT : OUT STD_LOGIC;

	STATE_REG_OUT : OUT STD_LOGIC_VECTOR(1 downto 0) -- for debugging, see memory_arbiter
);
END address_decoder;

ARCHITECTURE vhdl OF address_decoder IS
	-- masters
	signal cpu_write_enable : std_logic;
	signal antic_ready : std_logic;
	signal dma_ready : std_logic;
	signal cpu_ready : std_logic;
	signal done_exec : std_logic;
	signal exec_antic_complete : std_logic;
	signal exec_dma_complete : std_logic;
	signal exec_cpu_complete : std_logic;

	-- maps
	signal antic_map : memory_map_t;
	signal other_addr : std_logic_vector(15 downto 0); -- 6502/DMA (and ANTIC when registered_decoder=1)
	signal other_write_enable : std_logic;
	signal other_is_antic : std_logic;
	signal other_bank_enable : std_logic;
	signal other_map : memory_map_t;
	signal bank : std_logic_vector(8 downto 0);
	signal bank_antic : std_logic;
	signal bank_cpu : std_logic;
	signal self_test_in_bank : std_logic;
	signal basic : std_logic;

	-- the access in progress
	signal chosen : access_t;
	signal place : memory_map_t; -- of chosen
	signal start : std_logic;
	signal complete : std_logic;
	signal active : std_logic;
	signal idle_next : std_logic;
	signal atari_complete : std_logic; -- last clock of one by the 6502 or ANTIC
	signal atari_write_complete : std_logic; -- of a write in the 64K, also by DMA
	signal memory_address : std_logic_vector(22 downto 0);
	signal memac_take : std_logic;
	signal data_raw : std_logic_vector(7 downto 0);
	signal cache_data_raw : std_logic_vector(7 downto 0);

	-- PBI
	signal bus_d800 : std_logic;
	signal antic_takeover : std_logic;
	signal cpu_takeover : std_logic;
	signal cpu_bus_wait : std_logic;
	signal antic_early_start : std_logic;
	signal pbi_start_antic : std_logic;
	signal pbi_start_cpu : std_logic;
	signal pbi_cycle : std_logic;
	signal cpu_waiting : std_logic;

	-- emulated cartridge
	signal cart_enable : std_logic;
	signal cart_rw : std_logic;
	signal cart_s4_n : std_logic;
	signal cart_s5_n : std_logic;
	signal cart_cctl_n : std_logic;
	signal cart_emu_rd4 : std_logic;
	signal cart_emu_rd5 : std_logic;
	signal cart_address : std_logic_vector(20 downto 0);
	signal cart_control_dout : std_logic_vector(7 downto 0);
	signal cart_control_dout_enable : boolean;
	signal cart_control_data : std_logic_vector(7 downto 0);

	-- freezer
	signal freezer_activate_n : std_logic;
	signal freezer_rw : std_logic;
	signal freezer_state : std_logic_vector(2 downto 0);
	signal freezer_active : std_logic;
	signal freezer_take_antic : std_logic;
	signal freezer_take_other : std_logic;
	signal freezer_access_type : std_logic_vector(1 downto 0); -- 0:none, 1:itself, 2:RAM, 3:ROM
	signal freezer_itself : std_logic;
	signal freezer_memory : std_logic;
	signal freezer_address : std_logic_vector(16 downto 0);
	signal freezer_request : std_logic;
	signal freezer_dout : std_logic_vector(7 downto 0);
	signal freezer_complete : std_logic;
BEGIN
	assert internal_ram <= 2**ram_address_width report "address_decoder: internal_ram doesn't fit in ram_address_width" severity failure;
	assert ram_address_width <= 21 report "address_decoder: at most 2MB at RAM_ADDR" severity failure;

	-------------------------------------------------------------------------
	-- Masters

	cpu_write_enable <= not(CPU_WRITE_N);

	arbiter : entity work.memory_arbiter
	generic map (low_memory=>low_memory, registered=>registered_decoder)
	port map (CLK=>CLK, RESET_N=>RESET_N,
		ANTIC_REQUEST=>ANTIC_FETCH, ANTIC_ADDR=>ANTIC_ADDR, ANTIC_READY=>antic_ready,
		DMA_REQUEST=>DMA_FETCH, DMA_ADDR=>DMA_ADDR, DMA_WRITE_ENABLE=>DMA_WRITE_ENABLE, DMA_WRITE_DATA=>DMA_WRITE_DATA, DMA_READY=>dma_ready,
		CPU_REQUEST=>CPU_FETCH, CPU_ADDR=>CPU_ADDR, CPU_WRITE_ENABLE=>cpu_write_enable, CPU_WRITE_DATA=>CPU_WRITE_DATA, CPU_READY=>cpu_ready,
		SAMPLE_REQUEST=>SAMPLE_RAM_REQUEST, SAMPLE_URGENT=>SAMPLE_RAM_URGENT, SAMPLE_ADDR=>SAMPLE_RAM_ADDR,
		SAMPLE_WRITE_ENABLE=>SAMPLE_RAM_WRITE_ENABLE, SAMPLE_WRITE_DATA=>SAMPLE_RAM_WRITE_DATA, SAMPLE_READY=>SAMPLE_RAM_READY,
		ANTIC_MAP=>antic_map, OTHER_ADDR=>other_addr, OTHER_WRITE_ENABLE=>other_write_enable, OTHER_IS_ANTIC=>other_is_antic, OTHER_MAP=>other_map,
		ANTIC_TAKEOVER=>antic_takeover, CPU_TAKEOVER=>cpu_takeover, CPU_WAIT=>cpu_bus_wait, PBI_RELEASE=>PBI_RELEASE,
		PBI_START_ANTIC=>pbi_start_antic, PBI_START_CPU=>pbi_start_cpu, PBI_CPU_WAIT=>PBI_CPU_WAIT, PBI_CYCLE=>pbi_cycle, CPU_WAITING=>cpu_waiting,
		START=>start, COMPLETE=>complete, ACTIVE=>active, CHOSEN=>chosen, IDLE_NEXT=>idle_next,
		DONE_EXEC=>done_exec, EXEC_ANTIC_COMPLETE=>exec_antic_complete, EXEC_DMA_COMPLETE=>exec_dma_complete, EXEC_CPU_COMPLETE=>exec_cpu_complete,
		STATE_OUT=>STATE_REG_OUT);

	MEMORY_READY_ANTIC <= antic_ready;
	MEMORY_READY_DMA <= dma_ready;
	MEMORY_READY_CPU <= cpu_ready;

	place <= chosen.place;
	memory_address <= place.high&chosen.addr(11 downto 0);

	atari_complete <= exec_cpu_complete or exec_antic_complete;
	atari_write_complete <= (exec_cpu_complete or exec_dma_complete) and chosen.write_enable;

	-------------------------------------------------------------------------
	-- Maps

	banks : entity work.ram_banks
	port map (CLK=>CLK, RESET_N=>RESET_N, ATARI800MODE=>ATARI800MODE, RAM_SELECT=>RAM_SELECT, PORTB=>PORTB,
		ADDR=>chosen.addr, WRITE_DATA=>chosen.write_data, WRITE_COMPLETE=>atari_write_complete,
		BANK=>bank, BANK_ANTIC=>bank_antic, BANK_CPU=>bank_cpu, SELF_TEST_IN_BANK=>self_test_in_bank, BASIC=>basic);

	other_bank_enable <= bank_antic when other_is_antic='1' else bank_cpu;

gen_atari_unreg : if system=system_atari and registered_decoder=0 generate
	freezer_for_antic : entity work.freezer_area
	port map (ADDR=>ANTIC_ADDR, WRITE_ENABLE=>'0', FREEZER_ENABLE=>FREEZER_ENABLE, FREEZER_STATE=>freezer_state, TAKE=>freezer_take_antic);
	freezer_for_others : entity work.freezer_area
	port map (ADDR=>other_addr, WRITE_ENABLE=>other_write_enable, FREEZER_ENABLE=>FREEZER_ENABLE, FREEZER_STATE=>freezer_state, TAKE=>freezer_take_other);

	map_for_antic : entity work.atari_map
	generic map (low_memory=>low_memory, internal_ram=>internal_ram)
	port map (ADDR=>ANTIC_ADDR, WRITE_ENABLE=>'0', ATARI800MODE=>ATARI800MODE, RAM_SELECT=>RAM_SELECT, ROM_IN_RAM=>ROM_IN_RAM,
		VBXE_SWITCH=>VBXE_SWITCH, VBXE_REG_BASE=>VBXE_REG_BASE, COVOX_SWITCH=>COVOX_SWITCH, PORTB=>PORTB, BASIC=>basic, MPD_N=>PBI_MPD_N,
		CART_ENABLE=>cart_enable, CART_RD4=>cart_emu_rd4, CART_RD5=>cart_emu_rd5, FREEZER_TAKE=>freezer_take_antic,
		BANK=>bank, BANK_ENABLE=>bank_antic, SELF_TEST_IN_BANK=>self_test_in_bank, MAP_OUT=>antic_map);
	map_for_others : entity work.atari_map
	generic map (low_memory=>low_memory, internal_ram=>internal_ram)
	port map (ADDR=>other_addr, WRITE_ENABLE=>other_write_enable, ATARI800MODE=>ATARI800MODE, RAM_SELECT=>RAM_SELECT, ROM_IN_RAM=>ROM_IN_RAM,
		VBXE_SWITCH=>VBXE_SWITCH, VBXE_REG_BASE=>VBXE_REG_BASE, COVOX_SWITCH=>COVOX_SWITCH, PORTB=>PORTB, BASIC=>basic, MPD_N=>PBI_MPD_N,
		CART_ENABLE=>cart_enable, CART_RD4=>cart_emu_rd4, CART_RD5=>cart_emu_rd5, FREEZER_TAKE=>freezer_take_other,
		BANK=>bank, BANK_ENABLE=>bank_cpu, SELF_TEST_IN_BANK=>self_test_in_bank, MAP_OUT=>other_map);
end generate;

gen_atari_reg : if system=system_atari and registered_decoder/=0 generate
	freezer_shared : entity work.freezer_area
	port map (ADDR=>other_addr, WRITE_ENABLE=>other_write_enable, FREEZER_ENABLE=>FREEZER_ENABLE, FREEZER_STATE=>freezer_state, TAKE=>freezer_take_other);
	freezer_take_antic <= freezer_take_other;

	map_shared : entity work.atari_map
	generic map (low_memory=>low_memory, internal_ram=>internal_ram)
	port map (ADDR=>other_addr, WRITE_ENABLE=>other_write_enable, ATARI800MODE=>ATARI800MODE, RAM_SELECT=>RAM_SELECT, ROM_IN_RAM=>ROM_IN_RAM,
		VBXE_SWITCH=>VBXE_SWITCH, VBXE_REG_BASE=>VBXE_REG_BASE, COVOX_SWITCH=>COVOX_SWITCH, PORTB=>PORTB, BASIC=>basic, MPD_N=>PBI_MPD_N,
		CART_ENABLE=>cart_enable, CART_RD4=>cart_emu_rd4, CART_RD5=>cart_emu_rd5, FREEZER_TAKE=>freezer_take_other,
		BANK=>bank, BANK_ENABLE=>other_bank_enable, SELF_TEST_IN_BANK=>self_test_in_bank, MAP_OUT=>other_map);
	antic_map <= memory_map_none;
end generate;

gen_5200_unreg : if system=system_5200 and registered_decoder=0 generate
	freezer_take_antic <= '0';
	freezer_take_other <= '0';

	map_for_antic : entity work.atari5200_map
	generic map (low_memory=>low_memory, internal_ram=>internal_ram)
	port map (ADDR=>ANTIC_ADDR, WRITE_ENABLE=>'0', ROM_IN_RAM=>ROM_IN_RAM, MAP_OUT=>antic_map);
	map_for_others : entity work.atari5200_map
	generic map (low_memory=>low_memory, internal_ram=>internal_ram)
	port map (ADDR=>other_addr, WRITE_ENABLE=>other_write_enable, ROM_IN_RAM=>ROM_IN_RAM, MAP_OUT=>other_map);
end generate;

gen_5200_reg : if system=system_5200 and registered_decoder/=0 generate
	freezer_take_antic <= '0';
	freezer_take_other <= '0';

	map_shared : entity work.atari5200_map
	generic map (low_memory=>low_memory, internal_ram=>internal_ram)
	port map (ADDR=>other_addr, WRITE_ENABLE=>other_write_enable, ROM_IN_RAM=>ROM_IN_RAM, MAP_OUT=>other_map);
	antic_map <= memory_map_none;
end generate;

	-------------------------------------------------------------------------
	-- PBI

	bus_d800 <= PBI_BUS_D800 and not(ATARI800MODE);

	pbi_cycles1 : entity work.pbi_cycles
	port map (CLK=>CLK, RESET_N=>RESET_N,
		PBI_REGIONS=>PBI_REGIONS, PBI_TAKEOVER=>PBI_TAKEOVER, CPU_FREEZER_TAKE=>freezer_take_other, ANTIC_FREEZER_TAKE=>freezer_take_antic,
		PBI_WINDOW=>PBI_WINDOW, PBI_RELEASE=>PBI_RELEASE, PBI_REQUEST_COMPLETE=>PBI_REQUEST_COMPLETE,
		PBI_BUS_8000=>PBI_BUS_8000, PBI_BUS_A000=>PBI_BUS_A000, PBI_BUS_D800=>bus_d800,
		EMU_CART_ENABLE=>cart_enable, FREEZER_ACTIVE=>freezer_active, VBXE_SWITCH=>VBXE_SWITCH, VBXE_REG_BASE=>VBXE_REG_BASE,
		CPU_ADDR=>CPU_ADDR, ANTIC_ADDR=>ANTIC_ADDR, ANTIC_FETCH=>ANTIC_FETCH,
		PBI_CYCLE=>pbi_cycle, CPU_WAITING=>cpu_waiting, CPU_READY=>cpu_ready, ANTIC_READY=>antic_ready,
		CPU_TAKEOVER=>cpu_takeover, CPU_WAIT=>cpu_bus_wait, ANTIC_TAKEOVER=>antic_takeover, ANTIC_START=>antic_early_start);

	PBI_REQUEST <= pbi_start_cpu or (pbi_start_antic and not(PBI_REGIONS)) or antic_early_start; -- with regions ANTIC's has started before
	PBI_WR_ENABLE <= pbi_start_cpu and cpu_write_enable;
	PBI_ADDR <= chosen.addr;
	PBI_BUS_ADDR <= ANTIC_ADDR when (antic_early_start='1' or (registered_decoder/=0 and pbi_start_antic='1'))
		else CPU_ADDR when (registered_decoder/=0 and pbi_start_cpu='1')
		else chosen.addr;

	-------------------------------------------------------------------------
	-- Emulated cartridge. It only matters where the map selects it, so S4 and S5 don't need the rest of the selection

	cart_enable <= or_reduce(CART_SELECT);
	cart_s4_n <= '0' when chosen.addr(15 downto 13)="100" else '1';
	cart_s5_n <= '0' when chosen.addr(15 downto 13)="101" else '1';
	cart_cctl_n <= not(place.cart_control);
	cart_rw <= not(chosen.write_enable);

	cart : entity work.CartLogic
	port map (clk=>CLK, clk_enable=>atari_complete, cart_mode=>CART_SELECT,
		a=>chosen.addr(12 downto 0), d_in=>chosen.write_data, rw=>cart_rw, cctl_n=>cart_cctl_n,
		s4_n=>cart_s4_n, s5_n=>cart_s5_n, s4_n_out=>open, s5_n_out=>open, rd4=>cart_emu_rd4, rd5=>cart_emu_rd5,
		cart_address=>cart_address, cart_address_enable=>open, cctl_dout=>cart_control_dout, cctl_dout_enable=>cart_control_dout_enable);

	cart_control_data <= cart_control_dout when cart_control_dout_enable else x"FF";
	CART_TRIG3_OUT <= CART_RD5 or cart_emu_rd5;

	CPU_BANK_OUT <= bank;
	CPU_BANK_ENABLE_OUT <= bank_cpu;
	CPU_SELF_TEST_IN_BANK_OUT <= self_test_in_bank;
	CPU_BASIC_OUT <= basic;
	CPU_CART_ENABLE_OUT <= cart_enable;
	CPU_CART_RD4_OUT <= cart_emu_rd4;
	CPU_CART_RD5_OUT <= cart_emu_rd5;

	-------------------------------------------------------------------------
	-- Freezer

	freezer_activate_n <= not(FREEZER_ENABLE and FREEZER_ACTIVATE);
	freezer_rw <= not(chosen.write_enable_freezer);

	freezer : entity work.FreezerLogic
	port map (clk=>CLK, reset_n=>RESET_N, clk_enable=>atari_complete, cpu_cycle=>exec_cpu_complete, activate_n=>freezer_activate_n, dualpokey_n=>'0',
		a=>chosen.addr, d_in=>chosen.write_data, rw=>freezer_rw, disable_atari=>open,
		access_type=>freezer_access_type, access_address=>freezer_address,
		request=>freezer_request, request_complete=>freezer_complete, d_out=>freezer_dout, state_out=>freezer_state);

	FREEZER_STATE_OUT <= freezer_state;
	freezer_active <= FREEZER_ENABLE and or_reduce(freezer_state);
	freezer_itself <= freezer_access_type(0) and not(freezer_access_type(1));
	freezer_memory <= freezer_access_type(1);
	freezer_request <= start and place.freezer and freezer_itself;

	-------------------------------------------------------------------------
	-- Memories and chips

	WRITE_DATA <= CPU_WRITE_DATA when (registered_decoder/=0 and pbi_start_cpu='1') else chosen.write_data;

	RAM_REQUEST <= start and place.ram and not(memac_take);
	RAM_ADDR <= memory_address(ram_address_width-1 downto 0);
	RAM_WR_ENABLE <= chosen.write_enable;

	ROM_REQUEST <= start and place.rom;
	ROM_ADDR <= memory_address(21 downto 0);
	ROM_WR_ENABLE <= place.rom and chosen.write_enable;

	SDRAM_REQUEST <= start and ((place.sdram and not(memac_take)) or (place.freezer and freezer_memory));
	SDRAM_WRITE_EN <= chosen.write_enable;
	sdram_address1 : entity work.sdram_address
	generic map (low_memory=>low_memory)
	port map (PLACE=>place, MEMORY_ADDRESS=>memory_address, FREEZER_ROM=>freezer_access_type(0), FREEZER_ADDRESS=>freezer_address,
		CART_ADDRESS=>cart_address, SDRAM_ADDR=>SDRAM_ADDR);

	GTIA_WR_ENABLE <= active and place.gtia and chosen.write_enable;
	ANTIC_WR_ENABLE <= active and place.antic and chosen.write_enable;
	PIA_WR_ENABLE <= active and place.pia and chosen.write_enable;
	PIA_RD_ENABLE <= active and place.pia;

	POKEY_REQUEST <= start and place.pokey;
	POKEY_ADDR <= "100000"&chosen.addr(1 downto 0) when place.covox='1' else chosen.addr(7 downto 0);
	POKEY_WRITE_N <= not(chosen.write_enable);

	VBXE_WRITE_ENABLE <= active and place.vbxe and chosen.write_enable;
	VBXE_SOFT_RESET <= active and place.gtia and chosen.write_enable and chosen.addr(7) when system=system_atari else '0';
	vbxe_hide1 : entity work.vbxe_hide
	port map (CLK=>CLK, RESET_N=>RESET_N, HALT=>HALT, VBXE_SWITCH=>VBXE_SWITCH, CPU_FETCH=>CPU_FETCH, IDLE_NEXT=>idle_next, HIDE=>VBXE_HIDE);

	memac_take <= place.memac and MEMAC_CHECK;
	MEMAC_ADDRESS <= chosen.addr;
	MEMAC_CPU_ACCESS <= chosen.by_cpu or chosen.by_dma;
	MEMAC_ANTIC_ACCESS <= chosen.by_antic;
	MEMAC_REQUEST <= start and memac_take;
	MEMAC_WRITE_ENABLE <= chosen.write_enable;
	MEMAC_DATA_WRITE <= chosen.write_data;

	data_select : entity work.memory_data_select
	port map (CLK=>CLK, RESET_N=>RESET_N,
		PLACE=>place, MEMAC_TAKE=>memac_take, PBI_TAKE=>pbi_cycle, FREEZER_MEMORY=>freezer_memory, FREEZER_ITSELF=>freezer_itself,
		BUS_COMPLETE=>atari_complete, WRITE_ENABLE=>chosen.write_enable, WRITE_DATA=>chosen.write_data,
		GTIA_DATA=>GTIA_DATA, CACHE_GTIA_DATA=>CACHE_GTIA_DATA, ANTIC_DATA=>ANTIC_DATA, CACHE_ANTIC_DATA=>CACHE_ANTIC_DATA,
		VBXE_DATA=>VBXE_DATA, CACHE_VBXE_DATA=>CACHE_VBXE_DATA, PIA_DATA=>PIA_DATA, CART_CONTROL_DATA=>cart_control_data,
		POKEY_DATA=>POKEY_DATA, CACHE_POKEY_DATA=>CACHE_POKEY_DATA, POKEY_COMPLETE=>POKEY_REQUEST_COMPLETE,
		ROM_DATA=>ROM_DATA, ROM_COMPLETE=>ROM_REQUEST_COMPLETE,
		RAM_DATA=>RAM_DATA, RAM_COMPLETE=>RAM_REQUEST_COMPLETE,
		SDRAM_DATA=>SDRAM_DATA, SDRAM_COMPLETE=>SDRAM_REQUEST_COMPLETE,
		MEMAC_DATA=>MEMAC_DATA_READ, MEMAC_COMPLETE=>MEMAC_REQUEST_COMPLETE,
		PBI_DATA=>PBI_DATA, PBI_COMPLETE=>PBI_REQUEST_COMPLETE,
		FREEZER_DATA=>freezer_dout, FREEZER_COMPLETE=>freezer_complete,
		DATA=>data_raw, CACHE_DATA=>cache_data_raw, COMPLETE=>complete);

gen_data_unreg : if registered_decoder = 0 generate
	MEMORY_DATA <= data_raw;
	MEMORY_CACHE_DATA <= cache_data_raw;
end generate;

gen_data_reg : if registered_decoder /= 0 generate
	signal data_reg, data_next : std_logic_vector(7 downto 0);
	signal cache_data_reg, cache_data_next : std_logic_vector(7 downto 0);
begin
	process(CLK, RESET_N)
	begin
		if (RESET_N = '0') then
			data_reg <= (others => '0');
			cache_data_reg <= (others => '1');
		elsif (CLK'event and CLK = '1') then
			data_reg <= data_next;
			cache_data_reg <= cache_data_next;
		end if;
	end process;

	data_next <= data_raw when done_exec = '1' else data_reg;
	cache_data_next <= cache_data_raw when done_exec = '1' else cache_data_reg;

	MEMORY_DATA <= data_reg;
	MEMORY_CACHE_DATA <= cache_data_reg;
end generate;
END vhdl;

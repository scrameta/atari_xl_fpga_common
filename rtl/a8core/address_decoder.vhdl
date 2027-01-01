---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- Connects the bus masters (6502, ANTIC, the firmware's DMA and PokeyMAX's sample RAM) to the memories and chips.
--  dma_request         the firmware's accesses, in registers
--  memory_arbiter      who is next, and holds that access until it is complete
--  pbi_cycles          which accesses are cycles on the real bus
--  ram_banks           what the program has switched in
--  atari_map           where an access goes, on the original MMU's equations (mmu.vhdl). One for ANTIC and one for the others
--  atari5200_map       the same for the 5200
--  freezer_area        which addresses the freezer has taken
--  firmware_map        and for the firmware, which sees all memories without banks
--  memory_data_select  the data, and when it is complete
-- The maps work at the same time as the arbiter, and it chooses between their results: this is the longest path of the core.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use IEEE.STD_LOGIC_MISC.all;
USE work.address_decoder_pkg.all;

ENTITY address_decoder IS
GENERIC
(
	low_memory : integer := 0; -- 0=8MB of SDRAM, 1=1MB, 2=512KB
	system : integer := 0; -- 0=Atari XL/XE, 10=Atari5200 (space left for more systems)
	internal_ram : integer := 0; -- size of the memory at RAM_ADDR, a power of 2. Above it RAM banks are in SDRAM. 0=all in SDRAM
	ram_address_width : integer := 19; -- of RAM_ADDR. 21 for 2MB, which is all that the firmware's map has room for
	covox : integer := 0 -- 1=writes to $D6xx go to PokeyMAX's covox
);
PORT 
( 
	CLK : IN STD_LOGIC;

	-- bus masters, see memory_arbiter. All keep their request, address and data until their MEMORY_READY
	CPU_ADDR : IN STD_LOGIC_VECTOR(15 DOWNTO 0);
	CPU_FETCH : in std_logic;
	CPU_WRITE_N : IN STD_LOGIC;
	CPU_WRITE_DATA : in std_logic_vector(7 downto 0);	
	
	ANTIC_ADDR : IN STD_LOGIC_VECTOR(15 DOWNTO 0);
	ANTIC_FETCH : IN STD_LOGIC;

	DMA_ADDR : in std_logic_vector(23 downto 0);	
	DMA_FETCH : in std_logic;
	DMA_READ_ENABLE : in std_logic;
	DMA_32BIT_WRITE_ENABLE : in std_logic; -- common case
	DMA_16BIT_WRITE_ENABLE : in std_logic; -- for sram
	DMA_8BIT_WRITE_ENABLE : in std_logic; -- for hardware regs	
	DMA_WRITE_DATA : in std_logic_vector(31 downto 0);
	
	-- PokeyMAX's sample RAM: 64K of SDRAM, low_memory=0 only. Request, address and data held until ready
	SAMPLE_RAM_REQUEST : in std_logic := '0';
	SAMPLE_RAM_URGENT : in std_logic := '0'; -- the 6502 waits until this is 0 again
	SAMPLE_RAM_WRITE_ENABLE : in std_logic := '0';
	SAMPLE_RAM_ADDR : in std_logic_vector(15 downto 0) := (others=>'0');
	SAMPLE_RAM_WRITE_DATA : in std_logic_vector(7 downto 0) := (others=>'0');
	SAMPLE_RAM_READY : out std_logic; -- one clock, read data on SDRAM_DATA(7 downto 0)
	
	-- VBXE
	VBXE_SWITCH : in std_logic := '0'; -- is VBXE enabled (by the user)?
	VBXE_REG_BASE : in std_logic := '0'; -- 0 -> $D640, 1 -> $D740
	VBXE_DATA : in std_logic_vector(7 downto 0) := (others => '1');
	CACHE_VBXE_DATA : in std_logic_vector(7 downto 0) := (others => '1');
	VBXE_WRITE_ENABLE : out std_logic;
	VBXE_SOFT_RESET : out std_logic; -- comes from any $8x write to GTIA

	-- For the firmware's menu. HALT is its request to pause the 6502. VBXE_HIDE follows it when no access that could be to
	-- VBXE's memory is going on. The 6502 has to stay paused until VBXE_HIDE is 0 again.
	HALT : in std_logic := '0';
	VBXE_HIDE : out std_logic;

	-- VBXE MEMAC
	memac_address : out std_logic_vector(15 downto 0);
	memac_write_enable : out std_logic;
	memac_cpu_access : out std_logic;
	memac_antic_access : out std_logic;
	memac_check : in std_logic := '0';
	memac_data_write : out std_logic_vector(7 downto 0);
	memac_data_read : in std_logic_vector(7 downto 0) := (others => '0');
	memac_request : out std_logic;
	memac_request_complete : in std_logic := '0';

	-- sources of data
	ROM_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	GTIA_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CACHE_GTIA_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	POKEY_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CACHE_POKEY_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	ANTIC_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	CACHE_ANTIC_DATA : IN STD_LOGIC_VECTOR(7 downto 0);	
	PIA_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	RAM_DATA : IN STD_LOGIC_VECTOR(15 downto 0);
	PBI_DATA : in std_logic_Vector(7 downto 0);

	-- pbi external acccess!
	PBI_TAKEOVER : in std_logic;
	PBI_RELEASE : in std_logic := '0';

	-- pbi and cartridge only in their regions, see pbi_area. Then PBI_TAKEOVER is not used
	PBI_REGIONS : in std_logic := '0';
	PBI_WINDOW : in std_logic := '0'; -- a bus cycle can start now
	PBI_BUS_8000 : in std_logic := '0'; -- these may be external
	PBI_BUS_A000 : in std_logic := '0';
	PBI_BUS_D800 : in std_logic := '0';
	
	-- completion flags
	RAM_REQUEST_COMPLETE : IN STD_LOGIC;
	ROM_REQUEST_COMPLETE : IN STD_LOGIC;
	PBI_REQUEST_COMPLETE : IN STD_LOGIC;
	POKEY_REQUEST_COMPLETE : IN STD_LOGIC;
	COVOX_SWITCH : IN STD_LOGIC := '1'; -- 0: as with covox=0
	
	-- configuration options	
	PORTB : IN STD_LOGIC_VECTOR(7 downto 0);
	
	reset_n : in std_logic;

	rom_in_ram : in std_logic;

	atari800mode : in std_logic := '0';
	
	cart_select : in std_logic_vector(5 downto 0);
	
	ram_select : in std_logic_vector(2 downto 0);
	
	CART_RD5 : in std_logic;
	PBI_MPD_N : in std_logic;
	
	-- Memory read mux output
	MEMORY_DATA : OUT STD_LOGIC_VECTOR(31 downto 0);
	
	-- The access is complete, and for a read the data is on MEMORY_DATA in this clock only
	MEMORY_READY_ANTIC : OUT STD_LOGIC;
	MEMORY_READY_DMA : OUT STD_LOGIC;
	MEMORY_READY_CPU : out std_logic;	
	
	-- Each chip does not have whole address bus, so several are addressed at once
	-- For reads not an issue, but for writes we need to only write to a single place!
		-- these all take 1 cycle, so fine to leave device selected in general
	GTIA_WR_ENABLE : OUT STD_LOGIC;
	ANTIC_WR_ENABLE : OUT STD_LOGIC;
	PIA_WR_ENABLE : OUT STD_LOGIC;
	PIA_RD_ENABLE : OUT STD_LOGIC; -- ... except PIA takes action on reads!
	RAM_WR_ENABLE : OUT STD_LOGIC;	
	ROM_WR_ENABLE : OUT STD_LOGIC;	
	PBI_WR_ENABLE : OUT STD_LOGIC;
 	
	-- ROM and RAM have extended address busses to allow for bank switching etc.
	ROM_ADDR : OUT STD_LOGIC_VECTOR(21 downto 0);
	RAM_ADDR : OUT STD_LOGIC_VECTOR(ram_address_width-1 downto 0);
	PBI_ADDR : out  std_logic_vector(15 downto 0);
	PBI_BUS_ADDR : out std_logic_vector(15 downto 0); -- PBI_ADDR, or ANTIC's when it asks for the bus early
	PBI_CPU_WAIT : out std_logic; -- the 6502 waits for the next bus cycle, and the memory is free
	
	RAM_REQUEST : out std_logic;
	ROM_REQUEST : out std_logic;
	PBI_REQUEST : out std_logic;
	POKEY_REQUEST : out std_logic; -- PokeyMAX takes 3 clocks longer than the other chips, or more
	POKEY_ADDR : out std_logic_vector(7 downto 0);
	POKEY_WRITE_N : out std_logic;
	
	CART_TRIG3_OUT: out std_logic;
	
	-- width of access
	WIDTH_8bit_ACCESS : out std_logic;
	WIDTH_16bit_ACCESS : out std_logic;
	WIDTH_32bit_ACCESS : out std_logic;
	
	SDRAM_ADDR : out std_logic_vector(22 downto 0); -- 1 extra bit for byte alignment
	SDRAM_READ_EN : out std_logic; -- if no reads pending may be a good time to do a refresh
	SDRAM_WRITE_EN : out std_logic;
	SDRAM_REQUEST : out std_logic;
	SDRAM_REQUEST_COMPLETE : in std_logic;
	SDRAM_DATA : in std_logic_vector(31 downto 0);
	
	WRITE_DATA : out std_logic_vector(31 downto 0);
	
	freezer_enable: in std_logic;
	freezer_activate: in std_logic;
	freezer_state_out: out std_logic_vector(2 downto 0);

	-- debugging!
	state_reg_out: out std_logic_vector(1 downto 0)
);

END address_decoder;

ARCHITECTURE vhdl OF address_decoder IS
	-- masters
	signal dma_fetch_reg : std_logic;
	signal dma_addr_reg : std_logic_vector(15 downto 0);
	signal dma_write_data_reg : std_logic_vector(31 downto 0);
	signal dma_write_enable_reg : std_logic;
	signal dma_width_reg : std_logic_vector(2 downto 0);
	signal dma_map_reg : memory_map_t;

	signal antic_map : memory_map_t;
	signal other_addr : std_logic_vector(15 downto 0); -- 6502, or DMA in its place
	signal other_write_enable : std_logic;
	signal other_map : memory_map_t;

	signal antic_ready : std_logic;
	signal dma_ready : std_logic;
	signal cpu_ready : std_logic;

	-- the access in progress
	signal start_request : std_logic;
	signal request_complete : std_logic;
	signal active : std_logic;
	signal addr_next : std_logic_vector(15 downto 0);
	signal place : memory_map_t;
	signal write_data_next : std_logic_vector(31 downto 0);
	signal write_enable_next : std_logic;
	signal write_enable_freezer_next : std_logic;
	signal width_next : std_logic_vector(2 downto 0);
	signal idle_next : std_logic;
	signal memory_address : std_logic_vector(22 downto 0); -- in RAM, SDRAM or ROM
	signal memory_data_int : std_logic_vector(31 downto 0);

	signal atari_clk_enable : std_logic; -- last clock of an access by the 6502 or ANTIC
	signal atari_write_complete : std_logic; -- also by DMA

	-- PBI
	signal pbi_cycle : std_logic;
	signal cpu_waiting : std_logic;
	signal bus_d800 : std_logic;
	signal cpu_takeover : std_logic;
	signal cpu_bus_wait : std_logic;
	signal antic_takeover : std_logic;
	signal antic_bus_start : std_logic;
	signal arbiter_pbi_request : std_logic;

	-- banks
	signal bank : std_logic_vector(8 downto 0);
	signal bank_all : std_logic;
	signal bank_antic : std_logic;
	signal bank_cpu : std_logic;
	signal bank_enable_antic : std_logic;
	signal bank_enable_cpu : std_logic;
	signal self_test_in_bank : std_logic;
	signal basic : std_logic;

	-- emulated cartridge
	signal emu_cart_enable : std_logic;
	signal emu_cart_cctl_n : std_logic;
	signal emu_cart_rw : std_logic;
	signal emu_cart_s4_n : std_logic;
	signal emu_cart_s5_n : std_logic;
	signal emu_cart_rd4 : std_logic;
	signal emu_cart_rd5 : std_logic;
	signal emu_cart_address : std_logic_vector(20 downto 0);
	signal emu_cart_cctl_dout : std_logic_vector(7 downto 0);
	signal emu_cart_cctl_dout_enable : boolean;
	signal cart_control_data : std_logic_vector(7 downto 0);

	-- freezer
	signal freezer_activate_n : std_logic;
	signal freezer_rw : std_logic;
	signal freezer_access_type : std_logic_vector(1 downto 0);
	signal freezer_access_address : std_logic_vector(16 downto 0);
	signal freezer_dout : std_logic_vector(7 downto 0);
	signal freezer_request : std_logic;
	signal freezer_request_complete : std_logic;
	signal freezer_state : std_logic_vector(2 downto 0);
	signal freezer_active : std_logic;
	signal freezer_take_antic : std_logic;
	signal freezer_take_other : std_logic;
	signal freezer_memory : std_logic;
	signal freezer_itself : std_logic;

	signal memac_take : std_logic;

	signal sdram_cart_address : std_logic_vector(22 downto 0);
	signal sdram_freezer_ram_address : std_logic_vector(22 downto 0);
	signal sdram_freezer_rom_address : std_logic_vector(22 downto 0);

	signal last_bus_reg : std_logic_vector(7 downto 0);
	signal last_bus_next : std_logic_vector(7 downto 0);
	signal vbxe_hide_reg : std_logic;
	signal vbxe_hide_next : std_logic;
BEGIN
	assert internal_ram <= 2**ram_address_width report "address_decoder: internal_ram doesn't fit in ram_address_width" severity failure;
	assert ram_address_width <= 21 report "address_decoder: at most 2MB at RAM_ADDR" severity failure;

	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			last_bus_reg <= (others=>'0');
			vbxe_hide_reg <= '0';
		elsif (CLK'event and CLK='1') then
			last_bus_reg <= last_bus_next;
			vbxe_hide_reg <= vbxe_hide_next;
		end if;
	end process;

	-------------------------------------------------------------------------
	-- Who: the masters

	dma_request1 : entity work.dma_request
	port map (CLK=>CLK, RESET_N=>RESET_N,
		FETCH=>DMA_FETCH, ADDR=>DMA_ADDR, READ_ENABLE=>DMA_READ_ENABLE, WRITE_32BIT_ENABLE=>DMA_32BIT_WRITE_ENABLE,
		WRITE_16BIT_ENABLE=>DMA_16BIT_WRITE_ENABLE, WRITE_8BIT_ENABLE=>DMA_8BIT_WRITE_ENABLE, WRITE_DATA=>DMA_WRITE_DATA, READY=>dma_ready,
		FETCH_REG=>dma_fetch_reg, ADDR_REG=>dma_addr_reg, WRITE_DATA_REG=>dma_write_data_reg, WRITE_ENABLE_REG=>dma_write_enable_reg,
		WIDTH_REG=>dma_width_reg, MAP_REG=>dma_map_reg);

	arbiter : entity work.memory_arbiter
	generic map (low_memory=>low_memory)
	port map (CLK=>CLK, RESET_N=>RESET_N,
		ANTIC_FETCH=>ANTIC_FETCH, ANTIC_ADDR=>ANTIC_ADDR, ANTIC_MAP=>antic_map, ANTIC_READY=>antic_ready,
		DMA_FETCH=>dma_fetch_reg, DMA_ADDR=>dma_addr_reg, DMA_WRITE_DATA=>dma_write_data_reg, DMA_WRITE_ENABLE=>dma_write_enable_reg,
		DMA_WIDTH=>dma_width_reg, DMA_MAP=>dma_map_reg, DMA_READY=>dma_ready,
		CPU_FETCH=>CPU_FETCH, CPU_ADDR=>CPU_ADDR, CPU_WRITE_N=>CPU_WRITE_N, CPU_WRITE_DATA=>CPU_WRITE_DATA, CPU_READY=>cpu_ready,
		SAMPLE_REQUEST=>SAMPLE_RAM_REQUEST, SAMPLE_URGENT=>SAMPLE_RAM_URGENT, SAMPLE_WRITE_ENABLE=>SAMPLE_RAM_WRITE_ENABLE,
		SAMPLE_ADDR=>SAMPLE_RAM_ADDR, SAMPLE_WRITE_DATA=>SAMPLE_RAM_WRITE_DATA, SAMPLE_READY=>SAMPLE_RAM_READY,
		OTHER_ADDR=>other_addr, OTHER_WRITE_ENABLE=>other_write_enable, OTHER_MAP=>other_map,
		PBI_REGIONS=>PBI_REGIONS, PBI_RELEASE=>PBI_RELEASE, CPU_TAKEOVER=>cpu_takeover, CPU_WAIT=>cpu_bus_wait, ANTIC_TAKEOVER=>antic_takeover,
		PBI_REQUEST=>arbiter_pbi_request, PBI_WRITE_ENABLE=>PBI_WR_ENABLE, PBI_CPU_WAIT=>PBI_CPU_WAIT, PBI_CYCLE=>pbi_cycle, CPU_WAITING=>cpu_waiting,
		REQUEST=>start_request, COMPLETE=>request_complete, ACTIVE=>active, ADDR=>addr_next, MAP_OUT=>place, WRITE_DATA=>write_data_next,
		WRITE_ENABLE=>write_enable_next, WRITE_ENABLE_FREEZER=>write_enable_freezer_next, WIDTH=>width_next,
		FOR_CPU=>memac_cpu_access, FOR_ANTIC=>memac_antic_access, IDLE_NEXT=>idle_next, STATE_OUT=>state_reg_out);

	MEMORY_READY_ANTIC <= antic_ready;
	MEMORY_READY_DMA <= dma_ready;
	MEMORY_READY_CPU <= cpu_ready;

	atari_clk_enable <= cpu_ready or antic_ready;
	atari_write_complete <= (cpu_ready or antic_ready or (dma_ready and place.atari)) and write_enable_next;

	-- PBI
	bus_d800 <= PBI_BUS_D800 and not(ATARI800MODE);

	pbi_cycles1 : entity work.pbi_cycles
	port map (CLK=>CLK, RESET_N=>RESET_N,
		PBI_REGIONS=>PBI_REGIONS, PBI_TAKEOVER=>PBI_TAKEOVER, CPU_FREEZER_TAKE=>freezer_take_other, ANTIC_FREEZER_TAKE=>freezer_take_antic, PBI_WINDOW=>PBI_WINDOW, PBI_RELEASE=>PBI_RELEASE, PBI_REQUEST_COMPLETE=>PBI_REQUEST_COMPLETE,
		PBI_BUS_8000=>PBI_BUS_8000, PBI_BUS_A000=>PBI_BUS_A000, PBI_BUS_D800=>bus_d800, EMU_CART_ENABLE=>emu_cart_enable,
		FREEZER_ACTIVE=>freezer_active, VBXE_SWITCH=>VBXE_SWITCH, VBXE_REG_BASE=>VBXE_REG_BASE,
		CPU_ADDR=>CPU_ADDR, ANTIC_ADDR=>ANTIC_ADDR, ANTIC_FETCH=>ANTIC_FETCH,
		PBI_CYCLE=>pbi_cycle, CPU_WAITING=>cpu_waiting, CPU_READY=>cpu_ready, ANTIC_READY=>antic_ready,
		CPU_TAKEOVER=>cpu_takeover, CPU_WAIT=>cpu_bus_wait, ANTIC_TAKEOVER=>antic_takeover, ANTIC_START=>antic_bus_start);

	PBI_REQUEST <= arbiter_pbi_request or antic_bus_start;
	PBI_ADDR <= addr_next;
	PBI_BUS_ADDR <= ANTIC_ADDR when antic_bus_start='1' else addr_next;

	-------------------------------------------------------------------------
	-- Where: the memory maps

	banks : entity work.ram_banks
	port map (CLK=>CLK, RESET_N=>RESET_N, ATARI800MODE=>ATARI800MODE, RAM_SELECT=>RAM_SELECT, PORTB=>PORTB,
		ADDR=>addr_next, WRITE_DATA=>write_data_next(7 downto 0), WRITE_COMPLETE=>atari_write_complete,
		BANK=>bank, BANK_ALL=>bank_all, BANK_ANTIC=>bank_antic, BANK_CPU=>bank_cpu, SELF_TEST_IN_BANK=>self_test_in_bank, BASIC=>basic);
	bank_enable_antic <= bank_all or bank_antic;
	bank_enable_cpu <= bank_all or bank_cpu;

gen_atari : if system=0 generate
	freezer_for_antic : entity work.freezer_area
	port map (ADDR=>ANTIC_ADDR, WRITE_ENABLE=>'0', FREEZER_ENABLE=>FREEZER_ENABLE, FREEZER_STATE=>freezer_state, TAKE=>freezer_take_antic);
	freezer_for_others : entity work.freezer_area
	port map (ADDR=>other_addr, WRITE_ENABLE=>other_write_enable, FREEZER_ENABLE=>FREEZER_ENABLE, FREEZER_STATE=>freezer_state, TAKE=>freezer_take_other);

	map_for_antic : entity work.atari_map
	generic map (low_memory=>low_memory, internal_ram=>internal_ram, covox=>covox)
	port map (ADDR=>ANTIC_ADDR, WRITE_ENABLE=>'0', ATARI800MODE=>ATARI800MODE, RAM_SELECT=>RAM_SELECT, ROM_IN_RAM=>ROM_IN_RAM,
		VBXE_SWITCH=>VBXE_SWITCH, VBXE_REG_BASE=>VBXE_REG_BASE, COVOX_SWITCH=>COVOX_SWITCH, PORTB=>PORTB, BASIC=>basic, MPD_N=>PBI_MPD_N,
		CART_ENABLE=>emu_cart_enable, CART_RD4=>emu_cart_rd4, CART_RD5=>emu_cart_rd5, FREEZER_TAKE=>freezer_take_antic,
		BANK=>bank, BANK_ENABLE=>bank_enable_antic, SELF_TEST_IN_BANK=>self_test_in_bank, MAP_OUT=>antic_map);
	map_for_others : entity work.atari_map
	generic map (low_memory=>low_memory, internal_ram=>internal_ram, covox=>covox)
	port map (ADDR=>other_addr, WRITE_ENABLE=>other_write_enable, ATARI800MODE=>ATARI800MODE, RAM_SELECT=>RAM_SELECT, ROM_IN_RAM=>ROM_IN_RAM,
		VBXE_SWITCH=>VBXE_SWITCH, VBXE_REG_BASE=>VBXE_REG_BASE, COVOX_SWITCH=>COVOX_SWITCH, PORTB=>PORTB, BASIC=>basic, MPD_N=>PBI_MPD_N,
		CART_ENABLE=>emu_cart_enable, CART_RD4=>emu_cart_rd4, CART_RD5=>emu_cart_rd5, FREEZER_TAKE=>freezer_take_other,
		BANK=>bank, BANK_ENABLE=>bank_enable_cpu, SELF_TEST_IN_BANK=>self_test_in_bank, MAP_OUT=>other_map);
end generate;

gen_atari5200 : if system=10 generate
	freezer_take_antic <= '0';
	freezer_take_other <= '0';

	map_for_antic : entity work.atari5200_map
	generic map (low_memory=>low_memory, internal_ram=>internal_ram)
	port map (ADDR=>ANTIC_ADDR, WRITE_ENABLE=>'0', ROM_IN_RAM=>ROM_IN_RAM, MAP_OUT=>antic_map);
	map_for_others : entity work.atari5200_map
	generic map (low_memory=>low_memory, internal_ram=>internal_ram)
	port map (ADDR=>other_addr, WRITE_ENABLE=>other_write_enable, ROM_IN_RAM=>ROM_IN_RAM, MAP_OUT=>other_map);
end generate;

	memory_address <= place.high&addr_next(11 downto 0);

	-- Emulated cartridge. These only matter where the map selects it, so they don't need the rest of the selection
	emu_cart_enable <= '0' when CART_SELECT="000000" else '1';
	emu_cart_s4_n <= '0' when addr_next(15 downto 13)="100" else '1';
	emu_cart_s5_n <= '0' when addr_next(15 downto 13)="101" else '1';
	emu_cart_cctl_n <= not(place.cart_control);
	emu_cart_rw <= not(write_enable_next);

	emu_cart : entity work.CartLogic
	port map (clk=>CLK, clk_enable=>atari_clk_enable, cart_mode=>CART_SELECT, a=>addr_next(12 downto 0), cctl_n=>emu_cart_cctl_n,
		d_in=>write_data_next(7 downto 0), rw=>emu_cart_rw, s4_n=>emu_cart_s4_n, s5_n=>emu_cart_s5_n, s4_n_out=>open, s5_n_out=>open,
		rd4=>emu_cart_rd4, rd5=>emu_cart_rd5, cart_address=>emu_cart_address, cart_address_enable=>open,
		cctl_dout=>emu_cart_cctl_dout, cctl_dout_enable=>emu_cart_cctl_dout_enable);

	cart_control_data <= emu_cart_cctl_dout when emu_cart_cctl_dout_enable else x"FF";
	CART_TRIG3_OUT <= CART_RD5 or emu_cart_rd5;

	-- Freezer
	freezer_activate_n <= not(FREEZER_ENABLE and FREEZER_ACTIVATE);
	freezer_rw <= not(write_enable_freezer_next);

	freezer : entity work.FreezerLogic
	port map (clk=>CLK, clk_enable=>atari_clk_enable, cpu_cycle=>cpu_ready, a=>addr_next, d_in=>write_data_next(7 downto 0), rw=>freezer_rw,
		reset_n=>RESET_N, activate_n=>freezer_activate_n, dualpokey_n=>'0', disable_atari=>open, access_type=>freezer_access_type,
		access_address=>freezer_access_address, d_out=>freezer_dout, request=>freezer_request, request_complete=>freezer_request_complete,
		state_out=>freezer_state);

	FREEZER_STATE_OUT <= freezer_state;
	freezer_active <= FREEZER_ENABLE and or_reduce(freezer_state);
	freezer_itself <= '1' when freezer_access_type="01" else '0';
	freezer_memory <= freezer_access_type(1);

	-------------------------------------------------------------------------
	-- The devices

	memac_take <= place.memac and memac_check;

	RAM_REQUEST <= start_request and place.ram and not(memac_take);
	ROM_REQUEST <= start_request and place.rom;
	SDRAM_REQUEST <= start_request and ((place.sdram and not(memac_take)) or (place.freezer and freezer_memory));
	memac_request <= start_request and memac_take;
	freezer_request <= start_request and place.freezer and freezer_itself;
	POKEY_REQUEST <= start_request and place.pokey;

	RAM_ADDR <= memory_address(ram_address_width-1 downto 0);
	ROM_ADDR <= memory_address(21 downto 0);

	process(memory_address,place,freezer_access_type,sdram_cart_address,sdram_freezer_ram_address,sdram_freezer_rom_address)
	begin
		SDRAM_ADDR <= memory_address;
		if (place.freezer='1') then
			SDRAM_ADDR <= sdram_freezer_ram_address;
			if (freezer_access_type(0)='1') then
				SDRAM_ADDR <= sdram_freezer_rom_address;
			end if;
		elsif (place.cart='1') then
			SDRAM_ADDR <= sdram_cart_address;
		end if;
	end process;

	GTIA_WR_ENABLE <= place.gtia and write_enable_next;
	ANTIC_WR_ENABLE <= place.antic and write_enable_next;
	PIA_WR_ENABLE <= place.pia and write_enable_next;
	PIA_RD_ENABLE <= place.pia and active; -- it has registers that a read clears
	VBXE_WRITE_ENABLE <= place.vbxe and write_enable_next;
	VBXE_SOFT_RESET <= place.gtia and write_enable_next and addr_next(7) when system=0 else '0';
	RAM_WR_ENABLE <= write_enable_next;
	ROM_WR_ENABLE <= place.rom and write_enable_next;
	SDRAM_WRITE_EN <= write_enable_next;
	SDRAM_READ_EN <= not(write_enable_next);

	POKEY_ADDR <= "100000"&addr_next(1 downto 0) when place.covox='1' else addr_next(7 downto 0);
	POKEY_WRITE_N <= not(write_enable_next);

	WIDTH_8BIT_ACCESS <= width_next(0);
	WIDTH_16BIT_ACCESS <= width_next(1);
	WIDTH_32BIT_ACCESS <= width_next(2);
	WRITE_DATA <= write_data_next;

	memac_address <= addr_next;
	memac_write_enable <= write_enable_next;
	memac_data_write <= write_data_next(7 downto 0);

	-- An access ends with the memory it started with, and the 6502's last one before a pause (CPU_FETCH) is still VBXE's
	process(vbxe_hide_reg, idle_next, HALT, VBXE_SWITCH, CPU_FETCH)
	begin
		vbxe_hide_next <= vbxe_hide_reg;
		if (idle_next='1') then
			vbxe_hide_next <= HALT and VBXE_SWITCH and (vbxe_hide_reg or not(CPU_FETCH));
		end if;
	end process;
	VBXE_HIDE <= vbxe_hide_reg;

	-- Addresses in SDRAM, apart from RAM banks and the OS and BASIC (see address_decoder_pkg)
gen_normal_memory : if low_memory=0 generate
	-- 000000-40FFFF RAM: base 64K, then banks. Those below internal_ram are not used
	-- 410000-47FFFF free for the firmware
	-- 480000-49FFFF freezer RAM
	-- 4A0000-4AFFFF freezer ROM
	-- 500000-6FFFFF cartridges
	-- 700000-707FFF BASIC and OS
	-- 780000-78FFFF sample RAM
	sdram_freezer_ram_address <= "100100"&freezer_access_address;
	sdram_freezer_rom_address <= "1001010"&freezer_access_address(15 downto 0);
	sdram_cart_address <= "1"&emu_cart_address(20)&not(emu_cart_address(20))&emu_cart_address(19 downto 0);
end generate;

gen_low_memory1 : if low_memory=1 generate
	-- 020000-03FFFF freezer RAM
	-- 040000-067FFF cartridges
	-- 068000-06FFFF BASIC and OS
	-- 070000-07FFFF freezer ROM
	sdram_freezer_ram_address <= "000001"&freezer_access_address;
	sdram_freezer_rom_address <= "0000111"&freezer_access_address(15 downto 0);
	sdram_cart_address <= "00001"&emu_cart_address(17 downto 0);
end generate;

gen_low_memory2 : if low_memory=2 generate
	-- 020000-037FFF cartridges
	-- 038000-03FFFF BASIC and OS
	sdram_freezer_ram_address <= (others=>'0'); -- no room for a freezer
	sdram_freezer_rom_address <= (others=>'0');
	sdram_cart_address <= "000001"&emu_cart_address(16 downto 0);
end generate;

	-------------------------------------------------------------------------
	-- What: the data

	data_select : entity work.memory_data_select
	port map (PLACE=>place, MEMAC_TAKE=>memac_take, PBI_TAKE=>pbi_cycle, FREEZER_MEMORY=>freezer_memory,
		FREEZER_ITSELF=>freezer_itself, LAST_BUS=>last_bus_reg,
		GTIA_DATA=>GTIA_DATA, CACHE_GTIA_DATA=>CACHE_GTIA_DATA, POKEY_DATA=>POKEY_DATA, CACHE_POKEY_DATA=>CACHE_POKEY_DATA,
		ANTIC_DATA=>ANTIC_DATA, CACHE_ANTIC_DATA=>CACHE_ANTIC_DATA, VBXE_DATA=>VBXE_DATA, CACHE_VBXE_DATA=>CACHE_VBXE_DATA,
		PIA_DATA=>PIA_DATA, CART_CONTROL_DATA=>cart_control_data, ROM_DATA=>ROM_DATA, RAM_DATA=>RAM_DATA, SDRAM_DATA=>SDRAM_DATA,
		MEMAC_DATA=>memac_data_read, PBI_DATA=>PBI_DATA, FREEZER_DATA=>freezer_dout,
		ROM_COMPLETE=>ROM_REQUEST_COMPLETE, RAM_COMPLETE=>RAM_REQUEST_COMPLETE, SDRAM_COMPLETE=>SDRAM_REQUEST_COMPLETE,
		POKEY_COMPLETE=>POKEY_REQUEST_COMPLETE, MEMAC_COMPLETE=>memac_request_complete, PBI_COMPLETE=>PBI_REQUEST_COMPLETE,
		FREEZER_COMPLETE=>freezer_request_complete,
		DATA=>memory_data_int, COMPLETE=>request_complete);
	MEMORY_DATA <= memory_data_int;

	-- Where there is no device the bus keeps its last data
	process(last_bus_reg,atari_clk_enable,write_data_next,memory_data_int,write_enable_next)
	begin
		last_bus_next <= last_bus_reg;
		if (atari_clk_enable='1') then
			last_bus_next <= memory_data_int(7 downto 0);
			if (write_enable_next='1') then
				last_bus_next <= write_data_next(7 downto 0);
			end if;
		end if;
	end process;
END vhdl;

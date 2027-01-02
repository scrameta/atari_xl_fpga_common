---------------------------------------------------------------------------
-- (c) 2013 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------

LIBRARY ieee;
USE ieee.std_logic_1164.all; 
use IEEE.STD_LOGIC_MISC.all;
use ieee.numeric_std.all;
use work.firmware_address_pkg.all;

LIBRARY work;

-- There is a higher level that just wires up internal ROM/RAM/joysticks to demonstrate how to use this
-- Also see board specific top levels
ENTITY atari800core IS 
	GENERIC
	(
		cycle_length : integer := 16; -- or 32...
		video_bits : integer := 8;
		palette : integer :=0; -- 0:gtia colour on VIDEO_B, 1:on. Not used with enable_vbxe=1
		enable_vbxe : integer := 0; -- 1:VBXE by Wojciech Mostowski, needs the files in a8core/vbxe and 512KB of fast RAM. VIDEO_R/G/B are then always RGB
		vbxe_split_memory : integer := 0; -- 1:VBXE's memory may be slow at times, as with vbxe_sdram. Uses the signals below vbxe_vram_* too
		vbxe_palette_path : string := "a8core/vbxe/"; -- where Quartus finds pal_r.mif, pal_g.mif and pal_b.mif
		low_memory : integer := 0; -- 0:8MB memory map, 1:1MB memory map
		stereo : integer := 1;
		sid : integer := 0; -- 0(none),1(two: 6581 or 8580. 6 block RAMs, for cycle_length 32)
		sid_mono : integer := 0; -- 1:with sid, just the first one, on both sides
		covox : integer := 1;
		-- the rest of PokeyMAX, see rtl/pokeymax
		quad : integer := 0; -- 1:four pokeys
		psg : integer := 0; -- 1:two
		sample : integer := 0; -- 1:sample engine and covox, with its RAM in SDRAM. With low_memory it needs sample_ram_port
		copper : integer := 0; -- 1:copper, needs sample
		sample_ram_fast_bits : integer := 0; -- the first 2**n bytes of the sample RAM are in block RAM instead: faster for the copper
		sample_ram_port : integer := 0; -- 0:the sample RAM is in the core's SDRAM, 1:it is on the ports SAMPLE_RAM_*
		firmware_sdram_port : integer := 0; -- 0:the firmware shares the core's SDRAM, 1:its SDRAM is on the ports FIRMWARE_SDRAM_*
		sio_fifo : integer := 0;
		amy : integer := 0; -- 1:amy, needs cycle_length 32
		audio_routing : integer := 0; -- 1:mix_sel and recording to sample RAM
		pokeymax_board : string(1 to 6) := "ATARI "; -- the board, after the version in what pokeycfg shows. See pokeymax_atari
		pokeymax_settings_store : integer := 0; -- 1:pokeycfg can store the settings, see pokeymax_settings_store
		save_logic : integer := 0; -- 1:small register files in MLABs and a table in one more block RAM, for a nearly full Cyclone V
		internal_ram : integer := 0; 
		ram_address_width : integer := 19; -- of RAM_ADDR: 19=512K, up to 21=2MB. internal_ram says how much of it holds RAM banks
		gtia_prior_early : integer := 1; -- timing of mid line writes to PRIOR, see gtia
		gtia_prior_hold : integer := 0;
		freezer_debug : integer := 0; --trigger nmi + freezer on addr/data match
		enable_cpu_cache : integer := 0; -- 1: 6502 cache with 2KB bank table so PORTB switches need no clear
		cpu_cache_size_bits : integer := 12; -- 12:4KB (5 BRAMs), 13:8KB
		registered_decoder : integer := 0; -- 1: registers in the Atari decoder path (4 clocks for SRAM, ~9 LUT levels)
		enable_65816 : integer := 0; -- 1: include cycle-exact W65C816S (rtl/cpu_65816) behind RAPIDUS_SWITCH
		enable_65816_cache : integer := 0 -- 1: include rtl/cpu_cache + CPU816_SDRAM_* port for 15MB fast RAM (needs enable_65816=1)
	);
	PORT
	(
		CLK :  IN  STD_LOGIC; -- cycle_length*1.79MHz
		RESET_N : IN STD_LOGIC;
		POWER_RESET : IN STD_LOGIC := '0';

		-- VIDEO OUT - PAL/NTSC, original Atari timings approx (may be higher res)
		VIDEO_VS :  OUT  STD_LOGIC;
		VIDEO_HS :  OUT  STD_LOGIC;
		VIDEO_CS :  OUT  STD_LOGIC;
		VIDEO_B :  OUT  STD_LOGIC_VECTOR(video_bits-1 DOWNTO 0);
		VIDEO_G :  OUT  STD_LOGIC_VECTOR(video_bits-1 DOWNTO 0);
		VIDEO_R :  OUT  STD_LOGIC_VECTOR(video_bits-1 DOWNTO 0);
		GTIA_COLOUR : OUT STD_LOGIC_VECTOR(7 downto 0);
		VIDEO_BLANK : out std_logic;
		VIDEO_BURST : out std_logic;
		VIDEO_START_OF_FIELD : out std_logic;
		VIDEO_ODD_LINE : out std_logic;

		-- AUDIO OUT - PokeyMAX's mix of everything, signed
		AUDIO_L : OUT std_logic_vector(15 downto 0);
		AUDIO_R : OUT std_logic_vector(15 downto 0);
		SIO_AUDIO : IN std_logic_vector(7 downto 0);

		-- PokeyMAX's settings: words 1 and 0 of config_regs, loaded at each reset. PAL replaces bit 5.
		-- 0 is the defaults.
		-- These are PokeyMAX's own defaults, but outputs 3 and 4 (used here) at 1/2 instead of 1/4.
		POKEYMAX_SETTINGS : IN std_logic_vector(63 downto 0) := x"1F003F2204BC5031";
		POKEYMAX_SETTINGS_WRITE : OUT std_logic_vector(1 downto 0); -- with pokeymax_settings_store, one clock: the word to change
		POKEYMAX_SETTINGS_WRITE_DATA : OUT std_logic_vector(31 downto 0);

		-- What the user wants of it. After a change of the mode the core needs a reset
		POKEYMAX_MODE : IN std_logic_vector(1 downto 0) := "00"; -- 0:PokeyMAX, 1:just two POKEYs, 2:just one
		SIO_FIFO_SWITCH : IN std_logic := '1'; -- 0:as without sio_fifo

		-- PIA
		CA1_IN : IN STD_LOGIC; -- SIO Proceed
		CB1_IN : IN STD_LOGIC; -- SIO IRQ
		CA2_IN : IN STD_LOGIC; -- SIO Motor control
		CA2_OUT : OUT STD_LOGIC; 
		CA2_DIR_OUT: OUT STD_LOGIC; -- 1=output mode
		CB2_IN: IN STD_LOGIC;
		CB2_OUT : OUT STD_LOGIC; -- SIO Command
		CB2_DIR_OUT: OUT STD_LOGIC; -- 1=output mode
		PORTA_IN : IN STD_LOGIC_VECTOR(7 DOWNTO 0); -- For joystick
		PORTA_OUT : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);
		PORTA_DIR_OUT : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);
		PORTB_IN : IN STD_LOGIC_VECTOR(7 DOWNTO 0); -- For bank switching on XL/XE, for joystick on 800
		PORTB_OUT : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);
		PORTB_DIR_OUT : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);

		-- Pokey keyboard matrix
		-- Standard component available to connect this to PS2
		KEYBOARD_RESPONSE : IN STD_LOGIC_VECTOR(1 DOWNTO 0);
		KEYBOARD_SCAN : OUT STD_LOGIC_VECTOR(5 DOWNTO 0);

		-- Pokey pots
		POT_IN : IN STD_LOGIC_VECTOR(7 DOWNTO 0);
		POT_RESET : OUT STD_LOGIC;
		
		-- PBI
		ENABLE_179_EARLY : out std_logic; -- used for phi2 generation - 1 cycle before orig cpu runs
		PBI_ADDR : out STD_LOGIC_VECTOR(15 DOWNTO 0);
		PBI_WRITE_ENABLE : out STD_LOGIC; -- currently only for CART config...
		PBI_SNOOP_DATA : out std_logic_vector(7 downto 0); -- snoop the bus (i.e. what gets feed to the CPU data in)
		PBI_SNOOP_READY : out std_logic;
		PBI_WRITE_DATA : out std_logic_vector(7 downto 0);

		-- TODO - review this mechanism
		-- Since this is intended for real carts, instead should use real timing, though perhaps that can be external...
		PBI_ROM_DO : in STD_LOGIC_VECTOR(7 DOWNTO 0);
		PBI_REQUEST : out STD_LOGIC;
		PBI_TAKEOVER : in STD_LOGIC;
		PBI_RELEASE : in STD_LOGIC := '0';
		-- 1: the PBI and cartridge only get accesses to their regions, so the rest runs at full speed, see pbi_area.
		-- Then PBI_TAKEOVER is not used, and the next 4 come from pbi6502
		PBI_REGIONS : in STD_LOGIC := '0';
		PBI_WINDOW : in STD_LOGIC := '0';
		PBI_BUS_8000 : in STD_LOGIC := '0';
		PBI_BUS_A000 : in STD_LOGIC := '0';
		PBI_BUS_D800 : in STD_LOGIC := '0';
		PBI_REQUEST_COMPLETE : in STD_LOGIC;
		PBI_DISABLE : in STD_LOGIC;
		-- TODO - also need to allow rest of PBI accesses, refresh handling etc. Can wait...
		-- TODO MPD, RDY, REFRESH, EXTSEL, RST

		CART_RD5 : in STD_LOGIC; -- just need it for trig3
		PBI_MPD_N : in STD_LOGIC; 

		PBI_IRQ_N : IN STD_LOGIC := '1';

		-- SIO
		SIO_RXD : in std_logic;
		SIO_TXD : out std_logic;
		SIO_CLOCKIN_IN : in std_logic :='1';
		SIO_CLOCKIN_OUT : out std_logic;
		SIO_CLOCKIN_OE : out std_logic;
		SIO_CLOCKOUT : out std_logic;
		-- SIO_COMMAND_TX - see PIA PB2

		-- GTIA consol
		CONSOL_OPTION : IN STD_LOGIC;
		CONSOL_SELECT : IN STD_LOGIC;
		CONSOL_START : IN STD_LOGIC;
		GTIA_TRIG : IN STD_LOGIC_VECTOR(3 downto 0);

		-- ANTIC lightpen
		ANTIC_LIGHTPEN : IN std_logic;
		ANTIC_REFRESH : out STD_LOGIC; -- 1 'original' cycle high when antic doing refresh cycle...
		ANTIC_TURBO : out STD_LOGIC; -- always 0: the high colour clock modes have gone, kept for the boards that connect it
		ANTIC_RNMI_N : IN std_logic := '1';

		-- EXTERNAL NMI
		EXT_NMI_N : IN std_logic := '1';
		
		-----------------------
		-- After here all FPGA implementation specific
		-- e.g. need to write up RAM/ROM
		-- we can dma from memory space
		-- etc.

		-- External RAM/ROM. For what is where in SDRAM see sdram_layout in address_decoder_pkg
		SDRAM_REQUEST : OUT std_logic;
		SDRAM_REQUEST_COMPLETE : IN std_logic;
		SDRAM_READ_ENABLE : out STD_LOGIC;
		SDRAM_WRITE_ENABLE : out std_logic;
		SDRAM_ADDR : out STD_LOGIC_VECTOR(22 DOWNTO 0);
		SDRAM_DO : in STD_LOGIC_VECTOR(31 DOWNTO 0);
		SDRAM_WRITE_DATA : out STD_LOGIC_VECTOR(31 DOWNTO 0);
		SDRAM_WIDTH : out STD_LOGIC_VECTOR(2 DOWNTO 0); -- 32,16,8 bits

		-- The firmware's SDRAM, with firmware_sdram_port=1. Request, address and data held until ready. Connect to sdram_firmware_port
		FIRMWARE_SDRAM_REQUEST : OUT STD_LOGIC;
		FIRMWARE_SDRAM_WRITE_ENABLE : OUT STD_LOGIC;
		FIRMWARE_SDRAM_ADDR : OUT STD_LOGIC_VECTOR(22 DOWNTO 0);
		FIRMWARE_SDRAM_WRITE_DATA : OUT STD_LOGIC_VECTOR(31 DOWNTO 0);
		FIRMWARE_SDRAM_WIDTH : OUT STD_LOGIC_VECTOR(2 DOWNTO 0); -- 32,16,8 bits
		FIRMWARE_SDRAM_READY : IN STD_LOGIC := '0'; -- one clock, with the read data
		FIRMWARE_SDRAM_READ_DATA : IN STD_LOGIC_VECTOR(31 DOWNTO 0) := (OTHERS=>'0');

		-- PokeyMAX's sample RAM, with sample_ram_port=1. Request, address and data held until ready.
		SAMPLE_RAM_REQUEST : OUT STD_LOGIC;
		SAMPLE_RAM_ADDR : OUT STD_LOGIC_VECTOR(15 DOWNTO 0);
		SAMPLE_RAM_WRITE_ENABLE : OUT STD_LOGIC;
		SAMPLE_RAM_WRITE_DATA : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);
		SAMPLE_RAM_READY : IN STD_LOGIC := '0'; -- one clock, with the read data
		SAMPLE_RAM_READ_DATA : IN STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS=>'0');

		-- 65816 fast RAM SDRAM port, with enable_65816=1 and enable_65816_cache=1. Connects to sdram_multiport.
		CPU816_SDRAM_VALID : OUT STD_LOGIC;
		CPU816_SDRAM_WRITE : OUT STD_LOGIC;
		CPU816_SDRAM_ADDR : OUT STD_LOGIC_VECTOR(24 DOWNTO 2);
		CPU816_SDRAM_LEN : OUT STD_LOGIC_VECTOR(2 DOWNTO 0);
		CPU816_SDRAM_DATA : OUT STD_LOGIC_VECTOR(31 DOWNTO 0);
		CPU816_SDRAM_BE : OUT STD_LOGIC_VECTOR(3 DOWNTO 0);
		CPU816_SDRAM_READY : IN STD_LOGIC := '0';
		CPU816_SDRAM_RVALID : IN STD_LOGIC := '0';
		CPU816_SDRAM_RDATA : IN STD_LOGIC_VECTOR(31 DOWNTO 0) := (OTHERS=>'0');

		RAM_ADDR : OUT STD_LOGIC_VECTOR(ram_address_width-1 DOWNTO 0);
		RAM_DO : IN STD_LOGIC_VECTOR(15 DOWNTO 0);
		RAM_REQUEST : OUT STD_LOGIC;
		RAM_REQUEST_COMPLETE : IN STD_LOGIC;
		RAM_WRITE_ENABLE : OUT STD_LOGIC;
		RAM_WRITE_DATA : OUT STD_LOGIC_VECTOR(15 DOWNTO 0);
		RAM_WIDTH_16BIT : OUT STD_LOGIC; -- only for the firmware. 0:just 7-0
		
		ROM_ADDR : OUT STD_LOGIC_VECTOR(21 DOWNTO 0);
		ROM_DO : IN STD_LOGIC_VECTOR(7 DOWNTO 0);
		ROM_REQUEST : OUT STD_LOGIC;
		ROM_REQUEST_COMPLETE : IN STD_LOGIC;
		ROM_WRITE_ENABLE : OUT STD_LOGIC;
		ROM_WRITE_DATA : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);

		-- The firmware: each memory and the Atari's 64K have a window, see firmware_address_pkg. All held until ready
		DMA_FETCH : in STD_LOGIC; -- we want to read/write
		DMA_READ_ENABLE : in std_logic;
		DMA_32BIT_WRITE_ENABLE : in std_logic;
		DMA_16BIT_WRITE_ENABLE : in std_logic;
		DMA_8BIT_WRITE_ENABLE : in std_logic;
		DMA_ADDR : in firmware_address_t; -- zpu_address(..) for the 24 bit one of the ZPU
		DMA_WRITE_DATA : in std_logic_vector(31 downto 0);
		MEMORY_READY_DMA : out std_logic; -- op complete
		DMA_MEMORY_DATA : out std_logic_vector(31 downto 0);

		-- VBXE

		VBXE_SWITCH : IN STD_LOGIC := '0';
		VBXE_REG_BASE : IN STD_LOGIC := '0';
		VBXE_VER_127 : IN STD_LOGIC := '0';
		VBXE_TURBO : IN STD_LOGIC := '0';
		-- Interface for uploading palettes
		VBXE_PALETTE_RGB : IN STD_LOGIC_VECTOR(2 downto 0) := "000";
		VBXE_PALETTE_INDEX : IN STD_LOGIC_VECTOR(7 downto 0) := (others => '0');
		VBXE_PALETTE_COLOR : IN STD_LOGIC_VECTOR(6 downto 0) := (others => '0');

		vbxe_vram_addr : out std_logic_vector(18 downto 0);
		vbxe_vram_data : out std_logic_vector(7 downto 0);
		vbxe_vram_data_in : in std_logic_vector(7 downto 0) := (others => '0');
		vbxe_vram_request : out std_logic;
		vbxe_vram_wr_en : out std_logic;
		vbxe_vram_request_complete : in std_logic := '0';
		-- Only with vbxe_split_memory=1. Connect these and vbxe_vram_* to vbxe_sdram
		vbxe_vram_stream : out std_logic_vector(1 downto 0);
		vbxe_overlay_next : out std_logic_vector(18 downto 0);
		vbxe_xdl_next : out std_logic_vector(18 downto 0);
		vbxe_map_next : out std_logic_vector(18 downto 0);
		vbxe_read_ahead : out std_logic_vector(2 downto 0);
		vbxe_drop : out std_logic_vector(2 downto 0);
		vbxe_memac_addr : out std_logic_vector(18 downto 0);
		vbxe_memac_data : out std_logic_vector(7 downto 0);
		vbxe_memac_data_in : in std_logic_vector(7 downto 0) := (others => '0');
		vbxe_memac_request : out std_logic;
		vbxe_memac_wr_en : out std_logic;
		vbxe_memac_request_complete : in std_logic := '0';
		vbxe_blitter_addr : out std_logic_vector(18 downto 0);
		vbxe_blitter_data : out std_logic_vector(7 downto 0);
		vbxe_blitter_data_in : in std_logic_vector(7 downto 0) := (others => '0');
		vbxe_blitter_request : out std_logic;
		vbxe_blitter_wr_en : out std_logic;
		vbxe_blitter_request_complete : in std_logic := '0';

		-- Special config params
   		RAM_SELECT : in std_logic_vector(2 downto 0); 
			-- XL/XE mode  : 64K,128K,320KB Compy, 320KB Rambo, 576K Compy, 576K Rambo, 1088K, Axlon 4MB
			-- 400/800 mode: 8K,16K,32K,48K,52K,Axlon 4MB
		CART_EMULATION_SELECT : in std_logic_vector(5 downto 0);
		PAL :  in STD_LOGIC;
		GTIA_CLIP_SIDES : IN STD_LOGIC := '0';
		GTIA_XCOLOR : IN STD_LOGIC := '0';
		ROM_IN_RAM : in std_logic;
		THROTTLE_COUNT_6502 : in STD_LOGIC_VECTOR(5 DOWNTO 0);
		HALT : in std_logic;
		TURBO_VBLANK_ONLY : in std_logic;
		freezer_enable: in std_logic;
		freezer_activate: in std_logic;
		ATARI800MODE : in std_logic;
		RAPIDUS_SWITCH : in std_logic := '0'; -- 1: enable 65816 / Rapidus when enable_65816=1

		-- freezer trigger
		-- if these match then we enter the freezer
		-- generic to enable them
		freezer_debug_addr : in std_logic_vector(15 downto 0) := (others=>'0');
		freezer_debug_data : in std_logic_vector(7 downto 0) := (others=>'0');
		freezer_debug_read : in std_logic := '0';
		freezer_debug_write : in std_logic := '0';
		freezer_debug_data_match : in std_logic := '0';

		-- for debugging
		freezer_state_out: out std_logic_vector(2 downto 0);
		state_reg_out :  OUT  STD_LOGIC_VECTOR(1 downto 0);
		memory_ready_antic_out :  OUT  STD_LOGIC;
		memory_ready_cpu_out :  OUT  STD_LOGIC;
		shared_enable_out :  OUT  STD_LOGIC;
		nmi_n_out :  OUT  STD_LOGIC;
		irq_n_out :  OUT  STD_LOGIC;
		rdy_out :  OUT  STD_LOGIC;
		AN_out : OUT STD_LOGIC_VECTOR(2 DOWNTO 0)
	);
END atari800core;

ARCHITECTURE bdf_type OF atari800core IS 

-- ANTIC
SIGNAL	ANTIC_ADDR :  STD_LOGIC_VECTOR(15 DOWNTO 0);
SIGNAL	ANTIC_AN :  STD_LOGIC_VECTOR(2 DOWNTO 0);
SIGNAL	ANTIC_COLOUR_CLOCK_OUT :  STD_LOGIC;
SIGNAL	ANTIC_DO :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	CACHE_ANTIC_DO :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	ANTIC_FETCH :  STD_LOGIC;
SIGNAL	ANTIC_HIGHRES_COLOUR_CLOCK_OUT :  STD_LOGIC;
SIGNAL	ANTIC_RDY :  STD_LOGIC;
SIGNAL	ANTIC_WRITE_ENABLE :  STD_LOGIC;
SIGNAL	BREAK_PRESSED :  STD_LOGIC;
signal hcount_temp : std_logic_vector(7 downto 0);
signal vcount_temp : std_logic_vector(8 downto 0);
signal ANTIC_REFRESH_CYCLE : STD_LOGIC;
signal ANTIC_VBLANK : std_logic;
SIGNAL	ANTIC_VBXE_COLOUR_CLOCK_OUT :  STD_LOGIC;

-- GTIA
SIGNAL	GTIA_SOUND :  STD_LOGIC;
SIGNAL	CONSOL_OUT :  STD_LOGIC_VECTOR(3 downto 0);
SIGNAL	CONSOL_IN :  STD_LOGIC_VECTOR(3 downto 0);
SIGNAL  GTIA_TRIG_MERGED : STD_LOGIC_VECTOR(3 downto 0);

SIGNAL	GTIA_DO :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	CACHE_GTIA_DO :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	GTIA_WRITE_ENABLE :  STD_LOGIC;

signal VBXE_COLOUR : std_logic_vector(7 downto 0);

-- GTIA PALETTE
signal VIDEO_R_WIDE : std_logic_vector(7 downto 0);
signal VIDEO_G_WIDE : std_logic_vector(7 downto 0);
signal VIDEO_B_WIDE : std_logic_vector(7 downto 0);

-- VBXE basic interface
SIGNAL VBXE_ON : STD_LOGIC; -- built in and switched on
SIGNAL VBXE_HIDE : STD_LOGIC; -- the firmware's menu is shown: GTIA's picture and the Atari's memory, as without VBXE. It keeps its state
SIGNAL VBXE_VISIBLE : STD_LOGIC; -- on and not hidden
SIGNAL VBXE_XCOLOR_GTIA : STD_LOGIC;
SIGNAL PAUSE_6502 : STD_LOGIC;
SIGNAL GTIA_VBXE_COLOUR_CLOCK : STD_LOGIC;
SIGNAL VBXE_SOFT_RESET : STD_LOGIC;
SIGNAL VBXE_DO : STD_LOGIC_VECTOR(7 downto 0);
SIGNAL CACHE_VBXE_DO : STD_LOGIC_VECTOR(7 downto 0);
SIGNAL VBXE_WRITE_ENABLE : STD_LOGIC;
SIGNAL VBXE_IRQ_N : STD_LOGIC;

-- VBXE memac
signal memac_address : std_logic_vector(15 downto 0);
signal memac_write_enable : std_logic;
signal memac_cpu_access : std_logic;
signal memac_antic_access : std_logic;
signal memac_check : std_logic;
signal memac_cpu_window : std_logic_vector(15 downto 0);
signal memac_data_write : std_logic_vector(7 downto 0);
signal memac_data_read : std_logic_vector(7 downto 0);
signal memac_request : std_logic;
signal memac_request_complete : std_logic;

-- VBXE GTIA glue
signal GTIA_VSYNC : std_logic;
signal GTIA_HIGHRES_OUT : std_logic;
signal GTIA_HIGHRES_IN : std_logic;
signal GTIA_ACTIVE_HR_OUT : std_logic_vector(1 downto 0);
signal GTIA_ACTIVE_HR_IN : std_logic_vector(1 downto 0);
signal GTIA_PRIOR : std_logic_vector(7 downto 0);
signal GTIA_PRIOR_IN : std_logic_vector(9 downto 0);
signal GTIA_PRIOR_RAW : std_logic_vector(9 downto 0);
signal GTIA_HPOS : std_logic_vector(7 downto 0);
signal GTIA_PF0_IN : std_logic_vector(7 downto 0);
signal GTIA_PF1_IN : std_logic_vector(7 downto 0);
signal GTIA_PF2_IN : std_logic_vector(7 downto 0);
signal GTIA_PF0_OUT : std_logic_vector(7 downto 0);
signal GTIA_PF1_OUT : std_logic_vector(7 downto 0);
signal GTIA_PF2_OUT : std_logic_vector(7 downto 0);
signal GTIA_PF3_OUT : std_logic_vector(7 downto 0);
signal VBXE_XCOLOR : std_logic;
signal CLIP_SIDES_GTIA : std_logic;
signal XCOLOR_GTIA : std_logic;
signal CLIP_SIDES_MERGED : std_logic; -- VBXE's, or the user's while it is hidden
signal XCOLOR_MERGED : std_logic;
 
-- VBXE palette
signal VBXE_PF_PALETTE : std_logic_vector(1 downto 0);
signal VBXE_OV_PALETTE : std_logic_vector(1 downto 0);
signal VBXE_OV_PIXEL : std_logic_vector(7 downto 0);
signal VBXE_OV_PIXEL_ACTIVE : std_logic;
signal VBXE_PALETTE : std_logic_vector(1 downto 0);

-- CPU
SIGNAL	RAPIDUS_ON :  STD_LOGIC; -- built in (enable_65816=1) and switched on
SIGNAL	CPU_6502_RESET :  STD_LOGIC;
SIGNAL	CPU_6502_ENABLE :  STD_LOGIC;
SIGNAL	CPU_ADDR :  STD_LOGIC_VECTOR(15 DOWNTO 0);
SIGNAL	CPU_ADDR_NEXT :  STD_LOGIC_VECTOR(15 DOWNTO 0);
SIGNAL	CPU_DO :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	CPU_DI :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	CPU_FETCH :  STD_LOGIC;
SIGNAL	CPU_READY :  STD_LOGIC;
SIGNAL	ACTIVE_CPU_READY :  STD_LOGIC;
SIGNAL	CPU0_DEC_FETCH :  STD_LOGIC;
SIGNAL	CPU0_DEC_ADDR :  STD_LOGIC_VECTOR(15 DOWNTO 0);
SIGNAL	CPU0_DEC_WRITE_N :  STD_LOGIC;
SIGNAL	CPU0_DEC_WRITE_DATA :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	CPU0_DEC_READY :  STD_LOGIC;
SIGNAL	CPU0_DEC_DATA :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	CPU_SNOOP_WRITE :  STD_LOGIC;
SIGNAL	CPU_SNOOP_ADDR :  STD_LOGIC_VECTOR(15 DOWNTO 0);
SIGNAL	DECODER_CPU_FETCH :  STD_LOGIC;
SIGNAL	DECODER_CPU_ADDR :  STD_LOGIC_VECTOR(15 DOWNTO 0);
SIGNAL	DECODER_CPU_WRITE_N :  STD_LOGIC;
SIGNAL	DECODER_CPU_WRITE_DATA :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	CPU_BANK_OUT :  STD_LOGIC_VECTOR(8 DOWNTO 0);
SIGNAL	CPU_BANK_ENABLE_OUT :  STD_LOGIC;
SIGNAL	CPU_SELF_TEST_IN_BANK_OUT :  STD_LOGIC;
SIGNAL	CPU_BASIC_OUT :  STD_LOGIC;
SIGNAL	CPU_CART_ENABLE_OUT :  STD_LOGIC;
SIGNAL	CPU_CART_RD4_OUT :  STD_LOGIC;
SIGNAL	CPU_CART_RD5_OUT :  STD_LOGIC;
SIGNAL	IRQ_n :  STD_LOGIC;
SIGNAL	ANTIC_NMI_n :  STD_LOGIC;
SIGNAL	NMI_n :  STD_LOGIC;
SIGNAL	R_W_N :  STD_LOGIC;

-- A component, so that rtl/cpu_65816 is only needed with enable_65816=1
component cpu65816_bridge is
port (
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;
	ENABLE_CPU : IN STD_LOGIC;
	THROTTLE : IN STD_LOGIC;
	RDY : IN STD_LOGIC;
	ANTIC_FETCH : IN STD_LOGIC;
	ANTIC_READY : IN STD_LOGIC;
	IRQ_N : IN STD_LOGIC;
	NMI_N : IN STD_LOGIC;
	CPU_READY_OUT : OUT STD_LOGIC;
	MEM_FETCH : OUT STD_LOGIC;
	MEM_ADDR : OUT STD_LOGIC_VECTOR(15 downto 0);
	MEM_WRITE_N : OUT STD_LOGIC;
	MEM_WRITE_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	MEM_READY : IN STD_LOGIC;
	MEM_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	ADDR_FULL : OUT STD_LOGIC_VECTOR(23 downto 0);
	ADDR_NEXT_FULL : OUT STD_LOGIC_VECTOR(23 downto 0);
	VDA_OUT : OUT STD_LOGIC;
	VPA_OUT : OUT STD_LOGIC;
	VPB_N_OUT : OUT STD_LOGIC;
	E_OUT : OUT STD_LOGIC
);
end component;

-- A component, so that rtl/cpu_cache and sdram_pkg are only needed with enable_65816_cache=1
component cpu65816_cache_bridge is
port (
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;
	ENABLE_CPU : IN STD_LOGIC;
	THROTTLE : IN STD_LOGIC;
	BYPASS_BANK0 : IN STD_LOGIC;
	CLEAR_CACHE : IN STD_LOGIC;
	RDY : IN STD_LOGIC;
	ANTIC_FETCH : IN STD_LOGIC;
	ANTIC_READY : IN STD_LOGIC;
	IRQ_N : IN STD_LOGIC;
	NMI_N : IN STD_LOGIC;
	CPU_READY_OUT : OUT STD_LOGIC;
	MAP_CACHED : IN STD_LOGIC;
	MAP_WRITABLE : IN STD_LOGIC;
	MAP_BANK_RAM : IN STD_LOGIC;
	MAP_PHYS_PAGE : IN STD_LOGIC_VECTOR(11 downto 0);
	ATARI800MODE : IN STD_LOGIC;
	RAM_SELECT : IN STD_LOGIC_VECTOR(2 downto 0);
	MEM_FETCH : OUT STD_LOGIC;
	MEM_ADDR : OUT STD_LOGIC_VECTOR(15 downto 0);
	MEM_WRITE_N : OUT STD_LOGIC;
	MEM_WRITE_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	MEM_READY : IN STD_LOGIC;
	MEM_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	SDRAM_VALID : OUT STD_LOGIC;
	SDRAM_WRITE : OUT STD_LOGIC;
	SDRAM_ADDR : OUT STD_LOGIC_VECTOR(24 downto 2);
	SDRAM_LEN : OUT STD_LOGIC_VECTOR(2 downto 0);
	SDRAM_DATA : OUT STD_LOGIC_VECTOR(31 downto 0);
	SDRAM_BE : OUT STD_LOGIC_VECTOR(3 downto 0);
	SDRAM_READY : IN STD_LOGIC;
	SDRAM_RVALID : IN STD_LOGIC;
	SDRAM_RDATA : IN STD_LOGIC_VECTOR(31 downto 0);
	ADDR_FULL : OUT STD_LOGIC_VECTOR(23 downto 0)
);
end component;

-- CLOCKING STUFF
-- TODO - review/explain what all these are for
SIGNAL	CPU_SHARED_ENABLE :  STD_LOGIC;
SIGNAL	ENABLE_179_MEMWAIT :  STD_LOGIC;
SIGNAL	ANTIC_ENABLE_179 :  STD_LOGIC;
SIGNAL	THROTTLE_COUNT_6502_ADJ :  STD_LOGIC_VECTOR(5 downto 0);

-- POKEY
SIGNAL	POKEY_IRQ :  STD_LOGIC;

SIGNAL	POKEY_DO :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	CACHE_POKEY_DO :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	POKEY_REQUEST :  STD_LOGIC;
SIGNAL	POKEY_REQUEST_COMPLETE :  STD_LOGIC;
SIGNAL	POKEY_ADDR :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	POKEY_WRITE_N :  STD_LOGIC;
SIGNAL	COVOX_ON :  STD_LOGIC; -- at $D6xx

-- PokeyMAX's sample RAM
SIGNAL	SAMPLE_REQUEST :  STD_LOGIC;
SIGNAL	SAMPLE_URGENT :  STD_LOGIC;
SIGNAL	SAMPLE_READY :  STD_LOGIC;
SIGNAL	SAMPLE_ADDR :  STD_LOGIC_VECTOR(15 DOWNTO 0);
SIGNAL	SAMPLE_WRITE_ENABLE :  STD_LOGIC;
SIGNAL	SAMPLE_WRITE_DATA :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	SAMPLE_READ_DATA :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	SAMPLE_MMU_REQUEST :  STD_LOGIC;
SIGNAL	SAMPLE_MMU_READY :  STD_LOGIC;

-- MEMORY IS READY - input to all devices
SIGNAL	MEMORY_DATA :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	MEMORY_READY_ANTIC :  STD_LOGIC;
SIGNAL	MEMORY_READY_CPU :  STD_LOGIC;

SIGNAL	WRITE_DATA :  STD_LOGIC_VECTOR(7 DOWNTO 0);
-- between address_decoder and memory_masters
SIGNAL	ATARI_SDRAM_REQUEST :  STD_LOGIC;
SIGNAL	ATARI_SDRAM_WRITE_ENABLE :  STD_LOGIC;
SIGNAL	ATARI_SDRAM_ADDR :  STD_LOGIC_VECTOR(22 DOWNTO 0);
SIGNAL	ATARI_SDRAM_COMPLETE :  STD_LOGIC;
SIGNAL	ATARI_RAM_REQUEST :  STD_LOGIC;
SIGNAL	ATARI_RAM_WRITE_ENABLE :  STD_LOGIC;
SIGNAL	ATARI_RAM_ADDR :  STD_LOGIC_VECTOR(ram_address_width-1 DOWNTO 0);
SIGNAL	ATARI_RAM_COMPLETE :  STD_LOGIC;
SIGNAL	ATARI_ROM_REQUEST :  STD_LOGIC;
SIGNAL	ATARI_ROM_WRITE_ENABLE :  STD_LOGIC;
SIGNAL	ATARI_ROM_ADDR :  STD_LOGIC_VECTOR(21 DOWNTO 0);
SIGNAL	ATARI_ROM_COMPLETE :  STD_LOGIC;
SIGNAL	ATARI_DMA_FETCH :  STD_LOGIC;
SIGNAL	ATARI_DMA_ADDR :  STD_LOGIC_VECTOR(15 DOWNTO 0);
SIGNAL	ATARI_DMA_WRITE_ENABLE :  STD_LOGIC;
SIGNAL	ATARI_DMA_WRITE_DATA :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	ATARI_DMA_READY :  STD_LOGIC;
SIGNAL	MEMORY_CACHE_DATA :  STD_LOGIC_VECTOR(7 DOWNTO 0);


-- PIA
SIGNAL	PIA_DO :  STD_LOGIC_VECTOR(7 DOWNTO 0);
SIGNAL	PIA_IRQA :  STD_LOGIC;
SIGNAL	PIA_IRQB :  STD_LOGIC;
SIGNAL	PIA_READ_ENABLE :  STD_LOGIC;
SIGNAL	PIA_WRITE_ENABLE :  STD_LOGIC;
SIGNAL PORTB_OUT_INT : STD_LOGIC_VECTOR(7 downto 0);
SIGNAL PORTB_OPTIONS : STD_LOGIC_VECTOR(7 downto 0);

-- PBI
SIGNAL PBI_ADDR_INT : std_logic_vector(15 downto 0);
SIGNAL PBI_CPU_WAIT : std_logic;

-- cart
signal cart_trig3_out: std_logic;

-- freezer trigger
signal freezer_trigger_activate : std_logic;
signal freezer_activate_combined : std_logic;
signal freezer_state : std_logic_vector(2 downto 0);
signal freezer_trigger_nmi_n : std_logic;

-- A component, so that the files in a8core/vbxe are only needed with enable_vbxe=1
component VBXE is
generic ( 
	cycle_length : integer := 16; -- Currently unused, but leave just in case
	atmap_bram : boolean := true;
	palette_path : string := "rtl/vbxe/";
	split_memory : integer := 0
);
port (
	clk : in std_logic;
	enable : in std_logic;
	hide : in std_logic := '0';
	ver_127 : in std_logic := '0';
	turbo : in std_logic := '0';
	gtia_clip_in : in std_logic := '0';
	gtia_clip_out : out std_logic;
	gtia_xcolor_in : in std_logic := '0';
	gtia_xcolor_out : out std_logic;
	soft_reset : in std_logic;
	enable_179 : in std_logic; -- Original Atari speed (based on Antic enable, always active)
	reset_n : in std_logic;
	power_reset : in std_logic := '0';
	pal : in std_logic := '1';
	interlace_field_on : in std_logic := '0';
	addr : in std_logic_vector(4 downto 0); -- 32 registers based at $D640/$D740
	data_in: in std_logic_vector(7 downto 0); -- for register write
	wr_en : in std_logic; -- reading or writing registers?
	data_out: out std_logic_vector(7 downto 0); -- for register read

	-- Palette look up interface
	palette_get_color : in std_logic_vector(7 downto 0);
	palette_get_index : in std_logic_vector(1 downto 0);
	r_out : out std_logic_vector(7 downto 0);
	g_out : out std_logic_vector(7 downto 0);
	b_out : out std_logic_vector(7 downto 0);

	-- Palette upload
	VBXE_UPLOAD_PALETTE_RGB : IN STD_LOGIC_VECTOR(2 downto 0);
	VBXE_UPLOAD_PALETTE_INDEX : IN STD_LOGIC_VECTOR(7 downto 0);
	VBXE_UPLOAD_PALETTE_COLOR : IN STD_LOGIC_VECTOR(6 downto 0);

	-- MEMAC
	memac_address : in std_logic_vector(15 downto 0);
	memac_write_enable : in std_logic;
	memac_cpu_access : in std_logic;
	memac_antic_access : in std_logic;
	memac_check : out std_logic;
	memac_cpu_window : out std_logic_vector(15 downto 0);
	memac_data_in : in std_logic_vector(7 downto 0);
	memac_data_out : out std_logic_vector(7 downto 0);
	memac_request : in std_logic;
	memac_request_complete : out std_logic;
	-- Blitter irq
	irq_n : out std_logic;
	
	gtia_highres : in std_logic;
	gtia_highres_mod : out std_logic;
	gtia_active_hr : in std_logic_vector(1 downto 0);
	gtia_active_hr_mod : out std_logic_vector(1 downto 0);
	gtia_prior : in std_logic_vector(7 downto 0);
	gtia_prior_mod : out std_logic_vector(9 downto 0);
	gtia_prior_raw : in std_logic_vector(9 downto 0);
	gtia_pf0 : in std_logic_vector(7 downto 0);
	gtia_pf1 : in std_logic_vector(7 downto 0);
	gtia_pf2 : in std_logic_vector(7 downto 0);
	gtia_pf3 : in std_logic_vector(7 downto 0);
	map_pf0 : out std_logic_vector(7 downto 0);
	map_pf1 : out std_logic_vector(7 downto 0);
	map_pf2 : out std_logic_vector(7 downto 0);
	pf_palette : out std_logic_vector(1 downto 0);
	ov_palette : out std_logic_vector(1 downto 0);
	ov_pixel : out std_logic_vector(7 downto 0);
	ov_pixel_active : out std_logic;
	xcolor : out std_logic;

	video_clock_antic_highres : in std_logic;
	video_clock_antic_lowres : in std_logic;
	video_clock_vbxe : in std_logic;
	gtia_hpos : in std_logic_vector(7 downto 0);	
	vsync : in std_logic;

	vram_addr : out std_logic_vector(18 downto 0);
	vram_data : out std_logic_vector(7 downto 0);
	vram_data_in : in std_logic_vector(7 downto 0);
	vram_request : out std_logic;
	vram_wr_en : out std_logic;
	vram_request_complete : in std_logic;

	vram_stream : out std_logic_vector(1 downto 0);
	overlay_next : out std_logic_vector(18 downto 0);
	xdl_next : out std_logic_vector(18 downto 0);
	map_next : out std_logic_vector(18 downto 0);
	read_ahead : out std_logic_vector(2 downto 0);
	drop : out std_logic_vector(2 downto 0);

	memac_vram_addr : out std_logic_vector(18 downto 0);
	memac_vram_data : out std_logic_vector(7 downto 0);
	memac_vram_data_in : in std_logic_vector(7 downto 0) := (others => '0');
	memac_vram_request : out std_logic;
	memac_vram_wr_en : out std_logic;
	memac_vram_request_complete : in std_logic := '0';

	blitter_vram_addr : out std_logic_vector(18 downto 0);
	blitter_vram_data_out : out std_logic_vector(7 downto 0);
	blitter_vram_data_in : in std_logic_vector(7 downto 0) := (others => '0');
	blitter_vram_request : out std_logic;
	blitter_vram_wr_en : out std_logic;
	blitter_vram_request_complete : in std_logic := '0'
);
end component;

function number_of_pokeys return integer is
begin
	if (quad=1) then
		return 4;
	elsif (stereo=1) then
		return 2;
	end if;
	return 1;
end function;
constant pokeys : integer := number_of_pokeys;

BEGIN 

VBXE_ON <= VBXE_SWITCH when enable_vbxe=1 else '0';
VBXE_VISIBLE <= VBXE_ON and not(VBXE_HIDE);
PAUSE_6502 <= HALT or VBXE_HIDE;
RAPIDUS_ON <= RAPIDUS_SWITCH when enable_65816=1 else '0';

COVOX_ON <= not(POKEYMAX_MODE(0) or POKEYMAX_MODE(1)) when covox=1 else '0';

ANTIC_TURBO <= '0';

PBI_WRITE_DATA <= WRITE_DATA;
PBI_SNOOP_DATA <= MEMORY_DATA;
PBI_SNOOP_READY <= MEMORY_READY_CPU or MEMORY_READY_ANTIC;

-- allow vbi only turbo
process(THROTTLE_COUNT_6502,ANTIC_VBLANK,TURBO_VBLANK_ONLY)
begin
	THROTTLE_COUNT_6502_ADJ <= THROTTLE_COUNT_6502;
	if (ANTIC_VBLANK = '0' and TURBO_VBLANK_ONLY = '1') then
		THROTTLE_COUNT_6502_ADJ <= "000001";
	end if;
end process;

enables : entity work.shared_enable
GENERIC MAP(cycle_length => cycle_length)
PORT MAP(CLK => CLK,
		 RESET_N => RESET_N,
		 MEMORY_READY_CPU => ACTIVE_CPU_READY,
		 MEMORY_READY_ANTIC => MEMORY_READY_ANTIC,
		 MEMORY_WAIT_CPU => PBI_CPU_WAIT,
		 ANTIC_REFRESH => ANTIC_REFRESH_CYCLE,
		 PAUSE_6502 => PAUSE_6502,
		 THROTTLE_COUNT_6502 => THROTTLE_COUNT_6502_ADJ,
		 ANTIC_ENABLE_179 => ANTIC_ENABLE_179,
		 oldcpu_enable => ENABLE_179_MEMWAIT,
		 CPU_ENABLE_OUT => CPU_SHARED_ENABLE);

CPU_6502_RESET <= NOT(RESET_N) or RAPIDUS_ON;
CPU_6502_ENABLE <= RESET_N and not(RAPIDUS_ON);
cpu6502 : entity work.cpu
PORT MAP(CLK => CLK,
		 RESET => CPU_6502_RESET,
		 ENABLE => CPU_6502_ENABLE,
		 IRQ_n => IRQ_n,
		 NMI_n => NMI_n,
		 MEMORY_READY => CPU_READY,
		 THROTTLE => CPU_SHARED_ENABLE,
		 RDY => ANTIC_RDY,
		 DI => CPU_DI,
		 R_W_n => R_W_N,
		 CPU_FETCH => CPU_FETCH,
		 A => CPU_ADDR,
		 A_NEXT => CPU_ADDR_NEXT,
		 DO => CPU_DO);

gen_cpu_cache_on : if enable_cpu_cache = 1 generate
	signal cpu_cache_cached : std_logic;
	signal cpu_cache_writable : std_logic;
	signal cpu_cache_phys_page : std_logic_vector(11 downto 0);
	signal cpu_cache_bypass : std_logic;
	signal cpu_cache_clear : std_logic;
begin
	-- Bypass at 1x for exact virtual-DMA/bus timing, with legacy PBI takeover, or while freezer watches the bus
	cpu_cache_bypass <= '1' when (THROTTLE_COUNT_6502_ADJ = "000001"
		or (PBI_REGIONS = '0' and PBI_TAKEOVER = '1')
		or freezer_enable = '1') else '0';

	-- Clear after any firmware write to RAM, ROM, SDRAM, or the Atari window, or while 65816 owns the bus
	cpu_cache_clear <= '1' when (RAPIDUS_ON = '1' or (DMA_FETCH = '1' and DMA_READ_ENABLE = '0'
		and (DMA_32BIT_WRITE_ENABLE = '1' or DMA_16BIT_WRITE_ENABLE = '1' or DMA_8BIT_WRITE_ENABLE = '1'))) else '0';

	cpu6502_map : entity work.cpu6502_map_table
	PORT MAP(
		CLK => CLK,
		RESET_N => RESET_N,
		ATARI800MODE => ATARI800MODE,
		RAM_SELECT => RAM_SELECT(2 downto 0),
		ROM_IN_RAM => ROM_IN_RAM,
		PORTB => PORTB_OPTIONS,
		BASIC => CPU_BASIC_OUT,
		BANK => CPU_BANK_OUT,
		BANK_CPU => CPU_BANK_ENABLE_OUT,
		SELF_TEST_IN_BANK => CPU_SELF_TEST_IN_BANK_OUT,
		PBI_MPD_N => PBI_MPD_N,
		PBI_REGIONS => PBI_REGIONS,
		PBI_BUS_8000 => PBI_BUS_8000,
		PBI_BUS_A000 => PBI_BUS_A000,
		PBI_BUS_D800 => PBI_BUS_D800,
		CART_ENABLE => CPU_CART_ENABLE_OUT,
		CART_RD4 => CPU_CART_RD4_OUT,
		CART_RD5 => CPU_CART_RD5_OUT,
		MEMAC_CPU_WINDOW => memac_cpu_window,
		FREEZER_ENABLE => freezer_enable,
		ADDR => CPU_ADDR(15 downto 11),
		CACHED => cpu_cache_cached,
		WRITABLE => cpu_cache_writable,
		BANK_RAM_OUT => open,
		PHYS_PAGE => cpu_cache_phys_page
	);

	cpu6502_cache1 : entity work.cpu6502_cache
	GENERIC MAP(size_bits => cpu_cache_size_bits)
	PORT MAP(
		CLK => CLK,
		RESET_N => RESET_N,
		CPU_FETCH => CPU_FETCH,
		CPU_ADDR => CPU_ADDR,
		CPU_ADDR_NEXT => CPU_ADDR_NEXT,
		CPU_WRITE_N => R_W_N,
		CPU_WRITE_DATA => CPU_DO,
		CPU_READY => CPU_READY,
		CPU_READ_DATA => CPU_DI,
		CACHED => cpu_cache_cached,
		WRITABLE => cpu_cache_writable,
		PHYS_PAGE => cpu_cache_phys_page,
		BYPASS => cpu_cache_bypass,
		CLEAR => cpu_cache_clear,
		SNOOP_WRITE => CPU_SNOOP_WRITE,
		SNOOP_ADDR => CPU_SNOOP_ADDR,
		DECODER_FETCH => CPU0_DEC_FETCH,
		DECODER_ADDR => CPU0_DEC_ADDR,
		DECODER_WRITE_N => CPU0_DEC_WRITE_N,
		DECODER_WRITE_DATA => CPU0_DEC_WRITE_DATA,
		DECODER_READY => CPU0_DEC_READY,
		DECODER_DATA => CPU0_DEC_DATA
	);
end generate;

gen_cpu_cache_off : if enable_cpu_cache = 0 generate
	CPU0_DEC_FETCH <= CPU_FETCH;
	CPU0_DEC_ADDR <= CPU_ADDR;
	CPU0_DEC_WRITE_N <= R_W_N;
	CPU0_DEC_WRITE_DATA <= CPU_DO;
	CPU_READY <= CPU0_DEC_READY;
	CPU_DI <= CPU0_DEC_DATA;
end generate;

gen_65816_on : if enable_65816 = 1 generate
	signal cpu816_fetch : std_logic;
	signal cpu816_addr : std_logic_vector(15 downto 0);
	signal cpu816_write_n : std_logic;
	signal cpu816_write_data : std_logic_vector(7 downto 0);
	signal cpu816_arb_ready : std_logic;
	signal cpu816_arb_data : std_logic_vector(7 downto 0);
	signal cpu816_ready : std_logic;
begin
	gen_65816_uncached : if enable_65816_cache = 0 generate
		cpu65816_bridge1 : cpu65816_bridge
		PORT MAP(
			CLK => CLK,
			RESET_N => RESET_N,
			ENABLE_CPU => RAPIDUS_ON,
			THROTTLE => CPU_SHARED_ENABLE,
			RDY => ANTIC_RDY,
			ANTIC_FETCH => ANTIC_FETCH,
			ANTIC_READY => MEMORY_READY_ANTIC,
			IRQ_N => IRQ_n,
			NMI_N => NMI_n,
			CPU_READY_OUT => cpu816_ready,
			MEM_FETCH => cpu816_fetch,
			MEM_ADDR => cpu816_addr,
			MEM_WRITE_N => cpu816_write_n,
			MEM_WRITE_DATA => cpu816_write_data,
			MEM_READY => cpu816_arb_ready,
			MEM_DATA => cpu816_arb_data,
			ADDR_FULL => open,
			ADDR_NEXT_FULL => open,
			VDA_OUT => open,
			VPA_OUT => open,
			VPB_N_OUT => open,
			E_OUT => open
		);

		CPU816_SDRAM_VALID <= '0';
		CPU816_SDRAM_WRITE <= '0';
		CPU816_SDRAM_ADDR <= (others => '0');
		CPU816_SDRAM_LEN <= (others => '0');
		CPU816_SDRAM_DATA <= (others => '0');
		CPU816_SDRAM_BE <= (others => '0');
	end generate;

	gen_65816_cached : if enable_65816_cache = 1 generate
		signal cpu816_addr_full : std_logic_vector(23 downto 0);
		signal cpu816_map_cached : std_logic;
		signal cpu816_map_writable : std_logic;
		signal cpu816_map_bank_ram : std_logic;
		signal cpu816_map_phys_page : std_logic_vector(11 downto 0);
		signal cpu816_bypass_bank0 : std_logic;
		signal cpu816_clear_cache : std_logic;
	begin
		-- Bypass Bank 0 cache at 1x for exact Acid800 timing, with legacy PBI takeover, or while freezer is active
		cpu816_bypass_bank0 <= '1' when (THROTTLE_COUNT_6502_ADJ = "000001"
			or (PBI_REGIONS = '0' and PBI_TAKEOVER = '1')
			or freezer_enable = '1') else '0';

		-- Clear after any firmware write to RAM, ROM, SDRAM, or the Atari window
		cpu816_clear_cache <= '1' when (DMA_FETCH = '1' and DMA_READ_ENABLE = '0'
			and (DMA_32BIT_WRITE_ENABLE = '1' or DMA_16BIT_WRITE_ENABLE = '1' or DMA_8BIT_WRITE_ENABLE = '1')) else '0';

		cpu816_map : entity work.cpu6502_map_table
		PORT MAP(
			CLK => CLK,
			RESET_N => RESET_N,
			ATARI800MODE => ATARI800MODE,
			RAM_SELECT => RAM_SELECT(2 downto 0),
			ROM_IN_RAM => ROM_IN_RAM,
			PORTB => PORTB_OPTIONS,
			BASIC => CPU_BASIC_OUT,
			BANK => CPU_BANK_OUT,
			BANK_CPU => CPU_BANK_ENABLE_OUT,
			SELF_TEST_IN_BANK => CPU_SELF_TEST_IN_BANK_OUT,
			PBI_MPD_N => PBI_MPD_N,
			PBI_REGIONS => PBI_REGIONS,
			PBI_BUS_8000 => PBI_BUS_8000,
			PBI_BUS_A000 => PBI_BUS_A000,
			PBI_BUS_D800 => PBI_BUS_D800,
			CART_ENABLE => CPU_CART_ENABLE_OUT,
			CART_RD4 => CPU_CART_RD4_OUT,
			CART_RD5 => CPU_CART_RD5_OUT,
			MEMAC_CPU_WINDOW => memac_cpu_window,
			FREEZER_ENABLE => freezer_enable,
			ADDR => cpu816_addr_full(15 downto 11),
			CACHED => cpu816_map_cached,
			WRITABLE => cpu816_map_writable,
			BANK_RAM_OUT => cpu816_map_bank_ram,
			PHYS_PAGE => cpu816_map_phys_page
		);

		cpu65816_cache_bridge1 : cpu65816_cache_bridge
		PORT MAP(
			CLK => CLK,
			RESET_N => RESET_N,
			ENABLE_CPU => RAPIDUS_ON,
			THROTTLE => CPU_SHARED_ENABLE,
			BYPASS_BANK0 => cpu816_bypass_bank0,
			CLEAR_CACHE => cpu816_clear_cache,
			RDY => ANTIC_RDY,
			ANTIC_FETCH => ANTIC_FETCH,
			ANTIC_READY => MEMORY_READY_ANTIC,
			IRQ_N => IRQ_n,
			NMI_N => NMI_n,
			CPU_READY_OUT => cpu816_ready,
			MAP_CACHED => cpu816_map_cached,
			MAP_WRITABLE => cpu816_map_writable,
			MAP_BANK_RAM => cpu816_map_bank_ram,
			MAP_PHYS_PAGE => cpu816_map_phys_page,
			ATARI800MODE => ATARI800MODE,
			RAM_SELECT => RAM_SELECT(2 downto 0),
			MEM_FETCH => cpu816_fetch,
			MEM_ADDR => cpu816_addr,
			MEM_WRITE_N => cpu816_write_n,
			MEM_WRITE_DATA => cpu816_write_data,
			MEM_READY => cpu816_arb_ready,
			MEM_DATA => cpu816_arb_data,
			SDRAM_VALID => CPU816_SDRAM_VALID,
			SDRAM_WRITE => CPU816_SDRAM_WRITE,
			SDRAM_ADDR => CPU816_SDRAM_ADDR,
			SDRAM_LEN => CPU816_SDRAM_LEN,
			SDRAM_DATA => CPU816_SDRAM_DATA,
			SDRAM_BE => CPU816_SDRAM_BE,
			SDRAM_READY => CPU816_SDRAM_READY,
			SDRAM_RVALID => CPU816_SDRAM_RVALID,
			SDRAM_RDATA => CPU816_SDRAM_RDATA,
			ADDR_FULL => cpu816_addr_full
		);
	end generate;

	cpu_arbiter1 : entity work.cpu_decoder_arbiter
	PORT MAP(
		CLK => CLK,
		RESET_N => RESET_N,
		CPU0_FETCH => CPU0_DEC_FETCH,
		CPU0_ADDR => CPU0_DEC_ADDR,
		CPU0_WRITE_N => CPU0_DEC_WRITE_N,
		CPU0_WRITE_DATA => CPU0_DEC_WRITE_DATA,
		CPU0_READY => CPU0_DEC_READY,
		CPU0_DATA => CPU0_DEC_DATA,
		CPU1_ALLOW => RAPIDUS_ON,
		CPU1_FETCH => cpu816_fetch,
		CPU1_ADDR => cpu816_addr,
		CPU1_WRITE_N => cpu816_write_n,
		CPU1_WRITE_DATA => cpu816_write_data,
		CPU1_READY => cpu816_arb_ready,
		CPU1_DATA => cpu816_arb_data,
		DECODER_FETCH => DECODER_CPU_FETCH,
		DECODER_ADDR => DECODER_CPU_ADDR,
		DECODER_WRITE_N => DECODER_CPU_WRITE_N,
		DECODER_WRITE_DATA => DECODER_CPU_WRITE_DATA,
		DECODER_READY => MEMORY_READY_CPU,
		DECODER_DATA => MEMORY_DATA,
		SNOOP_WRITE => CPU_SNOOP_WRITE,
		SNOOP_ADDR => CPU_SNOOP_ADDR
	);

	ACTIVE_CPU_READY <= cpu816_ready when RAPIDUS_ON = '1' else CPU_READY;
end generate;

gen_65816_off : if enable_65816 = 0 generate
	DECODER_CPU_FETCH <= CPU0_DEC_FETCH;
	DECODER_CPU_ADDR <= CPU0_DEC_ADDR;
	DECODER_CPU_WRITE_N <= CPU0_DEC_WRITE_N;
	DECODER_CPU_WRITE_DATA <= CPU0_DEC_WRITE_DATA;
	CPU0_DEC_READY <= MEMORY_READY_CPU;
	CPU0_DEC_DATA <= MEMORY_DATA;
	CPU_SNOOP_WRITE <= '0';
	CPU_SNOOP_ADDR <= (others => '0');
	ACTIVE_CPU_READY <= CPU_READY;
	CPU816_SDRAM_VALID <= '0';
	CPU816_SDRAM_WRITE <= '0';
	CPU816_SDRAM_ADDR <= (others => '0');
	CPU816_SDRAM_LEN <= (others => '0');
	CPU816_SDRAM_DATA <= (others => '0');
	CPU816_SDRAM_BE <= (others => '0');
end generate;

antic1 : entity work.antic
GENERIC MAP(cycle_length => cycle_length)
PORT MAP(CLK => CLK,
		 WR_EN => ANTIC_WRITE_ENABLE,
		 RESET_N => RESET_N,
		 RNMI_N => ANTIC_RNMI_N,
		 MEMORY_READY_ANTIC => MEMORY_READY_ANTIC,
		 MEMORY_READY_CPU => MEMORY_READY_CPU,
		 ANTIC_ENABLE_179 => ANTIC_ENABLE_179,
		 PAL => PAL,
		 lightpen => ANTIC_LIGHTPEN,
		 ADDR => PBI_ADDR_INT(3 DOWNTO 0),
		 CPU_DATA_IN => WRITE_DATA,
		 MEMORY_DATA_IN => MEMORY_DATA,
		 NMI_N_OUT => ANTIC_NMI_n,
		 ANTIC_READY => ANTIC_RDY,
		 COLOUR_CLOCK_OUT => ANTIC_COLOUR_CLOCK_OUT,
		 HIGHRES_COLOUR_CLOCK_OUT => ANTIC_HIGHRES_COLOUR_CLOCK_OUT,
		 VBXE_COLOUR_CLOCK_OUT => ANTIC_VBXE_COLOUR_CLOCK_OUT,
		 dma_fetch_out => ANTIC_FETCH,
		 hcount_out => hcount_temp,
		 vcount_out => vcount_temp,
		 refresh_out => ANTIC_REFRESH_CYCLE,
		 vblank_out => ANTIC_VBLANK,
		 AN => ANTIC_AN,
		 DATA_OUT => ANTIC_DO,
		 dma_address_out => ANTIC_ADDR);
NMI_n <= ANTIC_NMI_n and EXT_NMI_N and FREEZER_TRIGGER_NMI_N;

assert not(sample=1 and low_memory/=0 and sample_ram_port=0) report "atari800core: the sample RAM has no place in the low memory maps" severity failure;

pokeymax1 : entity work.pokeymax_atari
GENERIC MAP(cycle_length => cycle_length,
		 pokeys => pokeys,
		 enable_covox => covox,
		 enable_sid => sid,
		 sid_mono => sid_mono,
		 enable_psg => psg,
		 enable_sample => sample,
		 enable_copper => copper,
		 enable_sio_fifo => sio_fifo,
		 enable_routing => audio_routing,
		 enable_amy => amy,
		 settings_store => pokeymax_settings_store,
		 save_logic => save_logic,
		 sample_ram_fast_bits => sample_ram_fast_bits,
		 board => pokeymax_board)
PORT MAP(CLK => CLK,
		 RESET_N => RESET_N,
		 ENABLE_CYCLE => ANTIC_ENABLE_179,
		 REQUEST => POKEY_REQUEST,
		 ADDR => POKEY_ADDR,
		 WRITE_N => POKEY_WRITE_N,
		 DATA_IN => WRITE_DATA,
		 ACK => POKEY_REQUEST_COMPLETE,
		 DATA_OUT => POKEY_DO,
		 CACHE_DATA_OUT => CACHE_POKEY_DO,
		 IRQ_N => POKEY_IRQ,
		 PAL => PAL,
		 SETTINGS => POKEYMAX_SETTINGS,
		 SETTINGS_WRITE => POKEYMAX_SETTINGS_WRITE,
		 SETTINGS_WRITE_DATA => POKEYMAX_SETTINGS_WRITE_DATA,
		 MODE => POKEYMAX_MODE,
		 SIO_FIFO_SWITCH => SIO_FIFO_SWITCH,
		 SIO_RXD => SIO_RXD,
		 SIO_TXD => SIO_TXD,
		 SIO_CLOCKIN_IN => SIO_CLOCKIN_IN,
		 SIO_CLOCKIN_OUT => SIO_CLOCKIN_OUT,
		 SIO_CLOCKIN_OE => SIO_CLOCKIN_OE,
		 SIO_CLOCKOUT => SIO_CLOCKOUT,
		 KEYBOARD_SCAN => KEYBOARD_SCAN,
		 KEYBOARD_RESPONSE => KEYBOARD_RESPONSE,
		 POT_IN => POT_IN,
		 POT_RESET => POT_RESET,
		 GTIA_SOUND => GTIA_SOUND,
		 SIO_AUDIO => SIO_AUDIO,
		 AUDIO_L => AUDIO_L,
		 AUDIO_R => AUDIO_R,
		 SAMPLE_RAM_REQUEST => SAMPLE_REQUEST,
		 SAMPLE_RAM_URGENT => SAMPLE_URGENT,
		 SAMPLE_RAM_READY => SAMPLE_READY,
		 SAMPLE_RAM_ADDR => SAMPLE_ADDR,
		 SAMPLE_RAM_WRITE_ENABLE => SAMPLE_WRITE_ENABLE,
		 SAMPLE_RAM_WRITE_DATA => SAMPLE_WRITE_DATA,
		 SAMPLE_RAM_READ_DATA => SAMPLE_READ_DATA);

-- the sample RAM through the address decoder, in the SDRAM that the 6502 uses
SAMPLE_RAM_MMU_GEN : if sample_ram_port=0 generate
	SAMPLE_MMU_REQUEST <= SAMPLE_REQUEST;
	SAMPLE_READY <= SAMPLE_MMU_READY;
	SAMPLE_READ_DATA <= MEMORY_DATA;
	SAMPLE_RAM_REQUEST <= '0';
end generate;

-- or on its own port. The address decoder still makes the 6502 wait for SAMPLE_URGENT
SAMPLE_RAM_PORT_GEN : if sample_ram_port=1 generate
	SAMPLE_MMU_REQUEST <= '0';
	SAMPLE_READY <= SAMPLE_RAM_READY;
	SAMPLE_READ_DATA <= SAMPLE_RAM_READ_DATA;
	SAMPLE_RAM_REQUEST <= SAMPLE_REQUEST;
end generate;

SAMPLE_RAM_ADDR <= SAMPLE_ADDR;
SAMPLE_RAM_WRITE_ENABLE <= SAMPLE_WRITE_ENABLE;
SAMPLE_RAM_WRITE_DATA <= SAMPLE_WRITE_DATA;

pia1 : entity work.pia
PORT MAP(CLK => CLK,
		 EN => PIA_READ_ENABLE,
		 WR_EN => PIA_WRITE_ENABLE,
		 RESET_N => RESET_N,
		 ENABLE_ORIG => ENABLE_179_MEMWAIT,
		 CA1 => CA1_IN,
		 CB1 => CB1_IN,
		 CA2_DIR_OUT => CA2_DIR_OUT,
		 CA2_IN => CA2_IN,
		 CA2_OUT => CA2_OUT,
		 CB2_DIR_OUT => CB2_DIR_OUT,
		 CB2_IN => CB2_IN,
		 CB2_OUT => CB2_OUT,
		 ADDR => PBI_ADDR_INT(1 DOWNTO 0),
		 CPU_DATA_IN => WRITE_DATA,
		 IRQA_N => PIA_IRQA,
		 IRQB_N => PIA_IRQB,
		 DATA_OUT => PIA_DO,
		 PORTA_IN => PORTA_IN,
		 PORTA_DIR_OUT => PORTA_DIR_OUT,
		 PORTA_OUT => PORTA_OUT,
		 PORTB_IN => PORTB_IN,
		 PORTB_DIR_OUT => PORTB_DIR_OUT,
		 PORTB_OUT => PORTB_OUT_INT);

-- The Atari and the firmware are masters of the memories
memory_masters1 : entity work.memory_masters
GENERIC MAP(ram_address_width => ram_address_width, firmware_sdram_port => firmware_sdram_port)
PORT MAP(CLK => CLK,
		 RESET_N => RESET_N,
		 DMA_FETCH => DMA_FETCH,
		 DMA_ADDR => DMA_ADDR,
		 DMA_READ_ENABLE => DMA_READ_ENABLE,
		 DMA_32BIT_WRITE_ENABLE => DMA_32BIT_WRITE_ENABLE,
		 DMA_16BIT_WRITE_ENABLE => DMA_16BIT_WRITE_ENABLE,
		 DMA_8BIT_WRITE_ENABLE => DMA_8BIT_WRITE_ENABLE,
		 DMA_WRITE_DATA => DMA_WRITE_DATA,
		 MEMORY_READY_DMA => MEMORY_READY_DMA,
		 DMA_MEMORY_DATA => DMA_MEMORY_DATA,
		 ATARI_WRITE_DATA => WRITE_DATA,
		 ATARI_SDRAM_REQUEST => ATARI_SDRAM_REQUEST,
		 ATARI_SDRAM_WRITE_ENABLE => ATARI_SDRAM_WRITE_ENABLE,
		 ATARI_SDRAM_ADDR => ATARI_SDRAM_ADDR,
		 ATARI_SDRAM_COMPLETE => ATARI_SDRAM_COMPLETE,
		 ATARI_RAM_REQUEST => ATARI_RAM_REQUEST,
		 ATARI_RAM_WRITE_ENABLE => ATARI_RAM_WRITE_ENABLE,
		 ATARI_RAM_ADDR => ATARI_RAM_ADDR,
		 ATARI_RAM_COMPLETE => ATARI_RAM_COMPLETE,
		 ATARI_ROM_REQUEST => ATARI_ROM_REQUEST,
		 ATARI_ROM_WRITE_ENABLE => ATARI_ROM_WRITE_ENABLE,
		 ATARI_ROM_ADDR => ATARI_ROM_ADDR,
		 ATARI_ROM_COMPLETE => ATARI_ROM_COMPLETE,
		 ATARI_DMA_FETCH => ATARI_DMA_FETCH,
		 ATARI_DMA_ADDR => ATARI_DMA_ADDR,
		 ATARI_DMA_WRITE_ENABLE => ATARI_DMA_WRITE_ENABLE,
		 ATARI_DMA_WRITE_DATA => ATARI_DMA_WRITE_DATA,
		 ATARI_DMA_READY => ATARI_DMA_READY,
		 ATARI_DATA => MEMORY_DATA,
		 ATARI_CACHE_DATA => MEMORY_CACHE_DATA,
		 SDRAM_REQUEST => SDRAM_REQUEST,
		 SDRAM_REQUEST_COMPLETE => SDRAM_REQUEST_COMPLETE,
		 SDRAM_READ_ENABLE => SDRAM_READ_ENABLE,
		 SDRAM_WRITE_ENABLE => SDRAM_WRITE_ENABLE,
		 SDRAM_ADDR => SDRAM_ADDR,
		 SDRAM_WRITE_DATA => SDRAM_WRITE_DATA,
		 SDRAM_WIDTH => SDRAM_WIDTH,
		 SDRAM_DATA => SDRAM_DO,
		 RAM_REQUEST => RAM_REQUEST,
		 RAM_REQUEST_COMPLETE => RAM_REQUEST_COMPLETE,
		 RAM_WRITE_ENABLE => RAM_WRITE_ENABLE,
		 RAM_ADDR => RAM_ADDR,
		 RAM_WRITE_DATA => RAM_WRITE_DATA,
		 RAM_WIDTH_16BIT => RAM_WIDTH_16BIT,
		 RAM_DATA => RAM_DO,
		 ROM_REQUEST => ROM_REQUEST,
		 ROM_REQUEST_COMPLETE => ROM_REQUEST_COMPLETE,
		 ROM_WRITE_ENABLE => ROM_WRITE_ENABLE,
		 ROM_ADDR => ROM_ADDR,
		 ROM_WRITE_DATA => ROM_WRITE_DATA,
		 ROM_DATA => ROM_DO,
		 FIRMWARE_SDRAM_REQUEST => FIRMWARE_SDRAM_REQUEST,
		 FIRMWARE_SDRAM_WRITE_ENABLE => FIRMWARE_SDRAM_WRITE_ENABLE,
		 FIRMWARE_SDRAM_ADDR => FIRMWARE_SDRAM_ADDR,
		 FIRMWARE_SDRAM_WRITE_DATA => FIRMWARE_SDRAM_WRITE_DATA,
		 FIRMWARE_SDRAM_WIDTH => FIRMWARE_SDRAM_WIDTH,
		 FIRMWARE_SDRAM_READY => FIRMWARE_SDRAM_READY,
		 FIRMWARE_SDRAM_READ_DATA => FIRMWARE_SDRAM_READ_DATA);

address_decoder1 : entity work.address_decoder
GENERIC MAP(low_memory => low_memory, internal_ram => internal_ram, ram_address_width => ram_address_width, registered_decoder => registered_decoder)
PORT MAP(CLK => CLK,
		 CPU_FETCH => DECODER_CPU_FETCH,
		 CPU_WRITE_N => DECODER_CPU_WRITE_N,
		 ANTIC_FETCH => ANTIC_FETCH,
		 DMA_FETCH => ATARI_DMA_FETCH,
		 RAM_REQUEST_COMPLETE => ATARI_RAM_COMPLETE,
		 ROM_REQUEST_COMPLETE => ATARI_ROM_COMPLETE,
		 PBI_REQUEST_COMPLETE => PBI_REQUEST_COMPLETE,
		 PBI_TAKEOVER => PBI_TAKEOVER,
		 PBI_RELEASE => PBI_RELEASE,
		 PBI_REGIONS => PBI_REGIONS,
		 PBI_WINDOW => PBI_WINDOW,
		 PBI_BUS_8000 => PBI_BUS_8000,
		 PBI_BUS_A000 => PBI_BUS_A000,
		 PBI_BUS_D800 => PBI_BUS_D800,
		 CART_RD5 => CART_RD5,
		 PBI_MPD_N => PBI_MPD_N,
		 reset_n => RESET_N,
		 SDRAM_REQUEST_COMPLETE => ATARI_SDRAM_COMPLETE,
		 ANTIC_ADDR => ANTIC_ADDR,
		 ANTIC_DATA => ANTIC_DO,
		 CACHE_ANTIC_DATA => CACHE_ANTIC_DO,
		 PBI_DATA => PBI_ROM_DO,
		 CPU_ADDR => DECODER_CPU_ADDR,
		 CPU_WRITE_DATA => DECODER_CPU_WRITE_DATA,
		 GTIA_DATA => GTIA_DO,
		 CACHE_GTIA_DATA => CACHE_GTIA_DO,
		 PIA_DATA => PIA_DO,
		 POKEY_DATA => POKEY_DO,
		 CACHE_POKEY_DATA => CACHE_POKEY_DO,
		 PORTB => PORTB_OPTIONS,
		 RAM_DATA => RAM_DO(7 DOWNTO 0),
		 ram_select => RAM_SELECT(2 downto 0),
		 ATARI800MODE => ATARI800MODE,
		 ROM_DATA => ROM_DO,
		 SDRAM_DATA => SDRAM_DO(7 DOWNTO 0),
		 DMA_ADDR => ATARI_DMA_ADDR,
		 DMA_WRITE_ENABLE => ATARI_DMA_WRITE_ENABLE,
		 DMA_WRITE_DATA => ATARI_DMA_WRITE_DATA,
		 MEMORY_READY_ANTIC => MEMORY_READY_ANTIC,
		 MEMORY_READY_DMA => ATARI_DMA_READY,
		 MEMORY_READY_CPU => MEMORY_READY_CPU,
		 GTIA_WR_ENABLE => GTIA_WRITE_ENABLE,
		 POKEY_REQUEST => POKEY_REQUEST,
		 POKEY_REQUEST_COMPLETE => POKEY_REQUEST_COMPLETE,
		 COVOX_SWITCH => COVOX_ON,
		 POKEY_ADDR => POKEY_ADDR,
		 POKEY_WRITE_N => POKEY_WRITE_N,
		 SAMPLE_RAM_REQUEST => SAMPLE_MMU_REQUEST,
		 SAMPLE_RAM_URGENT => SAMPLE_URGENT,
		 SAMPLE_RAM_WRITE_ENABLE => SAMPLE_WRITE_ENABLE,
		 SAMPLE_RAM_ADDR => SAMPLE_ADDR,
		 SAMPLE_RAM_WRITE_DATA => SAMPLE_WRITE_DATA,
		 SAMPLE_RAM_READY => SAMPLE_MMU_READY,
		 ANTIC_WR_ENABLE => ANTIC_WRITE_ENABLE,
		 PIA_WR_ENABLE => PIA_WRITE_ENABLE,
		 PIA_RD_ENABLE => PIA_READ_ENABLE,
		 RAM_WR_ENABLE => ATARI_RAM_WRITE_ENABLE,
		 ROM_WR_ENABLE => ATARI_ROM_WRITE_ENABLE,
		 PBI_WR_ENABLE => PBI_WRITE_ENABLE,
		 RAM_REQUEST => ATARI_RAM_REQUEST,
		 ROM_REQUEST => ATARI_ROM_REQUEST,
		 PBI_REQUEST => PBI_REQUEST,
		 CART_TRIG3_OUT => cart_trig3_out,
		 SDRAM_WRITE_EN => ATARI_SDRAM_WRITE_ENABLE,
		 SDRAM_REQUEST => ATARI_SDRAM_REQUEST,
		 MEMORY_DATA => MEMORY_DATA,
		 MEMORY_CACHE_DATA => MEMORY_CACHE_DATA,
		 PBI_ADDR => PBI_ADDR_INT,
		 PBI_BUS_ADDR => PBI_ADDR,
		 PBI_CPU_WAIT => PBI_CPU_WAIT,
		 RAM_ADDR => ATARI_RAM_ADDR,
		 ROM_ADDR => ATARI_ROM_ADDR,
		 SDRAM_ADDR => ATARI_SDRAM_ADDR,
		 WRITE_DATA => WRITE_DATA,
		 cart_select => CART_EMULATION_SELECT,
		 rom_in_ram => ROM_IN_RAM,
		 freezer_enable => freezer_enable,
		 freezer_activate => freezer_activate_combined,
		 freezer_state_out => freezer_state,
		 state_reg_out => state_reg_out,
		 VBXE_SWITCH => VBXE_ON,
		 VBXE_REG_BASE => VBXE_REG_BASE,
		 VBXE_DATA => VBXE_DO,
		 CACHE_VBXE_DATA => CACHE_VBXE_DO,
		 VBXE_WRITE_ENABLE => VBXE_WRITE_ENABLE,
		 VBXE_SOFT_RESET => VBXE_SOFT_RESET,
		 HALT => HALT,
		 VBXE_HIDE => VBXE_HIDE,
		 memac_address => memac_address,
		 memac_write_enable => memac_write_enable,
		 memac_cpu_access => memac_cpu_access,
		 memac_antic_access => memac_antic_access,
		 memac_check => memac_check,
		 memac_data_write => memac_data_write,
		 memac_data_read => memac_data_read,
		 memac_request => memac_request,
		 memac_request_complete => memac_request_complete,
		 CPU_BANK_OUT => CPU_BANK_OUT,
		 CPU_BANK_ENABLE_OUT => CPU_BANK_ENABLE_OUT,
		 CPU_SELF_TEST_IN_BANK_OUT => CPU_SELF_TEST_IN_BANK_OUT,
		 CPU_BASIC_OUT => CPU_BASIC_OUT,
		 CPU_CART_ENABLE_OUT => CPU_CART_ENABLE_OUT,
		 CPU_CART_RD4_OUT => CPU_CART_RD4_OUT,
		 CPU_CART_RD5_OUT => CPU_CART_RD5_OUT);

	process(ATARI800MODE,GTIA_TRIG,PORTB_OUT_INT,CART_TRIG3_OUT)
	begin
		PORTB_OPTIONS <= (others=>'0');
		GTIA_TRIG_MERGED <= (others=>'0');

		if (ATARI800MODE='0') then
			PORTB_OPTIONS <= PORTB_OUT_INT;
			GTIA_TRIG_MERGED <= (cart_trig3_out and GTIA_TRIG(3)) & GTIA_TRIG(2 downto 0); -- NOTE, inputs ignored, careful when adding 4 joystick support
		else
			PORTB_OPTIONS <= (others=>'0');
			GTIA_TRIG_MERGED <= GTIA_TRIG(3 downto 0);
		end if;
	end process;

CONSOL_IN <= '1'&CONSOL_OPTION&CONSOL_SELECT&CONSOL_START;
		 	 
gtia1 : entity work.gtia
GENERIC MAP(PRIOR_EARLY => gtia_prior_early, PRIOR_HOLD => gtia_prior_hold)
PORT MAP(CLK => CLK,
		 WR_EN => GTIA_WRITE_ENABLE,
		 ANTIC_FETCH => ANTIC_FETCH, -- for first pmg fetch
		 CPU_ENABLE_ORIGINAL => ENABLE_179_MEMWAIT, -- for subsequent pmg fetches
		 RESET_N => RESET_N,
		 PAL => PAL,
		 CLIP_SIDES => CLIP_SIDES_MERGED,
		 GTIA_XCOLOR => XCOLOR_MERGED,
		 ENABLE_179 => ANTIC_ENABLE_179,
		 COLOUR_CLOCK => ANTIC_COLOUR_CLOCK_OUT,
		 COLOUR_CLOCK_HIGHRES => ANTIC_HIGHRES_COLOUR_CLOCK_OUT,
		 CONSOL_OUT => CONSOL_OUT,
		 CONSOL_IN => CONSOL_IN,
		 TRIG => GTIA_TRIG_MERGED,
		 ADDR => PBI_ADDR_INT(4 DOWNTO 0),
		 AN => ANTIC_AN,
		 CPU_DATA_IN => WRITE_DATA,
		 MEMORY_DATA_IN => MEMORY_DATA,
		 VSYNC => VIDEO_VS,
		 HSYNC => VIDEO_HS,
		 CSYNC => VIDEO_CS,
		 BLANK => VIDEO_BLANK,
		 BURST => VIDEO_BURST,
		 START_OF_FIELD => VIDEO_START_OF_FIELD,
		 ODD_LINE => VIDEO_ODD_LINE,
		 VBXE_COLOUR_OUT => VBXE_COLOUR,
		 GTIA_COLOUR_OUT => GTIA_COLOUR,
		 DATA_OUT => GTIA_DO,
		 COLOUR_CLOCK_VBXE => GTIA_VBXE_COLOUR_CLOCK,
		 VBXE_XCOLOR => VBXE_XCOLOR_GTIA,
		 GTIA_HIGHRES_OUT => GTIA_HIGHRES_OUT,
		 GTIA_HIGHRES_IN => GTIA_HIGHRES_IN,
		 GTIA_ACTIVE_HR_OUT => GTIA_ACTIVE_HR_OUT,
		 GTIA_ACTIVE_HR_IN => GTIA_ACTIVE_HR_IN,
		 GTIA_PRIOR => GTIA_PRIOR,
		 GTIA_PRIOR_IN => GTIA_PRIOR_IN,
		 GTIA_PRIOR_RAW => GTIA_PRIOR_RAW,
		 GTIA_VSYNC => GTIA_VSYNC,
		 GTIA_HPOS => GTIA_HPOS,
		 GTIA_PF0_OUT => GTIA_PF0_OUT,
		 GTIA_PF1_OUT => GTIA_PF1_OUT,
		 GTIA_PF2_OUT => GTIA_PF2_OUT,
		 GTIA_PF3_OUT => GTIA_PF3_OUT,
		 GTIA_PF0_IN => GTIA_PF0_IN,
		 GTIA_PF1_IN => GTIA_PF1_IN,
		 GTIA_PF2_IN => GTIA_PF2_IN,
		 VBXE_PF_PALETTE => VBXE_PF_PALETTE,
		 VBXE_OV_PALETTE => VBXE_OV_PALETTE,
		 VBXE_OV_PIXEL => VBXE_OV_PIXEL,
		 VBXE_OV_PIXEL_ACTIVE => VBXE_OV_PIXEL_ACTIVE,
		 VBXE_PALETTE_OUT => VBXE_PALETTE);

GTIA_SOUND <= CONSOL_OUT(3);
GTIA_VBXE_COLOUR_CLOCK <= VBXE_VISIBLE and ANTIC_VBXE_COLOUR_CLOCK_OUT;
VBXE_XCOLOR_GTIA <= VBXE_XCOLOR and not(VBXE_HIDE);
CLIP_SIDES_MERGED <= GTIA_CLIP_SIDES when VBXE_HIDE='1' else CLIP_SIDES_GTIA;
XCOLOR_MERGED <= GTIA_XCOLOR when VBXE_HIDE='1' else XCOLOR_GTIA;

gen_vbxe_on : if enable_vbxe=1 generate
	signal VIDEO_R_VBXE : std_logic_vector(7 downto 0);
	signal VIDEO_G_VBXE : std_logic_vector(7 downto 0);
	signal VIDEO_B_VBXE : std_logic_vector(7 downto 0);
	signal VIDEO_R_GTIA : std_logic_vector(7 downto 0);
	signal VIDEO_G_GTIA : std_logic_vector(7 downto 0);
	signal VIDEO_B_GTIA : std_logic_vector(7 downto 0);
	signal VBXE_MEMAC_CHECK : std_logic;
begin

vbxe_board : VBXE
GENERIC MAP (cycle_length => cycle_length, atmap_bram => true, palette_path => vbxe_palette_path, split_memory => vbxe_split_memory)
PORT MAP(
	CLK => CLK,
	ENABLE => VBXE_ON,
	HIDE => VBXE_HIDE,
	VER_127 => VBXE_VER_127,
	TURBO => VBXE_TURBO,
	GTIA_CLIP_IN => GTIA_CLIP_SIDES,
	GTIA_CLIP_OUT => CLIP_SIDES_GTIA,
	GTIA_XCOLOR_IN => GTIA_XCOLOR,
	GTIA_XCOLOR_OUT => XCOLOR_GTIA,
	ENABLE_179 => ANTIC_ENABLE_179,
	RESET_N => RESET_N,
	POWER_RESET => POWER_RESET,
	SOFT_RESET => VBXE_SOFT_RESET,
	PAL => PAL,
	ADDR => PBI_ADDR_INT(4 DOWNTO 0),
	DATA_IN => WRITE_DATA,
	WR_EN => VBXE_WRITE_ENABLE,
	DATA_OUT => VBXE_DO,
	PALETTE_GET_COLOR => VBXE_COLOUR,
	PALETTE_GET_INDEX => VBXE_PALETTE,
	R_OUT => VIDEO_R_VBXE,
	G_OUT => VIDEO_G_VBXE,
	B_OUT => VIDEO_B_VBXE,
	VBXE_UPLOAD_PALETTE_RGB => VBXE_PALETTE_RGB,
	VBXE_UPLOAD_PALETTE_INDEX => VBXE_PALETTE_INDEX,
	VBXE_UPLOAD_PALETTE_COLOR => VBXE_PALETTE_COLOR,

	vram_addr => vbxe_vram_addr,
	vram_data => vbxe_vram_data,
	vram_data_in => vbxe_vram_data_in,
	vram_request => vbxe_vram_request,
	vram_wr_en => vbxe_vram_wr_en,
	vram_request_complete => vbxe_vram_request_complete,

	vram_stream => vbxe_vram_stream,
	overlay_next => vbxe_overlay_next,
	xdl_next => vbxe_xdl_next,
	map_next => vbxe_map_next,
	read_ahead => vbxe_read_ahead,
	drop => vbxe_drop,
	memac_vram_addr => vbxe_memac_addr,
	memac_vram_data => vbxe_memac_data,
	memac_vram_data_in => vbxe_memac_data_in,
	memac_vram_request => vbxe_memac_request,
	memac_vram_wr_en => vbxe_memac_wr_en,
	memac_vram_request_complete => vbxe_memac_request_complete,
	blitter_vram_addr => vbxe_blitter_addr,
	blitter_vram_data_out => vbxe_blitter_data,
	blitter_vram_data_in => vbxe_blitter_data_in,
	blitter_vram_request => vbxe_blitter_request,
	blitter_vram_wr_en => vbxe_blitter_wr_en,
	blitter_vram_request_complete => vbxe_blitter_request_complete,

	memac_address => memac_address,
	memac_write_enable => memac_write_enable,
	memac_cpu_access => memac_cpu_access,
	memac_antic_access => memac_antic_access,
	memac_check => VBXE_MEMAC_CHECK,
	memac_cpu_window => memac_cpu_window,
	memac_data_in => memac_data_write,
	memac_data_out => memac_data_read,
	memac_request => memac_request,
	memac_request_complete => memac_request_complete,
	irq_n => VBXE_IRQ_N,
	video_clock_antic_lowres => ANTIC_COLOUR_CLOCK_OUT,
	video_clock_antic_highres => ANTIC_HIGHRES_COLOUR_CLOCK_OUT,
	video_clock_vbxe => ANTIC_VBXE_COLOUR_CLOCK_OUT,
	gtia_highres => GTIA_HIGHRES_OUT,
	gtia_highres_mod => GTIA_HIGHRES_IN,
	gtia_active_hr => GTIA_ACTIVE_HR_OUT,
	gtia_active_hr_mod => GTIA_ACTIVE_HR_IN,
	gtia_prior => GTIA_PRIOR,
	gtia_prior_mod => GTIA_PRIOR_IN,
	gtia_prior_raw => GTIA_PRIOR_RAW,
	gtia_pf0 => GTIA_PF0_OUT,
	gtia_pf1 => GTIA_PF1_OUT,
	gtia_pf2 => GTIA_PF2_OUT,
	gtia_pf3 => GTIA_PF3_OUT,
	map_pf0 => GTIA_PF0_IN,
	map_pf1 => GTIA_PF1_IN,
	map_pf2 => GTIA_PF2_IN,
	pf_palette => VBXE_PF_PALETTE,
	ov_palette => VBXE_OV_PALETTE,
	ov_pixel => VBXE_OV_PIXEL,
	ov_pixel_active => VBXE_OV_PIXEL_ACTIVE,
	xcolor => VBXE_XCOLOR,
	VSYNC => GTIA_VSYNC,
	GTIA_HPOS => GTIA_HPOS);

	memac_check <= VBXE_MEMAC_CHECK and VBXE_VISIBLE;

	vbxe_mirror : entity work.reg_file
	generic map(BYTES=>32,WIDTH=>5)
	port map(
		CLK => CLK,
		ADDR => PBI_ADDR_INT(4 downto 0),
		DATA_IN => WRITE_DATA,
		WR_EN => VBXE_WRITE_ENABLE,
		DATA_OUT => CACHE_VBXE_DO
	);

	vbxe_gtia_palette : entity work.gtia_palette
		port map (PAL=>PAL, ATARI_COLOUR=>VBXE_COLOUR, R_next=>VIDEO_R_GTIA, G_next=>VIDEO_G_GTIA, B_next=>VIDEO_B_GTIA);

	VIDEO_R_WIDE <= VIDEO_R_VBXE when VBXE_VISIBLE = '1' else VIDEO_R_GTIA;
	VIDEO_G_WIDE <= VIDEO_G_VBXE when VBXE_VISIBLE = '1' else VIDEO_G_GTIA;
	VIDEO_B_WIDE <= VIDEO_B_VBXE when VBXE_VISIBLE = '1' else VIDEO_B_GTIA;
end generate;

gen_vbxe_off : if enable_vbxe=0 generate
	CLIP_SIDES_GTIA <= GTIA_CLIP_SIDES;
	XCOLOR_GTIA <= GTIA_XCOLOR;
	VBXE_DO <= (others=>'1');
	CACHE_VBXE_DO <= (others=>'1');
	VBXE_IRQ_N <= '1';
	VBXE_XCOLOR <= '0';
	memac_check <= '0';
	memac_cpu_window <= (others=>'0');
	memac_data_read <= (others=>'0');
	memac_request_complete <= '0';
	vbxe_vram_addr <= (others=>'0');
	vbxe_vram_data <= (others=>'0');
	vbxe_vram_request <= '0';
	vbxe_vram_wr_en <= '0';
	vbxe_vram_stream <= (others=>'0');
	vbxe_overlay_next <= (others=>'0');
	vbxe_xdl_next <= (others=>'0');
	vbxe_map_next <= (others=>'0');
	vbxe_read_ahead <= (others=>'0');
	vbxe_drop <= (others=>'0');
	vbxe_memac_addr <= (others=>'0');
	vbxe_memac_data <= (others=>'0');
	vbxe_memac_request <= '0';
	vbxe_memac_wr_en <= '0';
	vbxe_blitter_addr <= (others=>'0');
	vbxe_blitter_data <= (others=>'0');
	vbxe_blitter_request <= '0';
	vbxe_blitter_wr_en <= '0';
	GTIA_HIGHRES_IN <= '0';
	GTIA_ACTIVE_HR_IN <= (others=>'0');
	GTIA_PRIOR_IN <= (others=>'0');
	GTIA_PF0_IN <= (others=>'0');
	GTIA_PF1_IN <= (others=>'0');
	GTIA_PF2_IN <= (others=>'0');
	VBXE_PF_PALETTE <= (others=>'0');
	VBXE_OV_PALETTE <= (others=>'0');
	VBXE_OV_PIXEL <= (others=>'0');
	VBXE_OV_PIXEL_ACTIVE <= '0';
end generate;

-- colour palette without VBXE

gen_palette_none : if enable_vbxe=0 and palette=0 generate
	VIDEO_B_WIDE <= VBXE_COLOUR;
	VIDEO_R_WIDE <= (others => '0');
	VIDEO_G_WIDE <= (others => '0');
end generate;

gen_palette_on : if enable_vbxe=0 and palette=1 generate
	palette4 : entity work.gtia_palette
		port map (PAL=>PAL, ATARI_COLOUR=>VBXE_COLOUR, R_next=>VIDEO_R_WIDE, G_next=>VIDEO_G_WIDE, B_next=>VIDEO_B_WIDE);
end generate;

VIDEO_R(video_bits-1 downto 0) <= VIDEO_R_WIDE(7 downto 8-video_bits);
VIDEO_G(video_bits-1 downto 0) <= VIDEO_G_WIDE(7 downto 8-video_bits);
VIDEO_B(video_bits-1 downto 0) <= VIDEO_B_WIDE(7 downto 8-video_bits);

irq_glue1 : entity work.irq_glue
PORT MAP(pokey_irq => POKEY_IRQ,
		 pia_irqa => PIA_IRQA,
		 pia_irqb => PIA_IRQB,
		 pbi_irq => PBI_IRQ_N,
		 vbxe_irq => VBXE_IRQ_N,
		 combined_irq => IRQ_n);
		 
-- TODO - generic ram infer?
gtia_mirror : entity work.reg_file
generic map(BYTES=>32,WIDTH=>5,SAVE_LOGIC=>save_logic)
port map(
	CLK => CLK,
	ADDR => PBI_ADDR_INT(4 downto 0),
	DATA_IN => WRITE_DATA,
	WR_EN => GTIA_WRITE_ENABLE,
	DATA_OUT => CACHE_GTIA_DO
);	

antic_mirror : entity work.reg_file
generic map(BYTES=>16,WIDTH=>4,SAVE_LOGIC=>save_logic)
port map(
	CLK => CLK,
	ADDR => PBI_ADDR_INT(3 downto 0),
	DATA_IN => WRITE_DATA,
	WR_EN => ANTIC_WRITE_ENABLE,
	DATA_OUT => CACHE_ANTIC_DO
);	

-- freezer debug trigger
gen_trig_on : if freezer_debug=1 generate
freezertrig : entity work.freezer_debug_trigger 
	PORT MAP
	(
		CLK => CLK,
		RESET_N => RESET_N,
	
		CPU_ADDR => CPU_ADDR,
		CPU_WRITE_DATA => CPU_DO,
		CPU_READ_DATA => CPU_DI,
		CPU_FETCH => CPU_FETCH,
		CPU_FETCH_COMPLETE => CPU_READY, -- CPU FETCH and CPU_READY
		CPU_W_N => R_W_N,

		-- freezer info
		FREEZER_ENABLE => FREEZER_ENABLE,
		FREEZER_STATE => FREEZER_STATE,
	
		-- settings on what we should match
		DEBUG_ADDR => FREEZER_DEBUG_ADDR,
		DEBUG_DATA => FREEZER_DEBUG_DATA,
		DEBUG_READ => FREEZER_DEBUG_READ,
		DEBUG_WRITE => FREEZER_DEBUG_WRITE,
		DEBUG_DATA_MATCH => FREEZER_DEBUG_DATA_MATCH,
	
		FREEZER_TRIGGER => FREEZER_TRIGGER_ACTIVATE,
		FREEZER_NMI_N => FREEZER_TRIGGER_NMI_N
	);
end generate;
gen_trig_off : if freezer_debug=0 generate
	freezer_trigger_activate <= '0';
	FREEZER_TRIGGER_NMI_N <= '1';
end generate;
	freezer_activate_combined <= freezer_trigger_activate or freezer_activate;

-- outputs
ENABLE_179_EARLY <= ANTIC_ENABLE_179;
PORTB_OUT <= PORTB_OUT_INT;
ANTIC_REFRESH <= ANTIC_REFRESH_CYCLE;

memory_ready_antic_out <= memory_ready_antic;
memory_ready_cpu_out <= ACTIVE_CPU_READY;
shared_enable_out <= cpu_shared_enable;
nmi_n_out <= nmi_n;
irq_n_out <= irq_n;
rdy_out <= antic_rdy;
an_out <= antic_an;
freezer_state_out <= freezer_state;

END bdf_type;

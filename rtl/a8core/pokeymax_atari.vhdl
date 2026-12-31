---------------------------------------------------------------------------
-- (c) 2020 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------

LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.AudioTypes.all;
use work.CommonFunctions.all;
use work.PokeymaxVersion.all;

-- PokeyMAX (rtl/pokeymax) in the Atari core, in the place of its POKEYs and mixer.
-- The settings come from a port at each reset, the tables are in logic and the sample RAM is 64K of the
-- core's SDRAM. Putting PokeyMAX inside the Atari core, with its settings from a port and its sample
-- RAM in SDRAM, follows Wojciech Mostowski's version.
--
-- Without any extras this is one POKEY at every 16th address, as in the machine.
--
-- The bus has a register each way. The core's address comes from a long path (6502, ANTIC, decoder) and its
-- read data goes into another (decoder, 6502), and PokeyMAX's registers don't fit between them in one clock.
ENTITY pokeymax_atari IS
GENERIC
(
	cycle_length : integer := 16;                         -- clocks per ENABLE_CYCLE

	pokeys : integer := 1;                                -- 1, 2 or 4
	enable_covox : integer := 0;
	enable_sid : integer := 0;                            -- PokeyMAX's two, 6581 or 8580. For cycle_length 32
	sid_mono : integer := 0;                              -- 1: just the first SID, on both sides
	enable_psg : integer := 0;
	enable_sample : integer := 0;
	enable_copper : integer := 0;                         -- with enable_sample
	enable_sio_fifo : integer := 0;
	enable_routing : integer := 0;
	enable_amy : integer := 0;                            -- needs cycle_length 32: AMY's clock is CLK/14
	settings_store : integer := 0;                        -- 1: PokeyMAX's flash registers write the settings, to SETTINGS_WRITE
	save_logic : integer := 0;                            -- 1: mirrors in MLABs, tables in a block RAM
	sample_ram_fast_bits : integer := 0;                  -- the first 2**n bytes of the sample RAM are in block RAM, 0=none

	-- name of the board, atascii. pokeycfg shows the version (pokeymax/version.vhdl) and then this.
	-- No digit as the 4th character: pokeycfg takes that one for the size of PokeyMAX's FPGA
	board : string(1 to 6) := "ATARI "
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	ENABLE_CYCLE : IN STD_LOGIC;                          -- 1.79MHz

	-- bus: request for one clock, the other inputs held until the ack. The read data is there with the ack,
	-- 3 clocks after the request or more
	REQUEST : IN STD_LOGIC;
	ADDR : IN STD_LOGIC_VECTOR(7 downto 0);
	WRITE_N : IN STD_LOGIC;
	DATA_IN : IN STD_LOGIC_VECTOR(7 downto 0);
	ACK : OUT STD_LOGIC;
	DATA_OUT : OUT STD_LOGIC_VECTOR(7 downto 0);
	CACHE_DATA_OUT : OUT STD_LOGIC_VECTOR(7 downto 0);    -- last write to this register of POKEY 1 or 2, for the freezer

	IRQ_N : OUT STD_LOGIC;

	PAL : IN STD_LOGIC;
	SETTINGS : IN STD_LOGIC_VECTOR(63 downto 0);          -- two words of config_regs, loaded at reset. PAL replaces theirs. 0=the defaults
	SETTINGS_WRITE : OUT STD_LOGIC_VECTOR(1 downto 0);    -- one clock, per word: SETTINGS is to have this from now on
	SETTINGS_WRITE_DATA : OUT STD_LOGIC_VECTOR(31 downto 0);

	-- switches for the user. MODE is to be followed by a reset, as that loads the settings
	MODE : IN STD_LOGIC_VECTOR(1 downto 0) := "00";       -- 0=PokeyMAX, 1=just two POKEYs, 2=just one
	SIO_FIFO_SWITCH : IN STD_LOGIC := '1';                -- 0=as without enable_sio_fifo

	SIO_RXD : IN STD_LOGIC;
	SIO_TXD : OUT STD_LOGIC;
	SIO_CLOCKIN_IN : IN STD_LOGIC;
	SIO_CLOCKIN_OUT : OUT STD_LOGIC;
	SIO_CLOCKIN_OE : OUT STD_LOGIC;
	SIO_CLOCKOUT : OUT STD_LOGIC;

	KEYBOARD_SCAN : OUT STD_LOGIC_VECTOR(5 downto 0);
	KEYBOARD_RESPONSE : IN STD_LOGIC_VECTOR(1 downto 0);

	POT_IN : IN STD_LOGIC_VECTOR(7 downto 0);
	POT_RESET : OUT STD_LOGIC;

	GTIA_SOUND : IN STD_LOGIC;
	SIO_AUDIO : IN STD_LOGIC_VECTOR(7 downto 0);

	AUDIO_L : OUT STD_LOGIC_VECTOR(15 downto 0);          -- signed, low passed
	AUDIO_R : OUT STD_LOGIC_VECTOR(15 downto 0);

	-- sample RAM: see pokeymax/sample/ram_slow.vhdl
	SAMPLE_RAM_REQUEST : OUT STD_LOGIC;
	SAMPLE_RAM_URGENT : OUT STD_LOGIC;
	SAMPLE_RAM_READY : IN STD_LOGIC;
	SAMPLE_RAM_ADDR : OUT STD_LOGIC_VECTOR(15 downto 0);
	SAMPLE_RAM_WRITE_ENABLE : OUT STD_LOGIC;
	SAMPLE_RAM_WRITE_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	SAMPLE_RAM_READ_DATA : IN STD_LOGIC_VECTOR(7 downto 0)
);
END pokeymax_atari;

ARCHITECTURE vhdl OF pokeymax_atari IS
	-- These are PokeyMAX's own defaults, but outputs 3 and 4 (used here) at 1/2 instead of 1/4
	constant default_settings : std_logic_vector(63 downto 0) := x"1F003F2204BC5031";

	-- 0: PokeyMAX has only its first 16 addresses
	constant fancy : std_logic := to_sl(pokeys>1 or enable_covox=1 or enable_sid=1 or enable_psg=1 or enable_sample=1 or enable_amy=1);

	-- bus registers
	signal request_reg : std_logic;
	signal request_next : std_logic;
	signal addr_reg : std_logic_vector(7 downto 0);
	signal addr_next : std_logic_vector(7 downto 0);
	signal write_n_reg : std_logic;
	signal write_n_next : std_logic;
	signal write_data_reg : std_logic_vector(7 downto 0);
	signal write_data_next : std_logic_vector(7 downto 0);

	signal ack_reg : std_logic;
	signal ack_next : std_logic;
	signal data_out_reg : std_logic_vector(7 downto 0);
	signal data_out_next : std_logic_vector(7 downto 0);
	signal cache_data_out_reg : std_logic_vector(7 downto 0);
	signal cache_data_out_next : std_logic_vector(7 downto 0);

	signal enable_cycle_half : std_logic;
	signal enable_double_cycle : std_logic;

	signal plain : std_logic;                             -- just POKEYs
	signal mono : std_logic;
	signal fancy_on : std_logic;
	signal restricted : std_logic_vector(5 downto 0);
	signal settings_wanted : std_logic_vector(63 downto 0);
	signal settings_mode : std_logic_vector(63 downto 0);
	signal settings_used : std_logic_vector(63 downto 0);
	signal flash_request : std_logic;
	signal flash_ready : std_logic;
	signal flash_addr : std_logic_vector(15 downto 0);
	signal flash_cfg : std_logic;
	signal flash_write_n : std_logic;
	signal flash_write : std_logic;
	signal table_data : std_logic_vector(31 downto 0);

	signal config_request : std_logic;
	signal config_ready : std_logic;
	signal config_addr : std_logic_vector(0 downto 0);
	signal adpcm_step_request : std_logic;
	signal adpcm_step_ready : std_logic;
	signal adpcm_step_addr : std_logic_vector(6 downto 0);
	signal sid_rom_request : std_logic_vector(1 downto 0);
	signal sid_rom_ready : std_logic_vector(1 downto 0);
	signal sid_rom_addr1 : std_logic_vector(16 downto 0);
	signal sid_rom_addr2 : std_logic_vector(16 downto 0);
	signal psg_profile_request : std_logic;
	signal psg_profile_ready : std_logic;
	signal psg_profile_addr : std_logic_vector(6 downto 0);

	signal amy_rom_request : std_logic;
	signal amy_rom_ready : std_logic;
	signal amy_rom_addr : std_logic_vector(16 downto 0);

	signal sio_rxd_sync : std_logic;
	signal sio_data_volume : std_logic_vector(1 downto 0);
	signal sio_data_audio : unsigned(15 downto 0);
	signal sio_audio_wide : unsigned(15 downto 0);
	signal audio : SIGNED_AUDIO_TYPE(3 downto 0);

	signal pokey_write : std_logic_vector(3 downto 0);
	signal pokey_addr : std_logic_vector(3 downto 0);
	signal pokey_write_data : std_logic_vector(7 downto 0);
	signal cache_pokey1_do : std_logic_vector(7 downto 0);
	signal cache_pokey2_do : std_logic_vector(7 downto 0);
BEGIN
	assert enable_sid=0 or cycle_length=32 report "pokeymax_atari: the filter tables of PokeyMAX's SID are for 32 clocks per cycle" severity warning;
	assert enable_amy=0 or cycle_length=32 report "pokeymax_atari: AMY needs cycle_length 32" severity failure;

	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			request_reg <= '0';
			addr_reg <= (others=>'0');
			write_n_reg <= '1';
			write_data_reg <= (others=>'0');
			ack_reg <= '0';
			data_out_reg <= (others=>'0');
			cache_data_out_reg <= (others=>'0');
		elsif (CLK'event and CLK='1') then
			request_reg <= request_next;
			addr_reg <= addr_next;
			write_n_reg <= write_n_next;
			write_data_reg <= write_data_next;
			ack_reg <= ack_next;
			data_out_reg <= data_out_next;
			cache_data_out_reg <= cache_data_out_next;
		end if;
	end process;

	-- next state: ack_next, data_out_next are PokeyMAX's outputs
	request_next <= REQUEST;
	addr_next <= ADDR;
	write_n_next <= WRITE_N;
	write_data_next <= DATA_IN;
	cache_data_out_next <= cache_pokey2_do when addr_reg(4)='1' and mono='0' else cache_pokey1_do;

	half_cycle : entity work.delay_line
	GENERIC MAP
	(
		COUNT => cycle_length/2
	)
	PORT MAP
	(
		CLK => CLK,
		SYNC_RESET => '0',
		DATA_IN => ENABLE_CYCLE,
		ENABLE => '1',
		RESET_N => RESET_N,
		DATA_OUT => enable_cycle_half
	);
	enable_double_cycle <= ENABLE_CYCLE or enable_cycle_half;

	-- just POKEYs: no config, and the settings leave only the second POKEY
	plain <= MODE(0) or MODE(1);
	mono <= MODE(1);
	fancy_on <= fancy and not(mono);

	settings_wanted <= default_settings when SETTINGS=x"0000000000000000" else SETTINGS;

	-- just POKEYs: the user can't get at the settings then
	settings_mode <= default_settings when plain='1' else settings_wanted;

	with MODE select restricted <=
		settings_mode(45 downto 40) when "00",
		"000001" when "01",
		"000000" when others;

	-- with the machine's own PAL (word 0, bit 5) and the RESTRICT of MODE (word 1, bits 13-8)
	settings_used <= settings_mode(63 downto 46) & restricted & settings_mode(39 downto 6) & PAL & settings_mode(4 downto 0);

	-- a write to one of the two words. The rest of the flash isn't there
	flash_write <= flash_ready and not(flash_write_n) and not(flash_cfg);
	SETTINGS_WRITE(0) <= flash_write and to_sl(flash_addr=x"0000");
	SETTINGS_WRITE(1) <= flash_write and to_sl(flash_addr=x"0001");

	-- the noise of the data line, as loud as on PokeyMAX's own boards (sio_audio.vhdl there)
	sio_rxd_synchronizer : entity work.synchronizer
	PORT MAP
	(
		CLK => CLK,
		RAW => SIO_RXD,
		SYNC => sio_rxd_sync
	);

	with sio_data_volume select sio_data_audio <=
		(10 => sio_rxd_sync, others => '0') when "01",
		(11 => sio_rxd_sync, others => '0') when "10",
		(12 => sio_rxd_sync, others => '0') when "11",
		(others => '0') when others;

	-- SIO_AUDIO is as loud as one POKEY channel
	sio_audio_wide <= ("00" & unsigned(SIO_AUDIO) & "000000") + sio_data_audio;

	tables : entity work.pokeymax_tables
	GENERIC MAP
	(
		enable_sid => enable_sid,
		enable_amy => enable_amy,
		tables_in_ram => save_logic
	)
	PORT MAP
	(
		CLK => CLK,
		RESET_N => RESET_N,

		SETTINGS => settings_used,
		CPU_SETTINGS => settings_wanted,

		CONFIG_REQUEST => config_request,
		CONFIG_READY => config_ready,
		CONFIG_ADDR => config_addr,

		CPU_REQUEST => flash_request,
		CPU_READY => flash_ready,
		CPU_ADDR => flash_addr,
		CPU_CFG => flash_cfg,

		ADPCM_STEP_REQUEST => adpcm_step_request,
		ADPCM_STEP_READY => adpcm_step_ready,
		ADPCM_STEP_ADDR => adpcm_step_addr,

		PSG_PROFILE_REQUEST => psg_profile_request,
		PSG_PROFILE_READY => psg_profile_ready,
		PSG_PROFILE_ADDR => psg_profile_addr,

		AMY_ROM_REQUEST => amy_rom_request,
		AMY_ROM_READY => amy_rom_ready,
		AMY_ROM_ADDR => amy_rom_addr(10 downto 0),

		SID_ROM_REQUEST => sid_rom_request,
		SID_ROM_READY => sid_rom_ready,
		SID_ROM_ADDR1 => sid_rom_addr1,
		SID_ROM_ADDR2 => sid_rom_addr2,

		DATA_OUT => table_data
	);

	core : entity work.pokeymax_core
	GENERIC MAP
	(
		pokeys => pokeys,
		enable_amy => enable_amy,
		enable_sid => enable_sid,
		sid_mono => sid_mono,
		sid_wave_logic => 2, -- the small formula
		enable_psg => enable_psg,
		enable_covox => enable_covox,
		enable_sample => enable_sample,
		enable_flash => 0,
		enable_settings => 1,
		enable_settings_store => settings_store,
		enable_adc => 0,
		enable_routing => enable_routing,
		enable_copper => enable_copper,
		enable_sio_fifo => enable_sio_fifo,
		enable_iox => 0,
		page2_wired => 1,
		sample_ram_size => 65536,
		sample_ram_slow => 1,
		sample_ram_fast_bits => sample_ram_fast_bits,
		version => POKEYMAX_VERSION & board
	)
	PORT MAP
	(
		CLK => CLK,
		RESET_N => RESET_N,

		ENABLE_CYCLE => ENABLE_CYCLE,
		ENABLE_DOUBLE_CYCLE => enable_double_cycle,

		FANCY_ENABLE => fancy_on,
		CONFIG_ALLOW => not(plain),
		SIO_FIFO_ALLOW => SIO_FIFO_SWITCH,

		CPU_REQUEST => request_reg,
		CPU_ADDR => addr_reg,
		CPU_WRITE_DATA => write_data_reg,
		CPU_WRITE_N => write_n_reg,
		CPU_ACK => ack_next,
		DATA_OUT => data_out_next,
		DRIVE_DATA_OUT => open,

		IRQ_N => IRQ_N,

		SIO_RXD => SIO_RXD,
		SIO_TXD => SIO_TXD,
		SIO_CLOCKIN_IN => SIO_CLOCKIN_IN,
		SIO_CLOCKIN_OUT => SIO_CLOCKIN_OUT,
		SIO_CLOCKIN_OE => SIO_CLOCKIN_OE,
		SIO_CLOCKOUT => SIO_CLOCKOUT,

		KEYBOARD_SCAN => KEYBOARD_SCAN,
		KEYBOARD_SCAN_UPDATE => open,
		KEYBOARD_SCAN_ENABLE => '1',
		KEYBOARD_RESPONSE => KEYBOARD_RESPONSE,

		POT_IN => POT_IN,
		POT_RESET => POT_RESET,

		GTIA_AUDIO => GTIA_SOUND,
		SIO_AUDIO => sio_audio_wide,
		ADC_VOLUME => open,
		SIO_DATA_VOLUME => sio_data_volume,

		AUDIO_OUT => audio,
		CHANNEL_EN => open,

		SAMPLE_RAM_ADDRESS => SAMPLE_RAM_ADDR,
		SAMPLE_RAM_WRITE_ENABLE => SAMPLE_RAM_WRITE_ENABLE,
		SAMPLE_RAM_WRITE_DATA => SAMPLE_RAM_WRITE_DATA,
		SAMPLE_RAM_READ_DATA => SAMPLE_RAM_READ_DATA,
		SAMPLE_RAM_BUSY => '0',
		SAMPLE_RAM_REQUEST => SAMPLE_RAM_REQUEST,
		SAMPLE_RAM_URGENT => SAMPLE_RAM_URGENT,
		SAMPLE_RAM_READY => SAMPLE_RAM_READY,

		POKEY_WRITE => pokey_write,
		POKEY_ADDR => pokey_addr,
		POKEY_WRITE_DATA => pokey_write_data,

		CPU_FLASH_REQUEST => flash_request,
		CPU_FLASH_COMPLETE => flash_ready,
		CPU_FLASH_ADDR => flash_addr,
		CPU_FLASH_CFG => flash_cfg,
		CPU_FLASH_DATA => SETTINGS_WRITE_DATA,
		CPU_FLASH_WRITE_N => flash_write_n,

		CONFIG_FLASH_REQUEST => config_request,
		CONFIG_FLASH_COMPLETE => config_ready,
		CONFIG_FLASH_ADDR => config_addr,

		ADPCM_STEP_REQUEST => adpcm_step_request,
		ADPCM_STEP_READY => adpcm_step_ready,
		ADPCM_STEP_ADDR => adpcm_step_addr,

		SID_ROM_REQUEST => sid_rom_request,
		SID_ROM_READY => sid_rom_ready,
		SID_ROM_ADDR1 => sid_rom_addr1,
		SID_ROM_ADDR2 => sid_rom_addr2,

		PSG_PROFILE_REQUEST => psg_profile_request,
		PSG_PROFILE_READY => psg_profile_ready,
		PSG_PROFILE_ADDR => psg_profile_addr,

		POKEY_PROFILE_REQUEST => open,
		POKEY_PROFILE_READY => '0',
		POKEY_PROFILE_ADDR => open,

		AMY_ROM_REQUEST => amy_rom_request,
		AMY_ROM_READY => amy_rom_ready,
		AMY_ROM_ADDR => amy_rom_addr,

		FLASH_DO => table_data
	);

	-- POKEY 1 and 2's registers are write only: the freezer reads them here
	pokey1_mirror : entity work.reg_file
	GENERIC MAP(BYTES => 16, WIDTH => 4, SAVE_LOGIC => save_logic)
	PORT MAP
	(
		CLK => CLK,
		ADDR => pokey_addr,
		DATA_IN => pokey_write_data,
		WR_EN => pokey_write(0),
		DATA_OUT => cache_pokey1_do
	);

	pokey2_mirror_on : if pokeys>1 generate
		pokey2_mirror : entity work.reg_file
		GENERIC MAP(BYTES => 16, WIDTH => 4, SAVE_LOGIC => save_logic)
		PORT MAP
		(
			CLK => CLK,
			ADDR => pokey_addr,
			DATA_IN => pokey_write_data,
			WR_EN => pokey_write(1),
			DATA_OUT => cache_pokey2_do
		);
	end generate pokey2_mirror_on;

	pokey2_mirror_off : if pokeys=1 generate
		cache_pokey2_do <= cache_pokey1_do;
	end generate pokey2_mirror_off;

	-- output
	ACK <= ack_reg;
	DATA_OUT <= data_out_reg;
	CACHE_DATA_OUT <= cache_data_out_reg;

	-- 2 and 3 are the outputs with everything in them, also GTIA and SIO.
	-- Low pass, as HDMI, I2S and S/PDIF take only 48000 samples per second of them
	filter_left : entity work.simple_low_pass_filter
	PORT MAP
	(
		CLK => CLK,
		AUDIO_IN => std_logic_vector(audio(2)),
		SAMPLE_IN => ENABLE_CYCLE,
		AUDIO_OUT => AUDIO_L
	);

	filter_right : entity work.simple_low_pass_filter
	PORT MAP
	(
		CLK => CLK,
		AUDIO_IN => std_logic_vector(audio(3)),
		SAMPLE_IN => ENABLE_CYCLE,
		AUDIO_OUT => AUDIO_R
	);
END vhdl;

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

-- The two SIDs, and the filter distortion and combined wave logic they share
ENTITY SID_pair IS
GENERIC
(
	wave_base : integer := 42496; --to_integer(unsigned(x"a600"));
	mono : integer := 0;          -- 1: just the first SID, on both outputs
	paddles : integer := 1;       -- 0: no paddles on POT_X/POT_Y
	wave_logic : integer := 0;    -- combined waves from: 0=the wave tables in flash, 1=logic, 2=a formula (small, not exact)
	wave_formula_bits : integer := 1 -- for the formula, bits per clock: 1 or 2
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;
	ENABLE : IN STD_LOGIC; --1MHz

	-- registers
	ADDR : IN STD_LOGIC_VECTOR(4 downto 0);
	WRITE_ENABLE : IN STD_LOGIC_VECTOR(1 downto 0);
	READ_ENABLE : IN STD_LOGIC_VECTOR(1 downto 0);
	DI : IN STD_LOGIC_VECTOR(7 downto 0);
	DO : OUT DO_TYPE(1 downto 0);
	DRIVE_DO : OUT STD_LOGIC_VECTOR(1 downto 0);

	-- paddles, both SIDs read the same ones
	POT_X : IN STD_LOGIC;
	POT_Y : IN STD_LOGIC;
	POT_RESET : OUT STD_LOGIC;

	-- settings
	SIDTYPE : IN STD_LOGIC_VECTOR(1 downto 0);            -- 0=8580 filter, 1=6581 filter
	EXT1 : IN STD_LOGIC_VECTOR(1 downto 0);               -- 00=GND,01=digifix,10=ADC
	EXT2 : IN STD_LOGIC_VECTOR(1 downto 0);
	EXT_ADC : IN UNSIGNED_AUDIO_TYPE(1 downto 0);

	-- filter tables in flash, and the wave tables if wave_logic=0
	ROM_ADDR1 : OUT STD_LOGIC_VECTOR(16 downto 0);
	ROM_ADDR2 : OUT STD_LOGIC_VECTOR(16 downto 0);
	ROM_REQUEST : OUT STD_LOGIC_VECTOR(1 downto 0);
	ROM_READY : IN STD_LOGIC_VECTOR(1 downto 0);
	ROM_DATA : IN STD_LOGIC_VECTOR(31 downto 0);

	AUDIO_OUT : OUT SIGNED_AUDIO_TYPE(1 downto 0)
);
END SID_pair;

ARCHITECTURE vhdl OF SID_pair IS
	type FILTER_STATE_TYPE is array(1 downto 0) of signed(17 downto 8);
	type F_TYPE is array(1 downto 0) of std_logic_vector(12 downto 0);
	type F_DISTORTED_TYPE is array(1 downto 0) of unsigned(12 downto 0);
	type EXT_TYPE is array(1 downto 0) of std_logic_vector(1 downto 0);
	type ROM_ADDR_TYPE is array(1 downto 0) of std_logic_vector(16 downto 0);
	type WAVE_OSC_TYPE is array(1 downto 0) of std_logic_vector(11 downto 0);
	type WAVE_SELECT_TYPE is array(1 downto 0) of std_logic_vector(2 downto 0);

	signal filter_bp : FILTER_STATE_TYPE;
	signal filter_hp : FILTER_STATE_TYPE;
	signal f_raw : F_TYPE;
	signal f_bp : F_DISTORTED_TYPE;
	signal f_hp : F_DISTORTED_TYPE;

	signal ext : EXT_TYPE;
	signal rom_addr : ROM_ADDR_TYPE;
	signal pot_resets : std_logic_vector(1 downto 0);
	signal audio : SIGNED_AUDIO_TYPE(1 downto 0);

	signal wave_request : std_logic_vector(1 downto 0);
	signal wave_osc : WAVE_OSC_TYPE;
	signal wave_select : WAVE_SELECT_TYPE;
	signal wave_ready : std_logic_vector(1 downto 0);
	signal wave_data : std_logic_vector(7 downto 0);

	-- components, so that projects don't need the files that they don't use
	component SID_wave_logic_mux IS
	PORT
	(
		CLK : IN STD_LOGIC;
		RESET_N : IN STD_LOGIC;

		SIDTYPE : IN STD_LOGIC_VECTOR(1 downto 0);
		REQUEST : IN STD_LOGIC_VECTOR(1 downto 0);
		OSC1 : IN STD_LOGIC_VECTOR(11 downto 0);
		OSC2 : IN STD_LOGIC_VECTOR(11 downto 0);
		WAVESELECT1 : IN STD_LOGIC_VECTOR(2 downto 0);
		WAVESELECT2 : IN STD_LOGIC_VECTOR(2 downto 0);

		READY : OUT STD_LOGIC_VECTOR(1 downto 0);
		WAVE : OUT STD_LOGIC_VECTOR(7 downto 0)
	);
	END component;

	component SID_wave_formula_mux IS
	GENERIC
	(
		bits : integer := 1
	);
	PORT
	(
		CLK : IN STD_LOGIC;
		RESET_N : IN STD_LOGIC;

		SIDTYPE : IN STD_LOGIC_VECTOR(1 downto 0);
		REQUEST : IN STD_LOGIC_VECTOR(1 downto 0);
		OSC1 : IN STD_LOGIC_VECTOR(11 downto 0);
		OSC2 : IN STD_LOGIC_VECTOR(11 downto 0);
		WAVESELECT1 : IN STD_LOGIC_VECTOR(2 downto 0);
		WAVESELECT2 : IN STD_LOGIC_VECTOR(2 downto 0);

		READY : OUT STD_LOGIC_VECTOR(1 downto 0);
		WAVE : OUT STD_LOGIC_VECTOR(7 downto 0)
	);
	END component;
BEGIN
	f_distortion_mux : entity work.SID_f_distortion_mux
	PORT MAP
	(
		clk => CLK,
		reset_n => RESET_N,
		state1 => filter_bp(0),
		state2 => filter_hp(0),
		state3 => filter_bp(1),
		state4 => filter_hp(1),
		SIDTYPE12 => SIDTYPE(0),
		SIDTYPE34 => SIDTYPE(1),
		f_raw12 => unsigned(f_raw(0)),
		f_raw34 => unsigned(f_raw(1)),
		f_distorted1 => f_bp(0),
		f_distorted2 => f_hp(0),
		f_distorted3 => f_bp(1),
		f_distorted4 => f_hp(1)
	);

	wave_logic_on : if wave_logic=1 generate
		wave_logic_mux : SID_wave_logic_mux
		PORT MAP
		(
			CLK => CLK,
			RESET_N => RESET_N,

			SIDTYPE => SIDTYPE,
			REQUEST => wave_request,
			OSC1 => wave_osc(0),
			OSC2 => wave_osc(1),
			WAVESELECT1 => wave_select(0),
			WAVESELECT2 => wave_select(1),

			READY => wave_ready,
			WAVE => wave_data
		);
	end generate wave_logic_on;

	wave_formula_on : if wave_logic=2 generate
		wave_formula_mux : SID_wave_formula_mux
		GENERIC MAP
		(
			bits => wave_formula_bits
		)
		PORT MAP
		(
			CLK => CLK,
			RESET_N => RESET_N,

			SIDTYPE => SIDTYPE,
			REQUEST => wave_request,
			OSC1 => wave_osc(0),
			OSC2 => wave_osc(1),
			WAVESELECT1 => wave_select(0),
			WAVESELECT2 => wave_select(1),

			READY => wave_ready,
			WAVE => wave_data
		);
	end generate wave_formula_on;

	wave_logic_off : if wave_logic=0 generate
		wave_ready <= (others=>'0');
		wave_data <= (others=>'0');
	end generate wave_logic_off;

	ext(0) <= EXT1;
	ext(1) <= EXT2;

	sids : for i in 0 to 1-mono generate
		sid : entity work.SID_top
		GENERIC MAP
		(
			wave_base => std_logic_vector(to_unsigned(wave_base,17)),
			paddles => paddles,
			wave_logic => wave_logic
		)
		PORT MAP
		(
			CLK => CLK,
			RESET_N => RESET_N,
			ENABLE => ENABLE,

			ADDR => ADDR,
			WRITE_ENABLE => WRITE_ENABLE(i),
			READ_ENABLE => READ_ENABLE(i),
			DI => DI,
			DO => DO(i),
			DRIVE_DO => DRIVE_DO(i),

			POT_X => POT_X,
			POT_Y => POT_Y,
			POT_RESET => pot_resets(i),

			AUDIO => audio(i),

			SIDTYPE => SIDTYPE(i),
			EXT => ext(i),
			EXT_ADC => EXT_ADC(i),

			rom_addr => rom_addr(i),
			rom_data => ROM_DATA,
			rom_request => ROM_REQUEST(i),
			rom_ready => ROM_READY(i),

			WAVE_REQUEST => wave_request(i),
			WAVE_OSC => wave_osc(i),
			WAVE_SELECT => wave_select(i),
			WAVE_READY => wave_ready(i),
			WAVE_DATA => wave_data,

			FILTER_BP_OUT => filter_bp(i),
			FILTER_HP_OUT => filter_hp(i),
			FILTER_F_OUT => f_raw(i),
			FILTER_F_BP => std_logic_vector(f_bp(i)),
			FILTER_F_HP => std_logic_vector(f_hp(i))
		);
	end generate sids;

	mono_on : if mono=1 generate
		audio(1) <= audio(0);
		DO(1) <= (others=>'0');
		DRIVE_DO(1) <= '0';
		pot_resets(1) <= '0';
		rom_addr(1) <= (others=>'0');
		ROM_REQUEST(1) <= '0';
		wave_request(1) <= '0';
		wave_osc(1) <= (others=>'0');
		wave_select(1) <= (others=>'0');
		filter_bp(1) <= (others=>'0');
		filter_hp(1) <= (others=>'0');
		f_raw(1) <= (others=>'0');
	end generate mono_on;

	-- output
	POT_RESET <= pot_resets(0);
	ROM_ADDR1 <= rom_addr(0);
	ROM_ADDR2 <= rom_addr(1);
	AUDIO_OUT <= audio;

END vhdl;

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

-- Two sid8580 (a8core/sid8580, Verilog) in the place of SID_pair, for systems without PokeyMAX's
-- SID tables. They always are 8580s: PokeyMAX's settings for the type and EXT IN do nothing.
ENTITY SID8580_pair IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;
	ENABLE : IN STD_LOGIC;                                -- 1MHz

	ADDR : IN STD_LOGIC_VECTOR(4 downto 0);
	WRITE_ENABLE : IN STD_LOGIC_VECTOR(1 downto 0);
	DI : IN STD_LOGIC_VECTOR(7 downto 0);
	DO : OUT DO_TYPE(1 downto 0);

	AUDIO_OUT : OUT UNSIGNED_AUDIO_TYPE(1 downto 0)       -- with DC
);
END SID8580_pair;

ARCHITECTURE vhdl OF SID8580_pair IS
	component sid8580 IS
	PORT
	(
		RESET : IN STD_LOGIC;
		CLK : IN STD_LOGIC;
		CE_1M : IN STD_LOGIC;

		WE : IN STD_LOGIC;
		ADDR : IN STD_LOGIC_VECTOR(4 downto 0);
		DATA_IN : IN STD_LOGIC_VECTOR(7 downto 0);
		DATA_OUT : OUT STD_LOGIC_VECTOR(7 downto 0);

		POT_X : IN STD_LOGIC_VECTOR(7 downto 0);
		POT_Y : IN STD_LOGIC_VECTOR(7 downto 0);

		EXTFILTER_EN : IN STD_LOGIC;
		AUDIO_DATA : OUT STD_LOGIC_VECTOR(17 downto 0)
	);
	END component;

	type SID8580_AUDIO is array(1 downto 0) of std_logic_vector(17 downto 0);
	signal audio : SID8580_AUDIO;
	signal reset : std_logic;
BEGIN
	reset <= not(RESET_N);

	sids : for i in 0 to 1 generate
		sid : sid8580
		PORT MAP
		(
			RESET => reset,
			CLK => CLK,
			CE_1M => ENABLE,

			WE => WRITE_ENABLE(i),
			ADDR => ADDR,
			DATA_IN => DI,
			DATA_OUT => DO(i),

			POT_X => (others=>'0'),
			POT_Y => (others=>'0'),

			EXTFILTER_EN => '0',
			AUDIO_DATA => audio(i)
		);

		AUDIO_OUT(i) <= unsigned(audio(i)(17 downto 2));
	end generate sids;
END vhdl;

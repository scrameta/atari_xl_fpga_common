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

ENTITY SID_amplitudeModulator IS
PORT 
( 
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	SIDTYPE : IN STD_LOGIC;    -- 1=6581

	WAVE_A : IN STD_LOGIC_VECTOR(11 downto 0);
	ENVELOPE_A : IN STD_LOGIC_VECTOR(7 downto 0);
	WAVE_B : IN STD_LOGIC_VECTOR(11 downto 0);
	ENVELOPE_B : IN STD_LOGIC_VECTOR(7 downto 0);
	WAVE_C : IN STD_LOGIC_VECTOR(11 downto 0);
	ENVELOPE_C : IN STD_LOGIC_VECTOR(7 downto 0);
	CHANNEL_D : IN SIGNED(15 downto 0);

	CHANNEL_MUX_SEL : IN STD_LOGIC_VECTOR(2 downto 0);
	
	-- a clock after CHANNEL_MUX_SEL
	MODULATED : OUT SIGNED(15 downto 0)
);
END SID_amplitudeModulator;

ARCHITECTURE vhdl OF SID_amplitudeModulator IS
	signal WAVE : STD_LOGIC_VECTOR(11 downto 0);
	signal ENVELOPE : STD_LOGIC_VECTOR(7 downto 0);
	signal CHANNEL_ABC : SIGNED(15 downto 0);

	signal wave_reg : unsigned(11 downto 0);
	signal wave_next : unsigned(11 downto 0);
	signal envelope_reg : unsigned(7 downto 0);
	signal envelope_next : unsigned(7 downto 0);
	signal mux_sel_reg : std_logic_vector(2 downto 0);

	-- The 6581's DACs are uneven: R/2R ladders with 2R/R about 2.2, and no resistor at the end.
	-- Most of that is in the top bits, so this is the average error for each value of the top 4 bits,
	-- with the full scale kept. What is left is 1/3 (envelope) and 1/4 (wave) of it.
	-- The first of the envelope is really 1, but then a voice that has ended isn't silent.
	-- The 8580's are even. To leave this out: wave_next <= unsigned(wave), envelope_next <= unsigned(envelope)
	-- The 2.2 is from reSIDfp's Dac.cpp, to fit the output. The decap has the missing resistor but makes it 2.02,
	-- nearly even. To measure a real one: investigation/envdac/README.md
	-- ref(decap):https://github.com/libsidplayfp/SID_schematics/wiki/6581-DACs
	type wave_dac_type is array(0 to 15) of integer range -64 to 63;
	constant wave_dac : wave_dac_type := (17,34,33,49,16,32,32,48,-48,-32,-32,-16,-49,-33,-34,-17);
	type envelope_dac_type is array(0 to 15) of integer range -4 to 3;
	constant envelope_dac : envelope_dac_type := (0,2,2,3,1,2,2,3,-3,-2,-2,-1,-3,-2,-2,-1);
BEGIN
	-- register
	process(clk, reset_n)
	begin
		if (reset_n = '0') then
			wave_reg <= (others=>'0');
			envelope_reg <= (others=>'0');
			mux_sel_reg <= (others=>'0');
		elsif (clk'event and clk='1') then
			wave_reg <= wave_next;
			envelope_reg <= envelope_next;
			mux_sel_reg <= channel_mux_sel;
		end if;
	end process;

	-- next state: choose the voice
	process(wave_a,envelope_a,wave_b,envelope_b,wave_c,envelope_c,channel_mux_sel)
	begin
		case channel_mux_sel(1 downto 0) is
		when "10" =>
			wave <= wave_b;
			envelope <= envelope_b;
		when "11" =>
			wave <= wave_c;
			envelope <= envelope_c;
		when others =>
			wave <= wave_a;
			envelope <= envelope_a;
		end case;
	end process;

	-- next state: the DACs
	process(wave,envelope,sidtype)
		variable wave_error : signed(6 downto 0);
		variable envelope_error : signed(2 downto 0);
	begin
		wave_error := (others=>'0');
		envelope_error := (others=>'0');
		if (sidtype='1') then
			wave_error := to_signed(wave_dac(to_integer(unsigned(wave(11 downto 8)))),7);
			envelope_error := to_signed(envelope_dac(to_integer(unsigned(envelope(7 downto 4)))),3);
		end if;
		-- never past either end
		wave_next <= unsigned(wave) + unsigned(resize(wave_error,12));
		envelope_next <= unsigned(envelope) + unsigned(resize(envelope_error,8));
	end process;

	process(wave_reg,envelope_reg)
		variable multres : signed(26 downto 0);
	begin
		multres := signed("0"&envelope_reg)*(signed(resize(wave_reg,18))-2048);
		channel_abc <= multres(19 downto 4);
	end process;

	-- output
	process(mux_sel_reg,channel_abc,channel_d)
	begin
		case mux_sel_reg is
		when "001"|"010"|"011" =>
			modulated <= channel_abc;
		when "100" =>
			modulated <= channel_d;
		when others =>
			modulated <= (others=>'0');
		end case;
	end process;

END vhdl;

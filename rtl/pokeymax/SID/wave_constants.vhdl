---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
--
-- The constants of SID_wave_formula for each chip and combined wave, fitted to kevtris' captures.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.numeric_std.all;

ENTITY SID_wave_constants IS
PORT
(
	SIDTYPE : IN STD_LOGIC;                            -- 0=8580, 1=6581
	WAVESELECT : IN STD_LOGIC_VECTOR(2 downto 0);      -- pulse, sawtooth, triangle

	FADE : OUT STD_LOGIC_VECTOR(1 downto 0);
	BELOW_NEAREST : OUT STD_LOGIC;
	ABOVE_NEAREST : OUT STD_LOGIC;
	LIMIT_FALLS : OUT STD_LOGIC;
	LIMIT : OUT STD_LOGIC_VECTOR(5 downto 0)
);
END SID_wave_constants;

ARCHITECTURE vhdl OF SID_wave_constants IS
	signal constants : std_logic_vector(10 downto 0);  -- limit, falls, above, below, fade

	function pack(l : integer; falls, above, below : std_logic; f : std_logic_vector(1 downto 0)) return std_logic_vector is
	begin
		return std_logic_vector(to_unsigned(l,6)) & falls & above & below & f;
	end pack;
BEGIN
	process(SIDTYPE, WAVESELECT)
		variable which : std_logic_vector(3 downto 0);
	begin
		which := SIDTYPE & WAVESELECT;
		case which is
		when "0011" => constants <= pack(13, '1', '0', '1', "00");    -- 8580 sawtooth+triangle
		when "0101" => constants <= pack(36, '1', '0', '0', "01");    -- 8580 pulse+triangle
		when "0110" => constants <= pack(34, '1', '0', '0', "01");    -- 8580 pulse+sawtooth
		when "0111" => constants <= pack(1,  '0', '0', '1', "00");    -- 8580 all three
		when "1011" => constants <= pack(4,  '0', '1', '1', "00");    -- 6581 sawtooth+triangle
		when "1101" => constants <= pack(41, '0', '0', '0', "10");    -- 6581 pulse+triangle
		when "1110" => constants <= pack(53, '0', '0', '0', "11");    -- 6581 pulse+sawtooth
		when others => constants <= pack(23, '0', '0', '0', "10");    -- 6581 all three
		end case;
	end process;

	FADE <= constants(1 downto 0);
	BELOW_NEAREST <= constants(2);
	ABOVE_NEAREST <= constants(3);
	LIMIT_FALLS <= constants(4);
	LIMIT <= constants(10 downto 5);
END vhdl;

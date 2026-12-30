---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------

LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- PokeyMAX's settings, for a board that has no flash for them: the two words that config_regs loads at each
-- reset of the Atari. Two write them:
-- * pokeycfg (Store), through PokeyMAX's flash registers
-- * the board's firmware, which also reads them to save them with its profile
--
-- To the Atari it is PokeyMAX's flash with only words 0 and 1 in it. All other words read $FFFFFFFF, the control
-- area reads 0 (never busy), and erasing or writing those does nothing. CAPABILITY2 bit 5 tells software so.
--
-- 0 is PokeyMAX's defaults, see pokeymax_atari. So RESET_N must not be the Atari's reset, or what pokeycfg
-- stored would be gone just when it is to be used.
ENTITY pokeymax_settings_store IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;                               -- of the board

	-- from atari800core, a bit per word
	ATARI_WRITE : IN STD_LOGIC_VECTOR(1 downto 0);
	ATARI_WRITE_DATA : IN STD_LOGIC_VECTOR(31 downto 0);

	-- from the firmware, a bit per 16 bits. It wins, but it has the Atari paused anyway
	HOST_WRITE : IN STD_LOGIC_VECTOR(3 downto 0);
	HOST_WRITE_DATA : IN STD_LOGIC_VECTOR(63 downto 0);

	SETTINGS : OUT STD_LOGIC_VECTOR(63 downto 0)
);
END pokeymax_settings_store;

ARCHITECTURE vhdl OF pokeymax_settings_store IS
	signal settings_reg : std_logic_vector(63 downto 0);
	signal settings_next : std_logic_vector(63 downto 0);
BEGIN
	-- register
	process(clk,reset_n)
	begin
		if (reset_n='0') then
			settings_reg <= (others=>'0');
		elsif (clk'event and clk='1') then
			settings_reg <= settings_next;
		end if;
	end process;

	-- next state
	halves : for i in 0 to 3 generate
		settings_next(16*i+15 downto 16*i) <=
			HOST_WRITE_DATA(16*i+15 downto 16*i) when HOST_WRITE(i)='1' else
			ATARI_WRITE_DATA(16*(i mod 2)+15 downto 16*(i mod 2)) when ATARI_WRITE(i/2)='1' else
			settings_reg(16*i+15 downto 16*i);
	end generate halves;

	-- output
	SETTINGS <= settings_reg;
END vhdl;

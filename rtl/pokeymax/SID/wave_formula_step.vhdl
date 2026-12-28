---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
--
-- One bit of SID_wave_formula, which has the formula. No clock.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.numeric_std.all;

ENTITY SID_wave_formula_step IS
PORT
(
	SOURCE : IN STD_LOGIC_VECTOR(4 downto 0);          -- bit 0: this one, the others are above it
	BELOW : IN UNSIGNED(5 downto 0);                   -- pull from below
	LIMIT : IN SIGNED(8 downto 0);                     -- less 16 for each 0 from here up

	FADE : IN STD_LOGIC_VECTOR(1 downto 0);
	BELOW_NEAREST : IN STD_LOGIC;
	ABOVE_NEAREST : IN STD_LOGIC;
	LIMIT_FALLS : IN STD_LOGIC;

	BELOW_NEXT : OUT UNSIGNED(5 downto 0);
	LIMIT_NEXT : OUT SIGNED(8 downto 0);
	WAVE : OUT STD_LOGIC
);
END SID_wave_formula_step;

ARCHITECTURE vhdl OF SID_wave_formula_step IS
	signal nearest_above : unsigned(3 downto 0);
BEGIN
	-- pull from below, for the bit above
	process(SOURCE, BELOW, FADE, BELOW_NEAREST)
		variable x : unsigned(5 downto 0);
	begin
		x := BELOW;
		if (SOURCE(0)='0') then
			if (BELOW_NEAREST='1') then
				x := to_unsigned(16,6);
			elsif (BELOW(5 downto 4)="11") then
				x := (others=>'1');
			else
				x(5 downto 4) := BELOW(5 downto 4)+1;
			end if;
		end if;

		case FADE is
		when "00" =>
			BELOW_NEXT <= ('0' & x(5 downto 1)) + ("000" & x(5 downto 3));
		when "01" =>
			BELOW_NEXT <= x - ("00" & x(5 downto 2));
		when "10" =>
			BELOW_NEXT <= x - ("000" & x(5 downto 3));
		when others =>
			BELOW_NEXT <= x - ("0000" & x(5 downto 4));
		end case;
	end process;

	process(SOURCE, ABOVE_NEAREST)
	begin
		nearest_above <= (others=>'0');
		if (ABOVE_NEAREST='1') then
			if (SOURCE(1)='0') then
				nearest_above <= "1000";
			elsif (SOURCE(2)='0') then
				nearest_above <= "0100";
			elsif (SOURCE(3)='0') then
				nearest_above <= "0010";
			elsif (SOURCE(4)='0') then
				nearest_above <= "0001";
			end if;
		end if;
	end process;

	-- the limit for the bit above
	process(SOURCE, LIMIT, LIMIT_FALLS, ABOVE_NEAREST)
		variable change : signed(8 downto 0);
	begin
		change := (others=>LIMIT_FALLS);                   -- -1
		if (SOURCE(0)='0' and ABOVE_NEAREST='0') then
			change(8 downto 4) := "0000" & not(LIMIT_FALLS);  -- 16 more: 15 or 16
		end if;
		LIMIT_NEXT <= LIMIT + change;
	end process;

	WAVE <= '1' when SOURCE(0)='1' and signed(resize(BELOW,9)) + signed(resize(nearest_above,9)) <= LIMIT else '0';

END vhdl;

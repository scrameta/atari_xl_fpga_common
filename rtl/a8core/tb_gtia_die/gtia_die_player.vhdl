---------------------------------------------------------------------------
-- One player or missile of the GTIA's die. Simulation only, see gtia_die.vhdl.
-- Sheet 4 of Jorge Cwik's schematics. A missile is the same with two bits.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

entity gtia_die_player is
generic(bits : natural := 8);
port(
	F01, F02 : in std_logic;
	match : in std_logic;                           -- the horizontal counter equals HPOS
	size : in std_logic_vector(1 downto 0);
	graf : in std_logic_vector(bits-1 downto 0);
	pixel : out std_logic                           -- not nP0
);
end entity;

architecture die of gtia_die_player is
	signal match1, match2 : std_logic := '0';       -- one colour clock later
	signal load1, load : std_logic := '0';          -- two colour clocks later
	signal restart, restart1 : std_logic := '0';    -- holds the size counter at 0 until the load
	signal s, s1 : std_logic_vector(1 downto 0) := "00"; -- the size counter
	signal shift : std_logic;
	signal stage1, stage2 : std_logic_vector(bits-1 downto 0) := (others=>'0');
begin
	process(all) begin
		if F01='1' then
			match1 <= match;
			load1 <= match2;
			restart1 <= restart;
			s1 <= (s(1) xor s(0)) & not(s(0));
		end if;
		if F02='1' then
			match2 <= match1;
			load <= load1;
			s <= s1 and size and not(restart1 & restart1);
			stage2 <= stage1;
		end if;
		-- The shift clock: the bits move on, and the load goes over them, only when the counter is at 0
		if shift='1' then
			stage1(0) <= load and graf(0);
			for i in 1 to bits-1 loop
				stage1(i) <= stage2(i-1) or (load and graf(i));
			end loop;
		end if;
	end process;
	restart <= (match2 or restart) and not(load);
	shift <= not(F02 or s(0) or s(1));
	pixel <= stage2(bits-1);
end architecture;

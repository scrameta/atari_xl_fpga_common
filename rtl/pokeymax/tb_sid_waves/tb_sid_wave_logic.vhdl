---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
--
-- Every point of SID_wave_logic against the captured waves (what is in PokeyMAX's flash).
-- The logic leaves out what looks like noise in the captures: max_different points, on purpose.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_sid_wave_logic is
	generic
	(
		captured : string := "captured_waves.txt";
		max_different : integer := 38
	);
end tb_sid_wave_logic;

architecture test of tb_sid_wave_logic is
	type table_type is array(0 to 32767) of integer;
	type select_type is array(0 to 3) of std_logic_vector(2 downto 0);
	constant selects : select_type := ("011", "101", "110", "111");  -- order in the flash
	signal sidtype : std_logic := '0';
	signal waveselect : std_logic_vector(2 downto 0) := "011";
	signal osc : std_logic_vector(11 downto 0) := (others=>'0');
	signal wave : std_logic_vector(7 downto 0);
begin
	dut : entity work.SID_wave_logic
	port map(SIDTYPE=>sidtype, WAVESELECT=>waveselect, OSC=>osc, WAVE=>wave);

	process
		file f : text open read_mode is captured;
		variable l : line;
		variable t, o, v : integer;
		variable changes : table_type := (others=>-1);
		variable expected, got, different, total, sum : integer := 0;
	begin
		-- the file has table, oscillator, value for each change of the value
		while not(endfile(f)) loop
			readline(f, l);
			read(l, t);
			read(l, o);
			read(l, v);
			changes(t*4096+o) := v;
		end loop;

		for i in 0 to 7 loop
			different := 0;
			sum := 0;
			assert changes(i*4096)>=0 report "table missing" severity failure;
			for p in 0 to 4095 loop
				if (changes(i*4096+p)>=0) then
					expected := changes(i*4096+p);
				end if;
				sidtype <= '0';
				if (i>=4) then
					sidtype <= '1';
				end if;
				waveselect <= selects(i mod 4);
				osc <= std_logic_vector(to_unsigned(p, 12));
				wait for 10 ns;
				assert not(is_x(wave)) report "undefined output" severity failure;
				got := to_integer(unsigned(wave));
				if (got/=expected) then
					different := different+1;
					sum := sum+abs(got-expected);
				end if;
			end loop;
			total := total+different;
			report "table " & integer'image(i) & ": " & integer'image(different) & " of 4096 points differ, by "
				& integer'image(sum) & " in total";
		end loop;
		assert total<=max_different report "too many differ: " & integer'image(total) severity failure;
		report "PASSED: " & integer'image(total) & " of 32768 points differ";
		wait;
	end process;
end test;

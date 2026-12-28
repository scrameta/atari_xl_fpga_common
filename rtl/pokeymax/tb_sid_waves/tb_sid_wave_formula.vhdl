---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
--
-- Every point of SID_wave_formula, with SID_wave_constants, against the captured waves. The error is
-- the sum of the differences as a part of the sum of the captured wave: an output of 0 has 100%.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_sid_wave_formula is
	generic
	(
		captured : string := "captured_waves.txt";
		bits : integer := 1
	);
end tb_sid_wave_formula;

architecture test of tb_sid_wave_formula is
	type table_type is array(0 to 32767) of integer;
	type select_type is array(0 to 3) of std_logic_vector(2 downto 0);
	type permille_type is array(0 to 7) of integer;
	constant selects : select_type := ("011", "101", "110", "111");  -- order in the flash
	constant max_error : permille_type := (34, 68, 95, 150, 5, 65, 69, 250);
	signal clk : std_logic := '0';
	signal reset_n : std_logic := '0';
	signal finished : boolean := false;
	signal sidtype : std_logic := '0';
	signal waveselect : std_logic_vector(2 downto 0) := "011";
	signal osc : std_logic_vector(11 downto 0) := (others=>'0');
	signal fade : std_logic_vector(1 downto 0);
	signal below_nearest, above_nearest, limit_falls : std_logic;
	signal limit : std_logic_vector(5 downto 0);
	signal request : std_logic := '0';
	signal ready : std_logic;
	signal wave : std_logic_vector(7 downto 0);
begin
	clk <= not(clk) after 5 ns when not(finished) else '0';
	reset_n <= '1' after 22 ns;

	constants : entity work.SID_wave_constants
	port map(SIDTYPE=>sidtype, WAVESELECT=>waveselect, FADE=>fade, BELOW_NEAREST=>below_nearest,
		ABOVE_NEAREST=>above_nearest, LIMIT_FALLS=>limit_falls, LIMIT=>limit);

	dut : entity work.SID_wave_formula
	generic map(bits=>bits)
	port map(CLK=>clk, RESET_N=>reset_n, SIDTYPE=>sidtype, WAVESELECT=>waveselect, OSC=>osc,
		FADE=>fade, BELOW_NEAREST=>below_nearest, ABOVE_NEAREST=>above_nearest, LIMIT_FALLS=>limit_falls, LIMIT=>limit,
		REQUEST=>request, READY=>ready, WAVE=>wave);

	process
		file f : text open read_mode is captured;
		variable l : line;
		variable t, o, v : integer;
		variable changes : table_type := (others=>-1);
		variable expected, got, sum, total, clocks : integer := 0;
	begin
		-- the file has table, oscillator, value for each change of the value
		while not(endfile(f)) loop
			readline(f, l);
			read(l, t);
			read(l, o);
			read(l, v);
			changes(t*4096+o) := v;
		end loop;

		wait until rising_edge(clk) and reset_n='1';
		for i in 0 to 7 loop
			sum := 0;
			total := 0;
			assert changes(i*4096)>=0 report "table missing" severity failure;
			sidtype <= '0';
			if (i>=4) then
				sidtype <= '1';
			end if;
			waveselect <= selects(i mod 4);
			for p in 0 to 4095 loop
				if (changes(i*4096+p)>=0) then
					expected := changes(i*4096+p);
				end if;
				osc <= std_logic_vector(to_unsigned(p, 12));
				request <= '1';
				clocks := 0;
				loop
					wait until rising_edge(clk);
					exit when ready='1';
					clocks := clocks+1;
				end loop;
				assert clocks=12/bits+1 report "took " & integer'image(clocks) & " clocks" severity failure;
				assert not(is_x(wave)) report "undefined output" severity failure;
				got := to_integer(unsigned(wave));
				sum := sum+abs(got-expected);
				total := total+expected;
				if (p mod 3=0) then                          -- also requests that follow at once
					request <= '0';
					wait until rising_edge(clk);
				end if;
			end loop;
			request <= '0';
			wait until rising_edge(clk);
			report "table " & integer'image(i) & ": error " & integer'image(sum*1000/total) & " per mille of the wave";
			assert sum*1000/total<=max_error(i) report "too much" severity failure;
		end loop;
		report "PASSED, bits=" & integer'image(bits);
		finished <= true;
		wait;
	end process;
end test;

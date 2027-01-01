---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
--
-- The 6581's F for the two SIDs, from the one SID_f_distortion that they share: each filter state must
-- get the F of itself and of its own SID's cutoff. An 8580 must get its cutoff as it is.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_f_distortion_mux is
end tb_f_distortion_mux;

architecture test of tb_f_distortion_mux is
	type f_type is array(1 to 4) of unsigned(12 downto 0);
	type state_type is array(1 to 4) of signed(17 downto 8);
	signal clk, reset_n : std_logic := '0';
	signal state : state_type := (others=>(others=>'0'));
	signal sidtype : std_logic_vector(1 to 2) := "00";
	signal raw1, raw2 : unsigned(12 downto 0) := (others=>'0');
	signal f, direct : f_type;
begin
	dut : entity work.SID_f_distortion_mux
	port map(CLK=>clk, RESET_N=>reset_n, state1=>state(1), state2=>state(2), state3=>state(3), state4=>state(4),
		SIDTYPE12=>sidtype(1), SIDTYPE34=>sidtype(2), f_raw12=>raw1, f_raw34=>raw2,
		f_distorted1=>f(1), f_distorted2=>f(2), f_distorted3=>f(3), f_distorted4=>f(4));

	one_each : for i in 1 to 4 generate
		signal raw : unsigned(12 downto 0);
	begin
		raw <= raw1 when i<=2 else raw2;
		alone : entity work.SID_f_distortion
		port map(CLK=>clk, RESET_N=>reset_n, STATE=>state(i), F_RAW=>raw, F_DISTORTED=>direct(i));
	end generate;

	process
		variable s1 : positive := 1;
		variable s2 : positive := 2;
		impure function rand(n : positive) return natural is
			variable r : real;
		begin
			uniform(s1, s2, r);
			return integer(floor(r*real(n)));
		end function;
		variable expected : unsigned(12 downto 0);
	begin
		wait for 1 ns;
		reset_n <= '1';
		for n in 1 to 2000 loop
			raw1 <= to_unsigned(rand(4800),13);
			raw2 <= to_unsigned(rand(4800),13);
			sidtype <= std_logic_vector(to_unsigned(rand(4),2));
			for i in 1 to 4 loop state(i) <= to_signed(rand(1024)-512,10); end loop;
			for i in 1 to 8 loop
				clk <= '1';
				wait for 1 ns;
				clk <= '0';
				wait for 1 ns;
			end loop;
			for i in 1 to 4 loop
				expected := raw1 when i<=2 else raw2;
				if (sidtype((i+1)/2)='1') then
					expected := direct(i);
				end if;
				assert f(i)=expected report "F " & integer'image(i) & " is " & integer'image(to_integer(f(i))) & ", not " &
					integer'image(to_integer(expected)) severity failure;
			end loop;
		end loop;
		report "PASSED";
		wait;
	end process;
end test;

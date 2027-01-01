---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
--
-- The sum after the filter, for each choice of outputs: the 6581's low pass is at 3/4, all else is as it is.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_postFilterSum is
end tb_postFilterSum;

architecture test of tb_postFilterSum is
	signal clk, reset_n, sidtype : std_logic := '0';
	signal lp, bp, hp : signed(17 downto 0) := (others=>'0');
	signal direct, sound : signed(15 downto 0) := (others=>'0');
	signal sel : std_logic_vector(2 downto 0) := "000";
begin
	dut : entity work.SID_postFilterSum
	port map(CLK=>clk, RESET_N=>reset_n, SIDTYPE=>sidtype, DIRECT=>direct, FILTER_LP=>lp, FILTER_BP=>bp, FILTER_HP=>hp,
		FILTER_SEL=>sel, VOLUME=>x"f", CHANNEL_OUT=>sound);

	process
		variable s1 : positive := 1;
		variable s2 : positive := 2;
		impure function rand(n : positive) return integer is
			variable r : real;
		begin
			uniform(s1, s2, r);
			return integer(floor(r*real(2*n))) - n;
		end function;
		variable sum : real;
	begin
		wait for 1 ns;
		reset_n <= '1';
		for n in 0 to 4095 loop
			sel <= std_logic_vector(to_unsigned(n mod 8,3));
			sidtype <= to_unsigned(n,13)(3);
			lp <= to_signed(rand(12000),18);
			bp <= to_signed(rand(12000),18);
			hp <= to_signed(rand(12000),18);
			direct <= to_signed(rand(12000),16);
			for i in 1 to 12 loop
				clk <= '1';
				wait for 1 ns;
				clk <= '0';
				wait for 1 ns;
			end loop;
			sum := real(to_integer(direct));
			if (sel(0)='1') then
				if (sidtype='1') then
					sum := sum + 0.75*real(to_integer(lp));
				else
					sum := sum + real(to_integer(lp));
				end if;
			end if;
			if (sel(1)='1') then sum := sum + real(to_integer(bp)); end if;
			if (sel(2)='1') then sum := sum + real(to_integer(hp)); end if;
			sum := realmax(-32768.0, realmin(32767.0, sum*75.0/64.0)); -- volume 15
			assert abs(sum-real(to_integer(sound)))<3.0 report "is " & integer'image(to_integer(sound)) & ", not " &
				integer'image(integer(sum)) severity failure;
		end loop;
		report "PASSED";
		wait;
	end process;
end test;

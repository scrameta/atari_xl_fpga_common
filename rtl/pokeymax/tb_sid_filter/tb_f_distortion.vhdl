---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
--
-- The 6581's F against the state of the filter: it goes up with the state and with the cutoff, in small
-- steps, also where the state changes sign.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_f_distortion is
end tb_f_distortion;

architecture test of tb_f_distortion is
	signal clk, reset_n : std_logic := '0';
	signal state : signed(17 downto 8) := (others=>'0');
	signal f_raw, f : unsigned(12 downto 0) := (others=>'0');
begin
	dut : entity work.SID_f_distortion
	port map(CLK=>clk, RESET_N=>reset_n, STATE=>state, F_RAW=>f_raw, F_DISTORTED=>f);

	process
		type f_array is array(-512 to 511) of integer;
		variable before : f_array := (others=>0);      -- with the cutoff before
		variable last, now : integer;
	begin
		wait for 1 ns;
		reset_n <= '1';
		for raw in 0 to 74 loop
			for s in -512 to 511 loop
				f_raw <= to_unsigned(raw*64,13);
				state <= to_signed(s,10);
				for i in 1 to 3 loop
					clk <= '1';
					wait for 1 ns;
					clk <= '0';
					wait for 1 ns;
				end loop;
				now := to_integer(f);
				assert now>=68 and now<=4812 report "F out of range" severity failure;
				if (s>-512) then
					assert now>=last and now-last<=64 report "cutoff " & integer'image(raw*64) & ": F goes from " & integer'image(last) &
						" to " & integer'image(now) & " at state " & integer'image(s) severity failure;
				end if;
				assert now>=before(s) report "F goes down with the cutoff" severity failure;
				before(s) := now;
				last := now;
			end loop;
		end loop;
		report "PASSED";
		wait;
	end process;
end test;

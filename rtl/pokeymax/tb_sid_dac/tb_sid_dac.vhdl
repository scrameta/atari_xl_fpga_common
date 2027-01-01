---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
--
-- The voices times their envelopes, and the sums to and around the filter:
-- an 8580 must be exact, for any choice of filtered voices, and
-- a 6581 must be near the R/2R ladders with 2R/R 2.2 and no resistor at the end, for every envelope and wave.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_sid_dac is
end tb_sid_dac;

architecture test of tb_sid_dac is
	type wave_type is array(0 to 2) of std_logic_vector(11 downto 0);
	type envelope_type is array(0 to 2) of std_logic_vector(7 downto 0);
	signal clk, reset_n, sidtype, cut_c : std_logic := '0';
	signal wave : wave_type := (others=>(others=>'0'));
	signal envelope : envelope_type := (others=>(others=>'0'));
	signal d, modulated, filtered, direct : signed(15 downto 0) := (others=>'0');
	signal sel : std_logic_vector(2 downto 0);
	signal filter_en : std_logic_vector(3 downto 0) := "0000";

	-- the output for each bit of a ladder: 1 volt in there, 0 in the others
	type weight_type is array(0 to 11) of real;
	function weights(bits : positive) return weight_type is
		variable w : weight_type := (others=>0.0);
		variable r, v, sum : real;
		constant r2 : real := 2.2;
	begin
		sum := 0.0;
		for b in 0 to bits-1 loop
			-- resistance to the left of the bit, then its source
			r := 1.0e12;
			for i in 0 to b-1 loop
				r := 1.0 + r*r2/(r+r2);
			end loop;
			v := r/(r+r2);
			r := r*r2/(r+r2);
			for i in b+1 to bits-1 loop
				r := r + 1.0;
				v := v*r2/(r+r2);
				r := r*r2/(r+r2);
			end loop;
			w(b) := v;
			sum := sum + v;
		end loop;
		for b in w'range loop w(b) := w(b)*real(2**bits-1)/sum; end loop;
		return w;
	end function;
	function dac(value : natural; w : weight_type) return real is
		variable ret : real := 0.0;
	begin
		for b in w'range loop
			if (to_unsigned(value,12)(b)='1') then ret := ret + w(b); end if;
		end loop;
		return ret;
	end function;
begin
	modulator : entity work.SID_amplitudeModulator
	port map(CLK=>clk, RESET_N=>reset_n, SIDTYPE=>sidtype, WAVE_A=>wave(0), ENVELOPE_A=>envelope(0), WAVE_B=>wave(1), ENVELOPE_B=>envelope(1),
		WAVE_C=>wave(2), ENVELOPE_C=>envelope(2), CHANNEL_D=>d, CHANNEL_MUX_SEL=>sel, MODULATED=>modulated);
	sums : entity work.SID_preFilterSum
	port map(CLK=>clk, RESET_N=>reset_n, ENABLE=>'1', BIAS_CHANNEL=>'0', CHANNEL_MUX=>modulated, CHANNEL_C_CUTDIRECT=>cut_c,
		FILTER_EN=>filter_en, CHANNEL_MUX_SEL=>sel, PREFILTER_OUT=>filtered, DIRECT_OUT=>direct);

	process
		constant wave_weights : weight_type := weights(12);
		constant envelope_weights : weight_type := weights(8);
		variable s1 : positive := 1;
		variable s2 : positive := 2;
		impure function rand(n : positive) return natural is
			variable r : real;
		begin
			uniform(s1, s2, r);
			return integer(floor(r*real(n)));
		end function;
		procedure clocks(n : positive) is
		begin
			for i in 1 to n loop
				clk <= '1';
				wait for 1 ns;
				clk <= '0';
				wait for 1 ns;
			end loop;
		end procedure;
		variable product, f, o : integer;
		variable e, error, most, squares : real;
	begin
		wait for 1 ns;
		reset_n <= '1';

		for n in 1 to 4000 loop
			for v in 0 to 2 loop
				wave(v) <= std_logic_vector(to_unsigned(rand(4096),12));
				envelope(v) <= std_logic_vector(to_unsigned(rand(256),8));
			end loop;
			d <= to_signed(rand(65536)-32768,16);
			filter_en <= std_logic_vector(to_unsigned(rand(16),4));
			cut_c <= to_unsigned(rand(2),1)(0);
			clocks(20);
			f := 0;
			o := 0;
			for v in 0 to 3 loop
				if (v=3) then
					product := to_integer(d);
				else
					product := to_integer(shift_right(to_signed((to_integer(unsigned(wave(v)))-2048)*to_integer(unsigned(envelope(v))),27),4));
				end if;
				if (filter_en(v)='1') then
					f := f + product;
				elsif (v/=2 or cut_c='0') then
					o := o + product;
				end if;
			end loop;
			assert filtered=shift_right(to_signed(f,18),2)(15 downto 0) and direct=shift_right(to_signed(o,18),2)(15 downto 0)
				report "8580: " & integer'image(to_integer(filtered)) & " and " & integer'image(to_integer(direct)) severity failure;
		end loop;

		-- just voice A, on the way to the filter
		sidtype <= '1';
		d <= (others=>'0');
		wave(1) <= x"800";
		wave(2) <= x"800";
		envelope(1) <= x"00";
		envelope(2) <= x"00";
		filter_en <= "1111";

		wave(0) <= x"fff";
		most := 0.0;
		squares := 0.0;
		for n in 0 to 255 loop
			envelope(0) <= std_logic_vector(to_unsigned(n,8));
			clocks(20);
			e := real(to_integer(filtered))*64.0/2030.0; -- wave(0) comes out at 2030+2048
			error := e - dac(n,envelope_weights);
			most := realmax(most, abs(error));
			squares := squares + error*error;
			assert n/=0 or filtered=0 report "not silent" severity failure;
		end loop;
		report "envelope: " & to_string(sqrt(squares/256.0),2) & " off, at most " & to_string(most,2) & ", of 255";
		assert most<3.0 and sqrt(squares/256.0)<1.0 severity failure;

		envelope(0) <= x"ff";                         -- comes out at 254
		most := 0.0;
		squares := 0.0;
		for n in 0 to 4095 loop
			wave(0) <= std_logic_vector(to_unsigned(n,12));
			clocks(20);
			e := real(to_integer(filtered))*64.0/254.0 + 2048.0;
			error := e - dac(n,wave_weights);
			most := realmax(most, abs(error));
			squares := squares + error*error;
		end loop;
		report "wave: " & to_string(sqrt(squares/4096.0),1) & " off, at most " & to_string(most,1) & ", of 4095";
		assert most<20.0 and sqrt(squares/4096.0)<10.0 severity failure;
		report "PASSED";
		wait;
	end process;
end test;

-- PSG_top in 16 step mode against the AY-3-8910's die. ay_die.txt is from the transistor level model of
-- https://github.com/lvd2/ay-3-8910_reverse_engineered, in clocks of the chip:
--   S length 0 0         start of a scenario, from reset
--   W time reg value     register write
--   E time channel level what the die puts out from there, 0-15
-- The levels must be the same and in the same order, at the same time within the phase of the divide by 8.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;
USE std.textio.all;

ENTITY tb_psg IS
GENERIC (die : string);
END tb_psg;

ARCHITECTURE test OF tb_psg IS
	constant tolerance : integer := 16;

	signal clk, reset_n, enable, we : std_logic := '0';
	signal addr : std_logic_vector(3 downto 0) := "0000";
	signal di : std_logic_vector(7 downto 0) := x"00";

	type VOL_TYPE is array(0 to 2) of std_logic_vector(4 downto 0);
	signal vol : VOL_TYPE;
BEGIN
	clk <= not(clk) after 5 ns;

	psg : entity work.PSG_top
	PORT MAP
	(
		CLK => clk, RESET_N => reset_n, ENABLE => enable, ENVELOPE32 => '0',
		ADDR => addr, WRITE_ENABLE => we, DI => di, DO => open,
		IOA_OUT => open, IOB_OUT => open, IOA_OE => open, IOB_OE => open,
		channel_a_vol => vol(0), channel_b_vol => vol(1), channel_c_vol => vol(2), channel_changed => open
	);

	process
		type INTS is array(natural range <>) of integer;
		type LISTS is array(0 to 2, 0 to 4095) of integer;
		file f : text open read_mode is die;
		variable l : line;
		variable kind : character;
		variable t, x, y, len, writes, w, level, scenarios, errors : integer := 0;
		variable wt, wx, wy : INTS(0 to 255);
		variable et, ev, pt, pv : LISTS;                  -- changes expected and produced
		variable en, pn : INTS(0 to 2);
		variable last : INTS(0 to 2);

		procedure run_scenario is
		begin
			scenarios := scenarios+1;
			reset_n <= '0';
			wait until falling_edge(clk);
			reset_n <= '1';
			w := 0;
			pn := (others=>0);
			last := (others=>0);
			for n in 0 to len-1 loop
				-- a clock of the chip is two of CLK
				enable <= '0';
				if (w<writes and wt(w)=n) then
					addr <= std_logic_vector(to_unsigned(wx(w),4));
					di <= std_logic_vector(to_unsigned(wy(w),8));
					we <= '1';
					w := w+1;
				end if;
				wait until falling_edge(clk);
				we <= '0';
				enable <= '1';
				wait until falling_edge(clk);
				for c in 0 to 2 loop
					level := to_integer(unsigned(vol(c)));
					if (level/=last(c)) then
						pt(c,pn(c)) := n; pv(c,pn(c)) := level; pn(c) := pn(c)+1;
						last(c) := level;
					end if;
				end loop;
			end loop;
			for c in 0 to 2 loop
				if (abs(pn(c)-en(c))>1) then                 -- the last one can be just after the end
					report "scenario "&integer'image(scenarios)&" channel "&integer'image(c)&": "&integer'image(pn(c))&" changes, not "&integer'image(en(c)) severity error;
					errors := errors+1;
				end if;
				for i in 0 to minimum(pn(c),en(c))-1 loop
					-- level n of the 16 is 2n+1 of the 32, but for 0
					level := 2*ev(c,i);
					if (level/=0) then
						level := level+1;
					end if;
					if (pv(c,i)/=level or abs(pt(c,i)-et(c,i))>tolerance) then
						report "scenario "&integer'image(scenarios)&" channel "&integer'image(c)&": level "&integer'image(pv(c,i))&" at "&integer'image(pt(c,i))&", the die has "&integer'image(level)&" at "&integer'image(et(c,i)) severity error;
						errors := errors+1;
						exit;
					end if;
				end loop;
			end loop;
		end procedure run_scenario;
	begin
		while not endfile(f) loop
			readline(f,l);
			read(l,kind); read(l,t); read(l,x); read(l,y);
			case kind is
				when 'W' =>
					wt(writes) := t; wx(writes) := x; wy(writes) := y; writes := writes+1;
				when 'E' =>
					et(x,en(x)) := t; ev(x,en(x)) := y; en(x) := en(x)+1;
				when others =>
					if (len>0) then
						run_scenario;
					end if;
					len := t;
					writes := 0;
					en := (others=>0);
			end case;
		end loop;
		assert errors=0 and scenarios>0 report "PSG differs from the die" severity failure;
		report integer'image(scenarios)&" scenarios match the die";
		std.env.finish;
	end process;
END test;

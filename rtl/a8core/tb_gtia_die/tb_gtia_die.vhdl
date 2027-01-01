---------------------------------------------------------------------------
-- Drives the GTIA core and the GTIA's die (gtia_die.vhdl) with the same AN, register writes and DMA.
-- Writes what both show to a file for compare.py.
--
-- A CPU cycle is 16 clocks here. PHI2 is high in the second half of it and falls just before OSC falls, as measured
-- on a 600XL (doc/gtia-prior-timing). The core's registers take a write at the same moment (enable_179).
--
-- Commands in the input file, one a line, sorted by time. Time is in CPU cycles of 114 a line:
--   W line cycle register value       a write
--   L line mode                       the line: 0 picture, 1 hires picture, 2 vertical blank, 3 vertical sync
--   P line x value                    AN of one colour clock of the picture
--   D line cycle value                a DMA cycle and its data
--   R line cycle register             a read, logged from both
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_gtia_die is
generic(
	input : string := "in.txt";
	output : string := "out.txt";
	lines : natural := 20;
	an_early : natural := 0;            -- colour clocks that the die gets AN earlier than the core
	write_delay : natural := 40;        -- of the die, in ns. See gtia_die.vhdl
	blank_start : natural := 222;       -- colour clock of the line where AN starts the blank, and where it ends
	blank_end : natural := 34
);
end entity;

architecture sim of tb_gtia_die is
	constant period : time := 34.92 ns; -- 28.6MHz, 16 clocks a CPU cycle
	type line_array is array(0 to 227) of integer range 0 to 7;
	type an_array is array(0 to lines-1) of line_array;
	type cycle_array is array(0 to lines*114-1) of integer;

	signal clk : std_logic := '0';
	signal reset_n : std_logic := '0';
	signal osc, phi2 : std_logic := '0';
	signal addr : std_logic_vector(4 downto 0) := (others=>'0');
	signal data : std_logic_vector(7 downto 0) := (others=>'0');
	signal wr_en, rw, cs_n, halt_n : std_logic := '1';
	signal wr : std_logic := '0';
	signal an, die_an : std_logic_vector(2 downto 0) := "010";
	signal fetch, enable_orig, enable_179, cc, cc2 : std_logic := '0';
	signal core_colour, core_do, die_do, hpos, hz : std_logic_vector(7 downto 0);
	signal core_cs, core_blank, core_burst, die_cs, die_burst, die_blank : std_logic;
	signal hue, lum : std_logic_vector(3 downto 0);
	signal stop : boolean := false;
begin
	core : entity work.gtia port map(
		CLK=>clk, RESET_N=>reset_n, ADDR=>addr, CPU_DATA_IN=>data, WR_EN=>wr, MEMORY_DATA_IN=>data,
		ANTIC_FETCH=>fetch, CPU_ENABLE_ORIGINAL=>enable_orig, ENABLE_179=>enable_179, PAL=>'0',
		COLOUR_CLOCK=>cc, COLOUR_CLOCK_HIGHRES=>cc2, AN=>an, CONSOL_IN=>"1111", TRIG=>"1111",
		DATA_OUT=>core_do, GTIA_COLOUR_OUT=>core_colour, CSYNC=>core_cs, BLANK=>core_blank, BURST=>core_burst,
		GTIA_HPOS=>hpos);

	die : entity work.gtia_die generic map(write_delay=>write_delay*1 ns) port map(
		OSC=>osc, PHI2=>phi2, A=>addr, D=>data, RW=>rw, CS_N=>cs_n, HALT_N=>halt_n, AN=>die_an, T=>"1111", S_IN=>"1111",
		DO=>die_do, CSYNC=>die_cs, HUE=>hue, LUM=>lum, BURST=>die_burst, HZ_OUT=>hz, BLANK_OUT=>die_blank);

	process
		file f, g : text;
		variable l : line;
		variable kind : character;
		variable n, a, b, c : integer;
		variable mode : line_array; -- by line, lines<=228
		variable pic : an_array := (others=>(others=>0));
		variable w_reg, w_val, r_reg, dma : cycle_array := (others=>-1);
		variable t, x, half : integer;

		function pixel(t : integer) return std_logic_vector is
			variable ln, x, m : integer;
		begin
			ln := t/228;
			x := t mod 228;
			m := mode(ln);
			-- the blank at the end of the line already has the next line's hires, and vertical blank and sync start there
			if x>=blank_start and ln<lines-1 then m := mode(ln+1); end if;
			if m=3 then
				return "001";
			elsif m=2 then
				return "010";
			elsif x>=blank_start or x<blank_end then
				if m=1 then return "011"; else return "010"; end if;
			end if;
			return std_logic_vector(to_unsigned(pic(ln)(x),3));
		end function;
	begin
		mode := (others=>0);
		file_open(f, input, read_mode);
		while not endfile(f) loop
			readline(f, l);
			read(l, kind); read(l, n); read(l, a);
			case kind is
			when 'W' => read(l, b); read(l, c); w_reg(n*114+a) := b; w_val(n*114+a) := c;
			when 'L' => mode(n) := a;
			when 'P' => read(l, b); pic(n)(a) := b;
			when 'D' => read(l, b); dma(n*114+a) := b;
			when 'R' => read(l, b); r_reg(n*114+a) := b;
			when others => null;
			end case;
		end loop;
		file_open(g, output, write_mode);

		for i in 0 to 7 loop
			clk <= '1'; wait for period/2; clk <= '0'; wait for period/2;
		end loop;
		reset_n <= '1';

		for cycle in 0 to lines*114-1 loop
			for ph in 0 to 15 loop
				clk <= '1';
				osc <= '1' when (ph mod 8)>=4 else '0';
				if ph=8 then phi2 <= '1'; end if;
				if ph=15 then phi2 <= transport '0' after period-10 ns; end if;
				if ph=0 or ph=8 then
					an <= pixel(cycle*2+ph/8) after 3 ns;
					die_an <= pixel((cycle*2+ph/8+an_early) mod (lines*228)) after 3 ns;
				end if;
				enable_orig <= '1' when ph=1 else '0';
				wr <= '1' when ph=1 and w_reg(cycle)>=0 else '0';
				cc <= '1' when (ph mod 8)=7 else '0';
				cc2 <= '1' when (ph mod 4)=3 else '0';
				enable_179 <= '1' when ph=15 else '0';
				if ph=1 then -- the bus. The chip holds it after PHI2 falls
					rw <= '1'; cs_n <= '1'; fetch <= '0'; data <= X"FF";
					if w_reg(cycle)>=0 then
						addr <= std_logic_vector(to_unsigned(w_reg(cycle),5));
						data <= std_logic_vector(to_unsigned(w_val(cycle),8));
						rw <= '0'; cs_n <= '0';
					elsif r_reg(cycle)>=0 then
						addr <= std_logic_vector(to_unsigned(r_reg(cycle),5));
						cs_n <= '0';
					end if;
					if dma(cycle)>=0 then
						data <= std_logic_vector(to_unsigned(dma(cycle),8));
						fetch <= '1';
					end if;
					-- HALT comes one cycle before the DMA
					halt_n <= '1';
					if cycle<lines*114-1 then
						if dma(cycle+1)>=0 then halt_n <= '0'; end if;
					end if;
				end if;
				wait for period/2;
				clk <= '0';
				if (ph mod 4)=2 and reset_n='1' then
					write(l, string'("S ")); write(l, cycle*4+ph/4); write(l, ' ');
					write(l, to_integer(unsigned(core_colour))); write(l, ' ');
					write(l, to_integer(unsigned(std_logic_vector'(hue&lum)))); write(l, ' ');
					write(l, to_integer(unsigned(hpos))); write(l, ' ');
					write(l, to_integer(unsigned(hz))); write(l, ' ');
					write(l, core_cs); write(l, die_cs);
					write(l, core_burst); write(l, die_burst);
					write(l, core_blank); write(l, die_blank);
					writeline(g, l);
				end if;
				if ph=14 and r_reg(cycle)>=0 then
					write(l, string'("R ")); write(l, cycle); write(l, ' ');
					write(l, r_reg(cycle)); write(l, ' ');
					write(l, to_integer(unsigned(core_do))); write(l, ' ');
					write(l, to_integer(unsigned(die_do))); writeline(g, l);
				end if;
				wait for period/2;
			end loop;
		end loop;
		file_close(g);
		wait;
	end process;
end architecture;

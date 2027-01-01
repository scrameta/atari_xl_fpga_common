---------------------------------------------------------------------------
-- The NTSC GTIA's die in VHDL. Simulation only: it is made of transparent latches on two clock phases.
--
-- From "ATARI NTSC Gtia reconstructed schematics", version 1.0, by Jorge Cwik, which were reverse engineered
-- from the chip's die. Names are those of the schematics, except that active low signals are mostly inverted.
-- Each pass transistor on F01, F02, S01, S02 or S2B is a latch here.
-- Left out: the chroma delay line (HUE is the number of the tap instead) and the pads' pull ups.
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity gtia_die is
generic(
	-- From PHI2's fall to the new value of a register. PHI2 falls only about 10 ns before OSC does, so a write races
	-- the end of F02. The schematics don't give delays: with much less than this PRIOR wins the race
	write_delay : time := 40 ns
);
port(
	OSC : in std_logic;                         -- the colour clock
	PHI2 : in std_logic;
	A : in std_logic_vector(4 downto 0);
	D : in std_logic_vector(7 downto 0);
	RW : in std_logic;
	CS_N : in std_logic;
	HALT_N : in std_logic;
	AN : in std_logic_vector(2 downto 0);
	T : in std_logic_vector(3 downto 0);
	S_IN : in std_logic_vector(3 downto 0);

	DO : out std_logic_vector(7 downto 0);      -- what a read gives. Only while PHI2 is high on the chip
	S_LOW : out std_logic_vector(3 downto 0);   -- the console pins that are pulled low
	FP0 : out std_logic;
	CSYNC : out std_logic;
	HUE : out std_logic_vector(3 downto 0);
	LUM : out std_logic_vector(3 downto 0);
	BURST : out std_logic;
	-- for the test bench
	HZ_OUT : out std_logic_vector(7 downto 0);
	BLANK_OUT : out std_logic
);
end entity;

architecture die of gtia_die is
	constant gate : time := 5 ns; -- so that the phases don't overlap
	signal F01, F02, F01_late : std_logic := '0';
	signal S01, S02, S2B, S2B_late : std_logic := '0';

	type byte_array is array(natural range <>) of std_logic_vector(7 downto 0);
	signal regs : byte_array(0 to 31) := (others=>(others=>'0'));
	signal a_latch : std_logic_vector(4 downto 0) := (others=>'0');
	signal d_latch : std_logic_vector(7 downto 0) := (others=>'0');
	signal sel : std_logic_vector(31 downto 0) := (others=>'0');
	signal wr : std_logic_vector(31 downto 0) := (others=>'0');
	signal dm : std_logic_vector(3 downto 0) := "0000"; -- DMA to a missile
	signal dmp : std_logic_vector(3 downto 0) := "0000"; -- DMA to a player

	-- sheet 2
	signal hz, hz1 : unsigned(7 downto 0) := (others=>'0');
	signal hz_clear1 : std_logic := '0';
	signal eq3, eq20, eq31, eq216, eq227 : std_logic := '0';
	signal hsync, hsync1, hsync2 : std_logic := '0';
	signal pre_burst, pre_burst1, pre_burst2 : std_logic := '0';
	signal halt_dis, halt_dis1, halt_dis2 : std_logic := '0';
	signal hr_blank2, hr_blank3, hr_blank4, hr_blank5, hr_blank6, hz_reset : std_logic := '0';
	signal match : std_logic_vector(7 downto 0) := (others=>'0');
	-- sheet 3
	signal halt_a, halt_b, halt_seen, halt_seen1, halt_start, halt_dis_s1 : std_logic := '0';
	signal dma_m : std_logic_vector(1 to 6) := (others=>'0');
	signal dma_s : std_logic_vector(0 to 6) := (others=>'0');
	signal dma_tap : std_logic_vector(1 to 6) := (others=>'0');
	signal eo, eo1 : std_logic := '0';
	signal hsync_c, eotog_c, vsync_c, csync_i, csync_b, burst_c : std_logic := '0';
	signal pal_out, pal_out1 : std_logic_vector(7 downto 1) := (others=>'0');
	signal gtmc1, gtml1, mode11_zero : std_logic := '0';
	signal lum_reg : std_logic_vector(3 downto 1) := "000";
	-- sheet 4
	signal p, m : std_logic_vector(3 downto 0) := "0000";
	-- sheet 5
	type col_array is array(0 to 7) of std_logic_vector(7 downto 0);
	signal col : col_array := (others=>(others=>'0')); -- rows M0-M3, P0-P3. columns PF0-PF3, P0-P3
	signal hitclr : std_logic := '0';
	signal prior : std_logic_vector(7 downto 0);
	signal pm, pm1 : std_logic_vector(3 downto 0) := "0000";
	signal p01, p23, p01_1, p23_1, pm_any2 : std_logic := '0';
	signal f, f1 : std_logic_vector(3 downto 0) := "0000";
	signal f01_any, f23_any, f01_any1, f23_any1 : std_logic := '0';
	signal sel_p, sel_p2, sel_f, sel_f2 : std_logic_vector(3 downto 0) := "0000";
	signal sel_bk, sel_bk2 : std_logic := '0';
	signal blank2, gtml, gtmc, gtmcl, ngm : std_logic := '0';
	-- sheet 6
	signal an1, an_a, an_b : std_logic_vector(2 downto 0) := "000";
	signal second, second2, clk_a, clk_b : std_logic := '0';
	signal vs, bl010, bl011 : std_logic := '0';
	signal vsync, pre_blank, blank, bl010_2, bl011_2 : std_logic := '0';
	signal hires, hires1 : std_logic := '0';
	signal pf, pf2 : std_logic_vector(3 downto 0) := "0000";
	signal pf2c, pf2c2, pf_on : std_logic := '0';
	signal nib_low2, nib_high2, nib_high3, nib_high4 : std_logic_vector(1 downto 0) := "00";
	signal b : std_logic_vector(3 downto 0) := "0000";
	signal adp : std_logic_vector(3 downto 0) := "0000";
	signal left1, left2, right1, right2, right3, chr40 : std_logic := '0';
	signal trig : std_logic_vector(3 downto 0) := "1111";
begin
	---------------------------------------------------------------- clocks (sheet 2)
	F02 <= OSC and not(F01) after gate;
	F01 <= not(OSC) and not(F02) after gate;
	F01_late <= F01 after 2 ns; -- three inverters on sheet 6
	FP0 <= F02;
	S2B <= PHI2;
	S2B_late <= transport PHI2 after write_delay;
	S02 <= PHI2 and not(S01) after gate;
	S01 <= not(PHI2) and not(S02) after gate;

	---------------------------------------------------------------- registers (sheets 2 to 6)
	-- A write goes into the register when PHI2 falls
	process(all) begin
		if PHI2='0' then
			a_latch <= A;
		end if;
		if S2B='1' then
			d_latch <= D;
			sel <= (others=>'0');
			if RW='0' and CS_N='0' then
				sel(to_integer(unsigned(a_latch))) <= '1';
			end if;
		end if;
	end process;

	process(all) begin
		for i in 0 to 31 loop
			wr(i) <= sel(i) and not(S2B or S2B_late);
		end loop;
		for i in 0 to 3 loop
			wr(13+i) <= (sel(13+i) or dmp(i)) and not(S2B or S2B_late);
		end loop;
	end process;

	process(all) begin
		for i in 0 to 31 loop
			if i/=17 and wr(i)='1' then
				regs(i) <= d_latch;
			end if;
		end loop;
		for i in 0 to 3 loop
			if wr(17)='1' or (S2B='0' and S2B_late='0' and dm(i)='1') then
				regs(17)(2*i+1 downto 2*i) <= d_latch(2*i+1 downto 2*i);
			end if;
		end loop;
	end process;
	prior <= regs(27);
	hitclr <= sel(30); -- not gated: it stays on until PHI2 rises again
	S_LOW <= regs(31)(3 downto 0);

	---------------------------------------------------------------- horizontal counter (sheet 2)
	process(all) begin
		if F01='1' then
			hz1 <= hz;
			hz_clear1 <= hz_reset or eq227;
			hsync1 <= eq3 or hsync;
			pre_burst1 <= eq31 or pre_burst;
			halt_dis1 <= eq20 or halt_dis;
			hr_blank3 <= hr_blank2;
			hr_blank5 <= hr_blank4;
		end if;
		if F02='1' then
			if hz_clear1='1' then
				hz <= (others=>'0');
			else
				hz <= hz1+1;
			end if;
			hsync2 <= hsync1;
			pre_burst2 <= pre_burst1;
			halt_dis2 <= halt_dis1;
			hr_blank2 <= blank;
			hr_blank4 <= hr_blank3;
			hr_blank6 <= hr_blank5;
		end if;
	end process;
	hz_reset <= hr_blank4 and not(hr_blank6); -- the start of a blank
	eq3 <= '1' when hz=3 else '0';
	eq20 <= '1' when hz=20 else '0';
	eq31 <= '1' when hz=31 else '0';
	eq216 <= '1' when hz=216 else '0';
	eq227 <= '1' when hz=227 else '0';
	hsync <= hsync2 and not(eq20);
	pre_burst <= pre_burst2 and not(eq20);
	halt_dis <= halt_dis2 and not(eq227);
	HZ_OUT <= std_logic_vector(hz);

	gen_match : for i in 0 to 7 generate
		match(i) <= '1' when std_logic_vector(hz)=regs(i) else '0';
	end generate;

	---------------------------------------------------------------- player and missile DMA (sheet 3)
	-- The first HALT after counter 227 starts it
	process(all) begin
		if S2B='1' then
			halt_a <= not(HALT_N);
			dma_tap <= dma_m;
		end if;
		if S02='1' then
			halt_b <= halt_a;
			halt_seen <= halt_seen1 and not(halt_dis_s1);
			dma_s(1 to 6) <= dma_m;
		end if;
		if S01='1' then
			halt_seen1 <= halt_start or halt_seen;
			halt_dis_s1 <= halt_dis;
			dma_m <= dma_s(0 to 5);
		end if;
	end process;
	halt_start <= halt_b and not(halt_dis) and not(halt_seen);
	dma_s(0) <= halt_start;

	gen_dma : for i in 0 to 3 generate
		dm(i) <= dma_tap(1) and regs(29)(0) and not(eo and regs(28)(i));
		dmp(i) <= dma_tap(3+i) and regs(29)(1) and not(eo and regs(28)(4+i));
	end generate;

	process(all) begin
		if F01='1' then
			eo1 <= (eo xor eq216) or vsync;
		end if;
		if F02='1' then
			eo <= eo1;
		end if;
	end process;

	---------------------------------------------------------------- sync and burst (sheet 3)
	process(all) begin
		if F01='1' then
			hsync_c <= hsync;
			eotog_c <= eq216;
			vsync_c <= vsync;
			burst_c <= not(pre_burst) and not(vsync);
		end if;
	end process;
	csync_i <= not(hsync_c or csync_b);
	csync_b <= not(csync_i or eotog_c or not(vsync_c));
	CSYNC <= csync_i;
	BURST <= burst_c;

	---------------------------------------------------------------- colour and luminance (sheet 3)
	process(all)
		variable c : std_logic_vector(7 downto 1);
	begin
		c := (others=>'0');
		for i in 0 to 3 loop
			if sel_p2(i)='1' then c := c or regs(18+i)(7 downto 1); end if;
			if sel_f2(i)='1' then c := c or regs(22+i)(7 downto 1); end if;
		end loop;
		if sel_bk2='1' then c := c or regs(26)(7 downto 1); end if;
		pal_out <= c;
		if F01='1' then
			pal_out1 <= pal_out;
			gtmc1 <= gtmc;
			gtml1 <= gtml;
			b <= nib_high4 & nib_low2;
		end if;
	end process;
	HUE <= pal_out1(7 downto 4) or (b and (3 downto 0=>gtmc1));
	mode11_zero <= '1' when gtmc1='1' and b="0000" else '0';
	lum_reg <= regs(23)(3 downto 1) when chr40='1' else -- not latched
		pal_out1(3 downto 1) and not(3 downto 1=>mode11_zero);
	LUM <= (lum_reg & '0') or (b and (3 downto 0=>gtml1));

	---------------------------------------------------------------- players and missiles (sheet 4)
	gen_pm : for i in 0 to 3 generate
		player : entity work.gtia_die_player generic map(bits=>8)
			port map(F01=>F01, F02=>F02, match=>match(i), size=>regs(8+i)(1 downto 0), graf=>regs(13+i), pixel=>p(i));
		missile : entity work.gtia_die_player generic map(bits=>2)
			port map(F01=>F01, F02=>F02, match=>match(4+i), size=>regs(12)(2*i+1 downto 2*i),
				graf=>regs(17)(2*i+1 downto 2*i), pixel=>m(i));
	end generate;

	---------------------------------------------------------------- collisions (sheet 5)
	process(all)
		variable rows, columns : std_logic_vector(7 downto 0);
	begin
		rows := (p & m) and (7 downto 0=>not(F02) and not(pre_blank));
		columns := (p & f(3) & (pf2c2 and pf_on) & f(1 downto 0)) and (7 downto 0=>not(F02) and not(pre_blank));
		for r in 0 to 7 loop
			for c in 0 to 7 loop
				if r=c and r>=4 then
					col(r)(c) <= '0';
				elsif rows(r)='1' and columns(c)='1' then -- wins over HITCLR
					col(r)(c) <= '1';
				elsif hitclr='1' then
					col(r)(c) <= '0';
				end if;
			end loop;
		end loop;
	end process;

	---------------------------------------------------------------- priority (sheet 5)
	process(all)
		variable m_any, f3 : std_logic;
		variable block_f, block_p : std_logic;
	begin
		for i in 0 to 3 loop
			pm(i) <= p(i) or adp(i) or (m(i) and not(prior(4)));
		end loop;
		p01 <= pm(0) or pm(1);
		p23 <= pm(2) or pm(3);
		m_any := or m;
		f3 := f(3) or (prior(4) and m_any);
		f01_any <= f(0) or f(1);
		f23_any <= f(2) or f3;

		if F01='1' then
			pm1 <= pm;
			p01_1 <= p01;
			p23_1 <= p23;
			f1 <= f3 & f(2 downto 0);
			f01_any1 <= f01_any;
			f23_any1 <= f23_any;
		end if;

		block_f := blank or (f01_any1 and (prior(2) or prior(3))) or (f23_any1 and prior(2));
		sel_p(0) <= pm1(0) and not(block_f);
		sel_p(1) <= pm1(1) and not(block_f) and not(pm1(0) and not(prior(5)));
		block_f := blank or p01_1 or (f23_any1 and (prior(1) or prior(2))) or (f01_any1 and not(prior(0)));
		sel_p(2) <= pm1(2) and not(block_f);
		sel_p(3) <= pm1(3) and not(block_f) and not(pm1(2) and not(prior(5)));
		block_p := blank or (p23_1 and prior(0)) or (p01_1 and (prior(0) or prior(1))) or sel_f(3);
		sel_f(0) <= f1(0) and not(block_p);
		sel_f(1) <= f1(1) and not(block_p);
		block_p := blank or (p23_1 and (prior(0) or prior(3))) or (p01_1 and not(prior(2)));
		sel_f(2) <= f1(2) and not(block_p) and not(sel_f(3));
		sel_f(3) <= f1(3) and not(block_p);
		sel_bk <= not(blank or p01_1 or p23_1 or f01_any1 or f23_any1);

		if F02='1' then
			sel_p2 <= sel_p;
			sel_f2 <= sel_f;
			sel_bk2 <= sel_bk;
			blank2 <= blank;
			pm_any2 <= p01_1 or p23_1;
		end if;
	end process;
	ngm <= not(prior(7)) and not(prior(6));
	gtml <= not(prior(7)) and prior(6) and not(blank2) and not(pm_any2);
	gtmcl <= prior(7) and not(prior(6)) and not(blank2);
	gtmc <= prior(7) and prior(6) and not(blank2) and not(pm_any2);

	---------------------------------------------------------------- AN (sheet 6)
	-- In the GTIA modes an_a and an_b take turns. Otherwise both follow AN
	clk_a <= not((not(F01_late) or second) and not(ngm));
	clk_b <= not((not(F01_late) or not(second)) and not(ngm));
	process(all) begin
		if F01='1' then
			an1 <= AN;
			second <= not(second2 or ngm or pre_blank);
			blank <= pre_blank;
			hires1 <= hires;
			nib_high3 <= nib_high2;
			left1 <= hires and nib_low2(1) and not(pre_blank);
			right1 <= hires and nib_low2(0) and not(pre_blank);
			right3 <= right2;
		end if;
		if clk_a='1' then
			an_a <= an1;
		end if;
		if clk_b='1' then
			an_b <= an1;
		end if;
		if F02='1' then
			second2 <= second;
			vsync <= vs;
			pre_blank <= vs or bl010 or bl011;
			bl010_2 <= bl010;
			bl011_2 <= bl011;
			pf2 <= pf;
			pf2c2 <= pf2c;
			nib_low2 <= an_b(1 downto 0);
			nib_high2 <= an_a(1 downto 0);
			nib_high4 <= nib_high3;
			left2 <= left1;
			right2 <= right1;
		end if;
		-- AN1 is the left half of a hires colour clock, AN0 the right half
		if F01='1' then
			chr40 <= left2;
		elsif F02='1' then
			chr40 <= right3;
		end if;
	end process;
	vs <= '1' when an_a="001" else '0';
	bl010 <= '1' when an_a="010" else '0';
	bl011 <= '1' when an_a="011" else '0';
	hires <= bl011_2 or (hires and not(bl010_2 or not(ngm)));
	BLANK_OUT <= blank;

	pf(0) <= an_b(2) and not(an_b(1)) and not(an_b(0)) and not(hires1);
	pf(1) <= an_b(2) and not(an_b(1)) and an_b(0) and not(hires1);
	pf(2) <= an_b(2) and ((an_b(1) and not(an_b(0))) or hires1);
	pf(3) <= an_b(2) and an_b(1) and an_b(0) and not(hires1);
	pf2c <= (an_b(2) and an_b(1) and not(an_b(0))) or (hires1 and (an_b(1) or an_b(0)));
	pf_on <= ngm or (gtmcl and nib_high4(0));
	f <= pf2 and (3 downto 0=>pf_on);

	gen_adp : for i in 0 to 3 generate
		adp(i) <= '1' when gtmcl='1' and nib_high4="00" and unsigned(nib_low2)=i else '0';
	end generate;

	---------------------------------------------------------------- reads (sheets 5 and 6)
	process(all) begin
		for i in 0 to 3 loop
			trig(i) <= T(i) and (trig(i) or not(regs(29)(2)));
		end loop;
	end process;
	process(all)
		variable n : natural;
	begin
		n := to_integer(unsigned(a_latch));
		DO <= X"0F";
		if n<8 then
			DO <= X"0" & col(n)(3 downto 0);
		elsif n<16 then
			DO <= X"0" & col(n-8)(7 downto 4);
		elsif n<20 then
			DO <= "0000000" & trig(n-16);
		elsif n=31 then
			DO <= X"0" & (S_IN and not(regs(31)(3 downto 0)));
		end if;
	end process;
end architecture;

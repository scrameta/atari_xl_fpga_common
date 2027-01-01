---------------------------------------------------------------------------
-- POKEY reference model, schematic sheet 3: POT inputs, 15 kHz and 64 kHz dividers
-- Simulation only. Logic from "ATARI Pokey reconstructed schematics" v1.3 by
-- Jorge Cwik (ijor).
--
-- Made by extract/build.py from the vector data of the PDF (page 4): do not edit.
-- "@(x,y)" is where the gate is drawn, in PDF points on a page of 3200 x 1900.
-- A net without a name on the schematic is n_x_y after the gate that drives it,
-- or has a name from extract/gen.py.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity pokey_decap_sheet3 is
  port (
    s01 : in std_logic;
    s02 : in std_logic;
    Init : in std_logic;
    sel15Khz : in std_logic;
    Skctls : in std_logic_vector(7 downto 0);
    AddrR : in std_logic_vector(15 downto 0);
    AddrW : in std_logic_vector(15 downto 0);
    audClock : out std_logic := '0';
    keybClk : out std_logic := '0';
    Dr : inout std_logic_vector(7 downto 0);
    PAD : inout std_logic_vector(7 downto 0)
  );
end entity;

architecture decap of pokey_decap_sheet3 is
  signal potQ : std_logic_vector(7 downto 0) := (others => '0');
  signal nPotQ : std_logic_vector(7 downto 0) := (others => '0');
  signal bor : std_logic_vector(7 downto 0) := (others => '0');
  signal nbor : std_logic_vector(7 downto 0) := (others => '0');
  signal PotLd : std_logic_vector(7 downto 0) := (others => '0');
  signal PotnLd : std_logic_vector(7 downto 0) := (others => '0');
  signal nPotPin : std_logic_vector(7 downto 0) := (others => '0');
  signal nPotPinLat : std_logic_vector(7 downto 0) := (others => '0');
  signal audClkSel : std_logic := '0';
  signal HSYNC : std_logic := '0';
  signal hsyncMatch : std_logic := '0';
  signal KHZ64 : std_logic := '0';
  signal khz64Match : std_logic := '0';
  signal l_n_2628_859 : std_logic := '0';
  signal l_n_2792_486 : std_logic := '0';
  signal n_1033_1152 : std_logic := '0';
  signal n_1033_1271 : std_logic := '0';
  signal n_1258_1379 : std_logic := '0';
  signal n_1392_1248 : std_logic := '0';
  signal n_1514_1079 : std_logic := '0';
  signal n_1514_1150 : std_logic := '0';
  signal n_1537_1401 : std_logic := '0';
  signal n_1622_1107 : std_logic := '0';
  signal n_1622_1178 : std_logic := '0';
  signal n_1622_1401 : std_logic := '1';
  signal n_1806_276 : std_logic := '0';
  signal n_1807_486 : std_logic := '0';
  signal n_1829_659 : std_logic := '0';
  signal n_1876_859 : std_logic := '0';
  signal n_1878_486 : std_logic := '0';
  signal n_1946_859 : std_logic := '0';
  signal n_1969_486 : std_logic := '0';
  signal n_2037_859 : std_logic := '0';
  signal n_2039_486 : std_logic := '0';
  signal n_2107_859 : std_logic := '0';
  signal n_2130_486 : std_logic := '0';
  signal n_2198_859 : std_logic := '0';
  signal n_2200_486 : std_logic := '0';
  signal n_2225_515 : std_logic := '0';
  signal n_2269_859 : std_logic := '0';
  signal n_2291_486 : std_logic := '0';
  signal n_2293_888 : std_logic := '0';
  signal n_2359_859 : std_logic := '0';
  signal n_2361_486 : std_logic := '0';
  signal n_2430_859 : std_logic := '0';
  signal n_2452_1050 : std_logic := '0';
  signal n_2452_486 : std_logic := '0';
  signal n_2523_486 : std_logic := '0';
  signal n_2530_859 : std_logic := '0';
  signal n_2539_1050 : std_logic := '0';
  signal n_2613_486 : std_logic := '0';
  signal n_2628_859 : std_logic := '0';
  signal n_2656_1224 : std_logic := '0';
  signal n_2684_486 : std_logic := '0';
  signal n_2718_515 : std_logic := '0';
  signal n_2725_677 : std_logic := '0';
  signal n_2736_1253 : std_logic := '0';
  signal n_2792_486 : std_logic := '0';
  signal n_2838_999 : std_logic := '0';
  signal n_2948_497 : std_logic := '0';
  signal n_3092_626 : std_logic := '0';
  signal n_333_1152 : std_logic := '0';
  signal n_333_1271 : std_logic := '0';
  signal n_433_1152 : std_logic := '0';
  signal n_433_1271 : std_logic := '0';
  signal n_533_1152 : std_logic := '0';
  signal n_533_1271 : std_logic := '0';
  signal n_633_1152 : std_logic := '0';
  signal n_633_1271 : std_logic := '0';
  signal n_733_1152 : std_logic := '0';
  signal n_733_1271 : std_logic := '0';
  signal n_833_1152 : std_logic := '0';
  signal n_833_1271 : std_logic := '0';
  signal n_933_1152 : std_logic := '0';
  signal n_933_1271 : std_logic := '0';
  signal nPotCarry4 : std_logic := '0';
  signal nPotClk : std_logic := '0';
  signal potCarry4 : std_logic := '0';
  signal potCR : std_logic := '0';
  signal potDump : std_logic := '0';
  signal potEnd : std_logic := '0';
  signal potPreset : std_logic := '0';
  signal potStopped : std_logic := '0';
begin
  PotnLd(6) <= not n_333_1271 after TG;  -- INV @(294,1110)
  nPotPin(6) <= not to_x01(PAD(6)) after TG;  -- INV @(322,1510)
  PotLd(6) <= not n_333_1152 after TG;  -- INV @(333,1087)
  n_333_1152 <= not n_333_1271 after TG;  -- INV @(333,1152)
  dyn_not(s01, nPotPinLat(6) or potStopped, n_333_1271);  -- NOR p1 @(333,1271)
  PotLd(7) <= not n_433_1152 after TG;  -- INV @(433,1087)
  PotnLd(7) <= not n_433_1271 after TG;  -- INV @(394,1110)
  n_433_1152 <= not n_433_1271 after TG;  -- INV @(433,1152)
  dyn_not(s01, nPotPinLat(7) or potStopped, n_433_1271);  -- NOR p1 @(433,1271)
  nPotPin(7) <= not to_x01(PAD(7)) after TG;  -- INV @(422,1510)
  PotnLd(4) <= not n_533_1271 after TG;  -- INV @(494,1110)
  PotLd(4) <= not n_533_1152 after TG;  -- INV @(533,1087)
  n_533_1152 <= not n_533_1271 after TG;  -- INV @(533,1152)
  dyn_not(s01, nPotPinLat(4) or potStopped, n_533_1271);  -- NOR p1 @(533,1271)
  nPotPin(4) <= not to_x01(PAD(4)) after TG;  -- INV @(522,1510)
  PotnLd(5) <= not n_633_1271 after TG;  -- INV @(594,1110)
  nPotPin(5) <= not to_x01(PAD(5)) after TG;  -- INV @(622,1510)
  PotLd(5) <= not n_633_1152 after TG;  -- INV @(633,1087)
  n_633_1152 <= not n_633_1271 after TG;  -- INV @(633,1152)
  dyn_not(s01, nPotPinLat(5) or potStopped, n_633_1271);  -- NOR p1 @(633,1271)
  PotLd(2) <= not n_733_1152 after TG;  -- INV @(733,1087)
  PotnLd(2) <= not n_733_1271 after TG;  -- INV @(694,1110)
  n_733_1152 <= not n_733_1271 after TG;  -- INV @(733,1152)
  dyn_not(s01, nPotPinLat(2) or potStopped, n_733_1271);  -- NOR p1 @(733,1271)
  nPotPin(2) <= not to_x01(PAD(2)) after TG;  -- INV @(722,1510)
  PotnLd(3) <= not n_833_1271 after TG;  -- INV @(794,1110)
  PotLd(3) <= not n_833_1152 after TG;  -- INV @(833,1087)
  n_833_1152 <= not n_833_1271 after TG;  -- INV @(833,1152)
  dyn_not(s01, nPotPinLat(3) or potStopped, n_833_1271);  -- NOR p1 @(833,1271)
  nPotPin(3) <= not to_x01(PAD(3)) after TG;  -- INV @(822,1510)
  PotnLd(0) <= not n_933_1271 after TG;  -- INV @(894,1110)
  nPotPin(0) <= not to_x01(PAD(0)) after TG;  -- INV @(922,1510)
  PotLd(0) <= not n_933_1152 after TG;  -- INV @(933,1087)
  n_933_1152 <= not n_933_1271 after TG;  -- INV @(933,1152)
  dyn_not(s01, nPotPinLat(0) or potStopped, n_933_1271);  -- NOR p1 @(933,1271)
  PotLd(1) <= not n_1033_1152 after TG;  -- INV @(1033,1087)
  PotnLd(1) <= not n_1033_1271 after TG;  -- INV @(994,1110)
  n_1033_1152 <= not n_1033_1271 after TG;  -- INV @(1033,1152)
  dyn_not(s01, nPotPinLat(1) or potStopped, n_1033_1271);  -- NOR p1 @(1033,1271)
  nPotPin(1) <= not to_x01(PAD(1)) after TG;  -- INV @(1022,1510)
  nPotCarry4 <= not potCarry4 after TG;  -- INV @(1218,681)
  dyn_not(s02, Skctls(2) or n_1258_1379, potDump);  -- NOR p2 @(1196,1563)
  dyn_not(s01, potStopped, n_1258_1379);  -- INV p1 @(1258,1379)
  dyn_not(s01, potEnd or potStopped, n_1392_1248);  -- NOR p1 @(1392,1248)
  dyn_not(s02, n_1392_1248 or n_1514_1150, potStopped);  -- NOR p2 @(1392,1333)
  potCR <= not nPotClk after TG;  -- INV @(1482,323)
  dyn_not(s02, n_1622_1107, n_1514_1079);  -- INV p2 @(1514,1079)
  dyn_not(s01, n_1514_1079, n_1514_1150);  -- INV p1 @(1514,1150)
  n_1537_1401 <= not (n_1622_1401 or n_1514_1150) after TG;  -- NOR @(1537,1401)
  dyn_not(s02, Skctls(2) or n_1806_276, nPotClk);  -- NOR p2 @(1627,287)
  dyn_not(s01, n_1622_1178, n_1622_1107);  -- INV p1 @(1622,1107)
  dyn_not(s02, potPreset, n_1622_1178);  -- INV p2 @(1622,1178)
  dyn_not(s01, n_1622_1401, potPreset);  -- INV p1 @(1622,1273)
  n_1622_1401 <= not (AddrW(11) or n_1537_1401) after TG;  -- NOR @(1622,1401)
  n_1806_276 <= not keybClk after TG;  -- INV @(1806,276)
  dyn_not(s01, n_1878_486, n_1807_486);  -- INV p1 @(1807,486)
  n_1829_659 <= not n_1807_486 after TG;  -- INV @(1829,659)
  dyn_not(s02, n_1969_486, n_1878_486);  -- INV p2 @(1878,486)
  dyn_not(s01, n_1946_859, n_1876_859);  -- INV p1 @(1876,859)
  dyn_not(s02, n_2037_859, n_1946_859);  -- INV p2 @(1946,859)
  dyn_not(s01, n_2039_486, n_1969_486);  -- INV p1 @(1969,486)
  dyn_not(s02, n_2130_486, n_2039_486);  -- INV p2 @(2039,486)
  dyn_not(s01, n_2107_859, n_2037_859);  -- INV p1 @(2037,859)
  dyn_not(s01, n_2200_486, n_2130_486);  -- INV p1 @(2130,486)
  dyn_not(s02, n_2198_859, n_2107_859);  -- INV p2 @(2107,859)
  dyn_not(s02, n_2291_486, n_2200_486);  -- INV p2 @(2200,486)
  n_2225_515 <= not n_2291_486 after TG;  -- INV @(2225,515)
  dyn_not(s01, n_2269_859, n_2198_859);  -- INV p1 @(2198,859)
  dyn_not(s01, n_2361_486, n_2291_486);  -- INV p1 @(2291,486)
  dyn_not(s02, n_2359_859, n_2269_859);  -- INV p2 @(2269,859)
  n_2293_888 <= not n_2359_859 after TG;  -- INV @(2293,888)
  dyn_not(s02, n_2452_486, n_2361_486);  -- INV p2 @(2361,486)
  dyn_not(s01, n_2430_859, n_2359_859);  -- INV p1 @(2359,859)
  dyn_not(s02, n_2530_859, n_2430_859);  -- INV p2 @(2430,859)
  dyn_not(s01, n_2523_486, n_2452_486);  -- INV p1 @(2452,486)
  n_2452_1050 <= not (n_1876_859 xor n_2198_859) after TG;  -- XNOR @(2452,1050)
  dyn_not(s02, n_2613_486, n_2523_486);  -- INV p2 @(2523,486)
  dyn_not(s01, n_2628_859, n_2530_859);  -- INV p1 @(2530,859)
  n_2539_1050 <= not n_2452_1050 after TG;  -- INV @(2539,1050)
  dyn_not(s01, n_2656_1224, audClock);  -- INV p1 @(2533,1224)
  dyn_not(s01, n_2684_486, n_2613_486);  -- INV p1 @(2613,486)
  pass(s02, n_2539_1050 or hsyncMatch, l_n_2628_859);  -- NOR p2 @(2628,859)
  n_2628_859 <= not (l_n_2628_859 or Init) after TG;
  dyn_not(s02, audClkSel, n_2656_1224);  -- INV p2 @(2656,1224)
  dyn_not(s02, n_2792_486, n_2684_486);  -- INV p2 @(2684,486)
  n_2718_515 <= not n_2792_486 after TG;  -- INV @(2718,515)
  n_2725_677 <= not (n_1807_486 xor n_1969_486) after TG;  -- XNOR @(2725,677)
  n_2736_1253 <= not sel15Khz after TG;  -- INV @(2736,1253)
  pass(s01, n_2948_497, l_n_2792_486);  -- NOR p1 @(2792,486)
  n_2792_486 <= not (l_n_2792_486 or Init) after TG;
  dyn_not(s02, hsyncMatch, n_2838_999);  -- INV p2 @(2838,999)
  dyn_not(s01, n_2838_999, KHZ64);  -- INV p1 @(2838,1069)
  keybClk <= not HSYNC after TG;  -- INV @(2875,1387)
  dyn_not(s02, khz64Match or n_2725_677, n_2948_497);  -- NOR p2 @(2948,497)
  dyn_not(s02, khz64Match, n_3092_626);  -- INV p2 @(3092,626)
  dyn_not(s01, n_3092_626, HSYNC);  -- INV p1 @(3092,696)

  -- NOR arrays (depletion pull-up, one pull-down transistor per circle)
  potEnd <= not (nPotQ(0) or nPotQ(1) or potQ(2) or nPotQ(3) or nPotQ(4) or potQ(5) or potQ(6) or potQ(7)) after TG;
  khz64Match <= not (n_1829_659 or n_1969_486 or n_2130_486 or n_2225_515 or n_2452_486 or n_2613_486 or n_2718_515) after TG;
  hsyncMatch <= not (n_1876_859 or n_2037_859 or n_2198_859 or n_2293_888 or n_2530_859) after TG;
  potCarry4 <= not (nPotClk or potQ(0) or potQ(1) or potQ(2) or potQ(3)) after TG;

  -- pass transistors
  mux2(n_2736_1253, KHZ64, sel15Khz, HSYNC, audClkSel);  -- @(2736,1196)

  -- numbered cells, and what the script leaves to hand
  -- POT counter
  cnt0 : entity work.cell_23 port map (s01 => s01, s02 => s02, p => potPreset, cr => potCR, ncr => nPotClk, q => potQ(0), nq => nPotQ(0), bor => bor(0), nbor => nbor(0));
  cnt1 : entity work.cell_23 port map (s01 => s01, s02 => s02, p => potPreset, cr => bor(0), ncr => nbor(0), q => potQ(1), nq => nPotQ(1), bor => bor(1), nbor => nbor(1));
  cnt2 : entity work.cell_23 port map (s01 => s01, s02 => s02, p => potPreset, cr => bor(1), ncr => nbor(1), q => potQ(2), nq => nPotQ(2), bor => bor(2), nbor => nbor(2));
  cnt3 : entity work.cell_23 port map (s01 => s01, s02 => s02, p => potPreset, cr => bor(2), ncr => nbor(2), q => potQ(3), nq => nPotQ(3), bor => bor(3), nbor => nbor(3));
  cnt4 : entity work.cell_23 port map (s01 => s01, s02 => s02, p => potPreset, cr => potCarry4, ncr => nPotCarry4, q => potQ(4), nq => nPotQ(4), bor => bor(4), nbor => nbor(4));
  cnt5 : entity work.cell_23 port map (s01 => s01, s02 => s02, p => potPreset, cr => bor(4), ncr => nbor(4), q => potQ(5), nq => nPotQ(5), bor => bor(5), nbor => nbor(5));
  cnt6 : entity work.cell_23 port map (s01 => s01, s02 => s02, p => potPreset, cr => bor(5), ncr => nbor(5), q => potQ(6), nq => nPotQ(6), bor => bor(6), nbor => nbor(6));
  cnt7 : entity work.cell_23 port map (s01 => s01, s02 => s02, p => potPreset, cr => bor(6), ncr => nbor(6), q => potQ(7), nq => nPotQ(7), bor => bor(7), nbor => nbor(7));
  -- POT0-7 (cells 1 and 8: bit p of ALLPOT is the load signal of pot p), pads
  pots : for p in 0 to 7 generate
    bits : for b in 0 to 7 generate
      plain : if b /= p generate
        r : entity work.cell_1 port map (d => nPotQ(b), ld => PotLd(p), nld => PotnLd(p), rd => AddrR(p), q => Dr(b));
      end generate;
      allpot : if b = p generate
        r : entity work.cell_1 port map (d => nPotQ(b), ld => PotLd(p), nld => PotnLd(p), rd => AddrR(p), rdk => AddrR(8), q => Dr(b));  -- cell 8
      end generate;
    end generate;
    lat : entity work.cell_26 port map (s01 => s01, s02 => s02, in_i => nPotPin(p), nq => nPotPinLat(p));
    PAD(p) <= pull_low(potDump);
  end generate;
end architecture;

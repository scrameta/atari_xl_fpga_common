---------------------------------------------------------------------------
-- POKEY reference model, schematic sheet 5: serial port
-- Simulation only. Logic from "ATARI Pokey reconstructed schematics" v1.3 by
-- Jorge Cwik (ijor).
--
-- Made by extract/build.py from the vector data of the PDF (page 6): do not edit.
-- "@(x,y)" is where the gate is drawn, in PDF points on a page of 4000 x 1950.
-- A net without a name on the schematic is n_x_y after the gate that drives it,
-- or has a name from extract/gen.py.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity pokey_decap_sheet5 is
  port (
    s01 : in std_logic;
    s02 : in std_logic;
    Init : in std_logic;
    SID : in std_logic;
    Timer1 : in std_logic;
    Timer2 : in std_logic;
    Timer4 : in std_logic;
    Skctls : in std_logic_vector(7 downto 0);
    Dw : in std_logic_vector(7 downto 0);
    AddrR : in std_logic_vector(15 downto 0);
    AddrW : in std_logic_vector(15 downto 0);
    nAddrW : in std_logic_vector(15 downto 0);
    setFramerr : out std_logic := '0';
    setSdiCompl : out std_logic := '0';
    setSdoCompl : out std_logic := '0';
    sdoFinish : out std_logic := '0';
    siDelay : out std_logic := '0';
    sdiBusy : out std_logic := '0';
    resyncSerClk : out std_logic := '0';
    resyncTwoTones : out std_logic := '0';
    Dr : inout std_logic_vector(7 downto 0);
    SOD : inout std_logic;
    BCLK : inout std_logic;
    OCLK : inout std_logic
  );
end entity;

architecture decap of pokey_decap_sheet5 is
  signal ssi : std_logic_vector(8 downto 0) := (others => '0');
  signal sso : std_logic_vector(8 downto 0) := (others => '0');
  signal serout : std_logic_vector(7 downto 0) := (others => '0');
  signal sdiRow : std_logic_vector(4 downto 0) := (others => '0');
  signal sdoRow : std_logic_vector(2 downto 0) := (others => '0');
  signal bclkPull : std_logic := '0';
  signal l_bclkPull : std_logic := '0';
  signal l_n_970_1247 : std_logic := '0';
  signal l_ssiRec : std_logic := '0';
  signal l_ssoRec : std_logic := '0';
  signal n_1018_1654 : std_logic := '0';
  signal n_1050_1084 : std_logic := '0';
  signal n_105_195 : std_logic := '0';
  signal n_1133_1808 : std_logic := '0';
  signal n_1148_1236 : std_logic := '0';
  signal n_1257_1653 : std_logic := '0';
  signal n_1257_1797 : std_logic := '0';
  signal n_1259_1236 : std_logic := '0';
  signal n_1392_1726 : std_logic := '0';
  signal n_1524_1726 : std_logic := '0';
  signal n_1533_1494 : std_logic := '0';
  signal n_1624_1494 : std_logic := '0';
  signal n_1695_1494 : std_logic := '0';
  signal n_1706_1726 : std_logic := '0';
  signal n_1783_1156 : std_logic := '0';
  signal n_1854_1156 : std_logic := '0';
  signal n_1925_1156 : std_logic := '0';
  signal n_1989_340 : std_logic := '0';
  signal n_1989_410 : std_logic := '0';
  signal n_1989_591 : std_logic := '0';
  signal n_203_1589 : std_logic := '0';
  signal n_205_195 : std_logic := '0';
  signal n_2327_1086 : std_logic := '0';
  signal n_2497_934 : std_logic := '0';
  signal n_2677_815 : std_logic := '0';
  signal n_2747_786 : std_logic := '0';
  signal n_2895_775 : std_logic := '0';
  signal n_3003_775 : std_logic := '0';
  signal n_3058_1418 : std_logic := '0';
  signal n_3058_1525 : std_logic := '1';
  signal n_3143_1525 : std_logic := '0';
  signal n_3151_767 : std_logic := '0';
  signal n_3429_1295 : std_logic := '0';
  signal n_343_1589 : std_logic := '0';
  signal n_3572_259 : std_logic := '0';
  signal n_3924_340 : std_logic := '0';
  signal n_3924_410 : std_logic := '0';
  signal n_3924_591 : std_logic := '0';
  signal n_3924_702 : std_logic := '0';
  signal n_3924_792 : std_logic := '0';
  signal n_3924_885 : std_logic := '0';
  signal n_413_1589 : std_logic := '0';
  signal n_537_767 : std_logic := '0';
  signal n_614_1623 : std_logic := '0';
  signal n_622_1523 : std_logic := '0';
  signal n_625_767 : std_logic := '0';
  signal n_700_1652 : std_logic := '0';
  signal n_784_1419 : std_logic := '0';
  signal n_794_704 : std_logic := '0';
  signal n_815_1348 : std_logic := '1';
  signal n_970_1247 : std_logic := '0';
  signal nFramerr : std_logic := '0';
  signal noSdiErr : std_logic := '0';
  signal nSdiClkDly : std_logic := '0';
  signal nSdiLoad : std_logic := '0';
  signal nSdoClock : std_logic := '0';
  signal nTimer2 : std_logic := '0';
  signal nTimer4 : std_logic := '0';
  signal oclkPull : std_logic := '0';
  signal preSdiSet : std_logic := '0';
  signal preSdoLoad : std_logic := '0';
  signal rstTmrDiv : std_logic := '0';
  signal sd1D1 : std_logic := '0';
  signal sdiClkDly : std_logic := '0';
  signal sdiClock : std_logic := '0';
  signal sdiCompl : std_logic := '0';
  signal sdiLoad : std_logic := '0';
  signal sdinStartBit : std_logic := '0';
  signal sdiQ1 : std_logic := '0';
  signal sdiStopBit : std_logic := '0';
  signal sdoClock : std_logic := '0';
  signal sdoD1 : std_logic := '0';
  signal sdoDloaded : std_logic := '0';
  signal sdonShftEn : std_logic := '0';
  signal sdoQ1 : std_logic := '0';
  signal serInClkSel : std_logic := '0';
  signal serOutClkA : std_logic := '0';
  signal serOutClkB : std_logic := '0';
  signal sidIn : std_logic := '0';
  signal sodPull : std_logic := '0';
  signal sodSel : std_logic := '0';
  signal ssiLast : std_logic := '0';
  signal ssiRec : std_logic := '0';
  signal ssiSet : std_logic := '0';
  signal ssiShft : std_logic := '0';
  signal ssiStopB : std_logic := '0';
  signal ssiTransf : std_logic := '0';
  signal ssoAllZero : std_logic := '0';
  signal ssoEmpty : std_logic := '0';
  signal ssoLoad : std_logic := '0';
  signal ssoQ : std_logic := '0';
  signal ssoRec : std_logic := '0';
  signal ssoShft : std_logic := '0';
  signal ssoTransfer : std_logic := '0';
  signal t2Q : std_logic := '0';
  signal t4Q : std_logic := '0';
  signal togdTmr4 : std_logic := '0';
  signal togldTmr2 : std_logic := '0';
  signal twoTone1 : std_logic := '0';
  signal twoTone2 : std_logic := '0';
  signal twoToneSel : std_logic := '0';
begin
  n_105_195 <= not to_x01(SID) after TG;  -- INV @(105,195)
  dyn_not(s02, n_105_195, n_205_195);  -- INV p2 @(205,195)
  n_203_1589 <= not to_x01(BCLK) after TG;  -- INV @(203,1589)
  nTimer4 <= not Timer4 after TG;  -- INV @(181,1738)
  nTimer2 <= not Timer2 after TG;  -- INV @(181,1889)
  dyn_not(s01, n_205_195, siDelay);  -- INV p1 @(272,195)
  sidIn <= not siDelay after TG;  -- INV @(382,145)
  pass(s01, n_700_1652, l_bclkPull);  -- NOR p1 @(354,1490)
  bclkPull <= not (l_bclkPull or Skctls(4) or n_622_1523) after TG;
  dyn_not(s02, n_203_1589, n_343_1589);  -- INV p2 @(343,1589)
  setFramerr <= not n_537_767 after TG;  -- INV @(426,767)
  dyn_not(s01, n_343_1589, n_413_1589);  -- INV p1 @(413,1589)
  togdTmr4 <= not t4Q after TG;  -- INV @(394,1708)
  rstTmrDiv <= not (Skctls(6) or n_614_1623) after TG;  -- NOR @(442,1797)
  togldTmr2 <= not t2Q after TG;  -- INV @(393,1860)
  dyn_not(s01, n_625_767, n_537_767);  -- INV p1 @(537,767)
  dyn_not(s02, nSdiClkDly or nFramerr, n_625_767);  -- NOR p2 @(625,767)
  n_622_1523 <= not (Skctls(4) or Skctls(5)) after TG;  -- NOR @(622,1523)
  n_614_1623 <= not n_622_1523 after TG;  -- INV @(614,1623)
  dyn_not(s01, nSdiLoad, setSdiCompl);  -- INV p1 @(675,848)
  dyn_not(s02, serInClkSel, n_700_1652);  -- INV p2 @(700,1652)
  dyn_not(s01, ssiStopB, n_794_704);  -- INV p1 @(794,704)
  n_784_1419 <= not Skctls(4) after TG;  -- INV @(784,1419)
  resyncSerClk <= not (n_784_1419 or n_815_1348 or n_970_1247) after TG;  -- NOR @(815,1263)
  n_815_1348 <= not (n_1050_1084 or resyncSerClk) after TG;  -- NOR @(815,1348)
  sdiStopBit <= not n_794_704 after TG;  -- INV @(885,704)
  pass(s02, n_1148_1236, l_n_970_1247);  -- NOR p2 @(970,1247)
  n_970_1247 <= not (l_n_970_1247 or n_1259_1236) after TG;
  n_1018_1654 <= not Skctls(5) after TG;  -- INV @(1018,1654)
  dyn_not(s02, nSdiClkDly or noSdiErr, n_1050_1084);  -- NOR p2 @(1050,1084)
  dyn_not(s01, n_1259_1236, n_1148_1236);  -- INV p1 @(1148,1236)
  n_1133_1808 <= not Skctls(6) after TG;  -- INV @(1133,1808)
  dyn_not(s01, ssiLast, sdinStartBit);  -- INV p1 @(1194,704)
  nSdiClkDly <= not sdiClkDly after TG;  -- INV @(1199,1074)
  dyn_not(s02, siDelay, n_1259_1236);  -- INV p2 @(1259,1236)
  n_1257_1653 <= not (Skctls(6) or serOutClkA) after TG;  -- NOR @(1257,1653)
  n_1257_1797 <= not (n_1133_1808 or serOutClkB) after TG;  -- NOR @(1257,1797)
  dyn_not(s02, n_1257_1653 or n_1257_1797, n_1392_1726);  -- NOR p2 @(1392,1726)
  n_1524_1726 <= not n_1392_1726 after TG;  -- INV @(1524,1726)
  nSdiLoad <= not sdiLoad after TG;  -- INV @(1580,356)
  n_1533_1494 <= not n_700_1652 after TG;  -- INV @(1533,1494)
  dyn_not(s02, nSdiClkDly or sdiCompl, sdiLoad);  -- NOR p2 @(1634,663)
  dyn_not(s01, n_1533_1494, n_1624_1494);  -- INV p1 @(1624,1494)
  dyn_not(s01, n_1524_1726, oclkPull);  -- INV p1 @(1615,1726)
  dyn_not(s02, n_1624_1494, n_1695_1494);  -- INV p2 @(1695,1494)
  dyn_not(s02, oclkPull, n_1706_1726);  -- INV p2 @(1706,1726)
  dyn_not(s02, nSdiClkDly or preSdiSet, ssiSet);  -- NOR p2 @(1714,663)
  dyn_not(s01, n_1783_1156, sdiClkDly);  -- INV p1 @(1713,1156)
  dyn_not(s02, n_1854_1156, n_1783_1156);  -- INV p2 @(1783,1156)
  pass(s02, n_1989_340 or sdiClock or ssiShft, l_ssiRec);  -- NOR p2 @(1868,259)
  ssiRec <= not (l_ssiRec or ssiSet) after TG;
  dyn_not(s02, sdiClock or ssiShft, ssiTransf);  -- NOR p2 @(1868,353)
  dyn_not(s01, n_1925_1156, n_1854_1156);  -- INV p1 @(1854,1156)
  dyn_not(s01, n_700_1652 or n_1695_1494, sdiClock);  -- NOR p1 @(1833,1505)
  dyn_not(s01, n_1706_1726 or n_1392_1726, sdoClock);  -- NOR p1 @(1844,1714)
  dyn_not(s02, n_1989_340, n_1925_1156);  -- INV p2 @(1925,1156)
  dyn_not(s01, n_1989_410, n_1989_340);  -- INV p1 @(1989,340)
  dyn_not(s02, ssiShft, n_1989_410);  -- INV p2 @(1989,410)
  dyn_not(s01, n_1989_591, ssiShft);  -- INV p1 @(1989,521)
  dyn_not(s02, sdiClock, n_1989_591);  -- INV p2 @(1989,591)
  dyn_not(s02, Skctls(7) or n_3572_259, n_2327_1086);  -- NOR p2 @(2327,1086)
  resyncTwoTones <= not (n_2497_934 or n_3151_767) after TG;  -- NOR @(2628,607)
  n_2677_815 <= not n_2497_934 after TG;  -- INV @(2677,815)
  dyn_not(s01, twoToneSel, n_2747_786);  -- INV p1 @(2747,786)
  nSdoClock <= not sdoClock after TG;  -- INV @(2816,1283)
  dyn_not(s02, n_2747_786 or n_3151_767, n_2895_775);  -- NOR p2 @(2895,775)
  n_3003_775 <= not n_2895_775 after TG;  -- INV @(3003,775)
  dyn_not(s01, n_3058_1418, sdoDloaded);  -- INV p1 @(3058,1347)
  dyn_not(s02, n_3058_1525, n_3058_1418);  -- INV p2 @(3058,1418)
  n_3058_1525 <= not (AddrW(13) or n_3143_1525) after TG;  -- NOR @(3058,1525)
  n_3143_1525 <= not (Init or n_3058_1525 or setSdoCompl) after TG;  -- NOR @(3143,1525)
  n_3151_767 <= not Skctls(3) after TG;  -- INV @(3151,767)
  dyn_not(s01, sodSel, sodPull);  -- INV p1 @(3221,737)
  dyn_not(s01, ssoAllZero, ssoEmpty);  -- INV p1 @(3339,940)
  dyn_not(s01, ssoLoad, n_3429_1295);  -- INV p1 @(3429,1295)
  setSdoCompl <= not n_3429_1295 after TG;  -- INV @(3531,1295)
  dyn_not(s01, ssoQ, n_3572_259);  -- INV p1 @(3572,259)
  dyn_not(s02, nSdoClock or preSdoLoad, ssoLoad);  -- NOR p2 @(3649,885)
  pass(s02, n_3924_702 or n_3924_340 or ssoShft, l_ssoRec);  -- NOR p2 @(3803,259)
  ssoRec <= not (l_ssoRec or ssoLoad) after TG;
  dyn_not(s02, n_3924_702 or ssoShft, ssoTransfer);  -- NOR p2 @(3803,353)
  dyn_not(s01, n_3924_410, n_3924_340);  -- INV p1 @(3924,340)
  dyn_not(s02, ssoShft, n_3924_410);  -- INV p2 @(3924,410)
  dyn_not(s01, n_3924_591, ssoShft);  -- INV p1 @(3924,521)
  dyn_not(s02, n_3924_702, n_3924_591);  -- INV p2 @(3924,591)
  n_3924_702 <= not n_3924_792 after TG;  -- INV @(3924,702)
  dyn_not(s01, n_3924_885, n_3924_792);  -- INV p1 @(3924,792)
  dyn_not(s02, nSdoClock or sdonShftEn, n_3924_885);  -- NOR p2 @(3924,885)

  -- NOR arrays (depletion pull-up, one pull-down transistor per circle)
  ssoAllZero <= not (sso(8) or sso(7) or sso(6) or sso(5) or sso(4) or sso(3) or sso(2) or sso(1) or sso(0)) after TG;

  -- pass transistors
  mux2(n_622_1523, n_413_1589, n_614_1623, togdTmr4, serInClkSel);  -- @(614,1604)
  mux2(n_1018_1654, n_413_1589, Skctls(5), togdTmr4, serOutClkA);  -- @(931,1600)
  mux2(n_1018_1654, togdTmr4, Skctls(5), togldTmr2, serOutClkB);  -- @(931,1718)
  mux2(n_2677_815, n_3003_775, n_2497_934, n_2895_775, twoToneSel);  -- @(2677,759)
  mux2(n_3151_767, n_2327_1086, Skctls(3), n_3003_775, sodSel);  -- @(3151,710)

  -- numbered cells, and what the script leaves to hand
  SOD  <= pull_low(sodPull);
  BCLK <= pull_low(bclkPull);
  OCLK <= pull_low(oclkPull);

  -- serial input shift register and SERIN
  ssiStop : entity work.cell_15 port map (d => sidIn, sh => ssiShft, tr => ssiTransf, rec => ssiRec, q => ssiStopB);  -- cell 25
  ssi(8) <= ssiStopB;
  sin : for b in 0 to 7 generate
    sr : entity work.cell_15 port map (d => ssi(b+1), sh => ssiShft, tr => ssiTransf, rec => ssiRec, load => ssiSet, lin => '1', q => ssi(b));  -- cell 17
    r  : entity work.cell_1 port map (d => ssi(b), ld => sdiLoad, nld => nSdiLoad, rd => AddrR(13), q => Dr(b));
  end generate;
  ssiStart : entity work.cell_15 port map (d => ssi(0), sh => ssiShft, tr => ssiTransf, rec => ssiRec, load => ssiSet, lin => '1', q => ssiLast);  -- cell 17

  -- SEROUT and the serial output shift register
  sso8 : entity work.cell_15 port map (d => '0', sh => ssoShft, tr => ssoTransfer, rec => ssoRec, load => ssoLoad, lin => '1', q => sso(8));  -- cell 17
  sout : for b in 0 to 7 generate
    r  : entity work.cell_5_12 port map (d => Dw(b), ld => AddrW(13), nld => nAddrW(13), q => serout(b));
    sr : entity work.cell_15 port map (d => sso(b+1), sh => ssoShft, tr => ssoTransfer, rec => ssoRec, load => ssoLoad, lin => serout(b), q => sso(b));
  end generate;
  ssoStart : entity work.cell_15 port map (d => sso(0), sh => ssoShft, tr => ssoTransfer, rec => ssoRec, load => ssoLoad, lin => '0', q => ssoQ);  -- cell 16

  -- Two-tone: the 2 in the gate clocks the timers but not the data (X on the schematic)
  pass(s02, Timer1, twoTone1);
  pass(s02, Timer2, twoTone2);
  n_2497_934 <= not (twoTone2 or (twoTone1 and n_2327_1086)) after TG;

  -- bit clock dividers
  div4 : entity work.cell_2 port map (s01 => s01, s02 => s02, d => togdTmr4, ld => Timer4, nld => nTimer4, p => resyncSerClk, r => rstTmrDiv, q => t4Q);
  div2 : entity work.cell_2 port map (s01 => s01, s02 => s02, d => togldTmr2, ld => Timer2, nld => nTimer2, r => rstTmrDiv, q => t2Q);

  -- serial data in PLA (sheet of cells)
  sdiff : entity work.cell_2 port map (s01 => s01, s02 => s02, d => sd1D1, ld => sdiClkDly, nld => nSdiClkDly, p => Init, q => sdiQ1);
  sdiBusy <= not sdiQ1 after TG;
  sdiRow(0) <= not (sdiStopBit or not sdiQ1) after TG;
  sdiRow(1) <= not (sdinStartBit or sdiQ1) after TG;
  sdiRow(2) <= not (not sdiStopBit or not sdinStartBit or sdiQ1) after TG;
  sdiRow(3) <= not (sdiStopBit or not sdinStartBit or sdiQ1) after TG;
  sdiRow(4) <= not (not sdiStopBit or not sdiQ1) after TG;
  nFramerr <= not sdiRow(3) after TG;
  sdiCompl <= not (sdiRow(2) or sdiRow(3)) after TG;
  sd1D1 <= not (sdiRow(0) or sdiRow(1)) after TG;
  preSdiSet <= not sdiRow(0) after TG;
  noSdiErr <= not (sdiRow(2) or sdiRow(4)) after TG;

  -- serial data out PLA (sheet of cells)
  sdoff : entity work.cell_2 port map (s01 => s01, s02 => s02, d => sdoD1, ld => sdoClock, nld => nSdoClock, p => Init, q => sdoQ1);
  sdoFinish <= not sdoQ1 after TG;
  sdoRow(0) <= not (not sdoQ1 or sdoDloaded) after TG;
  sdoRow(1) <= not (sdoQ1 or not ssoEmpty) after TG;
  sdoRow(2) <= not (sdoDloaded or ssoEmpty) after TG;
  sdoD1 <= not (sdoRow(0) or sdoRow(1) or sdoRow(2)) after TG;
  sdonShftEn <= not sdoRow(1) after TG;
  preSdoLoad <= not (sdoRow(0) or sdoRow(2)) after TG;
end architecture;

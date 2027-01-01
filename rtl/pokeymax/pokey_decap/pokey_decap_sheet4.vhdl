---------------------------------------------------------------------------
-- POKEY reference model, schematic sheet 4: polynomial counters, timers and audio
-- Simulation only. Logic from "ATARI Pokey reconstructed schematics" v1.3 by
-- Jorge Cwik (ijor).
--
-- Made by extract/build.py from the vector data of the PDF (page 5): do not edit.
-- "@(x,y)" is where the gate is drawn, in PDF points on a page of 5000 x 2500.
-- A net without a name on the schematic is n_x_y after the gate that drives it,
-- or has a name from extract/gen.py.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity pokey_decap_sheet4 is
  port (
    s01 : in std_logic;
    s02 : in std_logic;
    Init : in std_logic;
    audClock : in std_logic;
    resyncTwoTones : in std_logic;
    resyncSerClk : in std_logic;
    Dw : in std_logic_vector(7 downto 0);
    AddrR : in std_logic_vector(15 downto 0);
    AddrW : in std_logic_vector(15 downto 0);
    nAddrW : in std_logic_vector(15 downto 0);
    sel15Khz : out std_logic := '0';
    Timer1 : out std_logic := '0';
    Timer2 : out std_logic := '0';
    Timer4 : out std_logic := '0';
    AUD1 : out std_logic_vector(3 downto 0) := (others => '0');
    AUD2 : out std_logic_vector(3 downto 0) := (others => '0');
    AUD3 : out std_logic_vector(3 downto 0) := (others => '0');
    AUD4 : out std_logic_vector(3 downto 0) := (others => '0');
    Dr : inout std_logic_vector(7 downto 0)
  );
end entity;

architecture decap of pokey_decap_sheet4 is
  signal rand : std_logic_vector(7 downto 0) := (others => '0');
  signal bor1 : std_logic_vector(7 downto 0) := (others => '0');
  signal nbor1 : std_logic_vector(7 downto 0) := (others => '0');
  signal nVol1 : std_logic_vector(3 downto 0) := (others => '0');
  signal bor2 : std_logic_vector(7 downto 0) := (others => '0');
  signal nbor2 : std_logic_vector(7 downto 0) := (others => '0');
  signal nVol2 : std_logic_vector(3 downto 0) := (others => '0');
  signal bor3 : std_logic_vector(7 downto 0) := (others => '0');
  signal nbor3 : std_logic_vector(7 downto 0) := (others => '0');
  signal nVol3 : std_logic_vector(3 downto 0) := (others => '0');
  signal bor4 : std_logic_vector(7 downto 0) := (others => '0');
  signal nbor4 : std_logic_vector(7 downto 0) := (others => '0');
  signal nVol4 : std_logic_vector(3 downto 0) := (others => '0');
  signal audc1_4 : std_logic := '0';
  signal audc1_5 : std_logic := '0';
  signal audc1_6 : std_logic := '0';
  signal audc1_7 : std_logic := '0';
  signal audc2_4 : std_logic := '0';
  signal audc2_5 : std_logic := '0';
  signal audc2_6 : std_logic := '0';
  signal audc2_7 : std_logic := '0';
  signal audc3_4 : std_logic := '0';
  signal audc3_5 : std_logic := '0';
  signal audc3_6 : std_logic := '0';
  signal audc3_7 : std_logic := '0';
  signal audc4_4 : std_logic := '0';
  signal audc4_5 : std_logic := '0';
  signal audc4_6 : std_logic := '0';
  signal audc4_7 : std_logic := '0';
  signal audMix1 : std_logic := '0';
  signal audMix2 : std_logic := '0';
  signal audOut1 : std_logic := '0';
  signal audOut2 : std_logic := '0';
  signal audOut3 : std_logic := '0';
  signal audOut4 : std_logic := '0';
  signal ch2Bits16 : std_logic := '0';
  signal ch4Bits16 : std_logic := '0';
  signal clk2Sel : std_logic := '0';
  signal clk4Sel : std_logic := '0';
  signal cntr1Ld : std_logic := '0';
  signal cntr2Ld : std_logic := '0';
  signal cntr3Ld : std_logic := '0';
  signal cntr4Ld : std_logic := '0';
  signal CR1 : std_logic := '0';
  signal CR2 : std_logic := '0';
  signal CR3 : std_logic := '0';
  signal CR4 : std_logic := '0';
  signal disHiFltr1 : std_logic := '0';
  signal disHiFltr2 : std_logic := '0';
  signal enFastClk1 : std_logic := '0';
  signal enFastClk3 : std_logic := '0';
  signal hpLd1 : std_logic := '0';
  signal hpLd2 : std_logic := '0';
  signal hpQ1 : std_logic := '0';
  signal hpQ2 : std_logic := '0';
  signal l_n_244_337 : std_logic := '0';
  signal l_n_431_618 : std_logic := '0';
  signal l_nAudOut1 : std_logic := '0';
  signal l_nAudOut2 : std_logic := '0';
  signal l_nAudOut3 : std_logic := '0';
  signal l_nAudOut4 : std_logic := '0';
  signal l_underflow1 : std_logic := '0';
  signal l_underflow2 : std_logic := '0';
  signal l_underflow3 : std_logic := '0';
  signal l_underflow4 : std_logic := '0';
  signal n_1000_795 : std_logic := '0';
  signal n_105_152 : std_logic := '0';
  signal n_105_348 : std_logic := '0';
  signal n_1067_544 : std_logic := '0';
  signal n_1138_544 : std_logic := '0';
  signal n_1160_795 : std_logic := '0';
  signal n_1184_865 : std_logic := '0';
  signal n_1187_410 : std_logic := '0';
  signal n_1209_544 : std_logic := '0';
  signal n_1279_544 : std_logic := '0';
  signal n_1307_643 : std_logic := '0';
  signal n_1332_795 : std_logic := '0';
  signal n_1350_544 : std_logic := '0';
  signal n_1377_643 : std_logic := '0';
  signal n_1420_544 : std_logic := '0';
  signal n_1448_643 : std_logic := '0';
  signal n_1489_806 : std_logic := '0';
  signal n_1491_544 : std_logic := '0';
  signal n_1519_643 : std_logic := '0';
  signal n_1561_544 : std_logic := '0';
  signal n_1843_1972 : std_logic := '0';
  signal n_1843_964 : std_logic := '0';
  signal n_184_212 : std_logic := '0';
  signal n_185_408 : std_logic := '0';
  signal n_1869_1317 : std_logic := '0';
  signal n_1869_312 : std_logic := '0';
  signal n_1899_2324 : std_logic := '0';
  signal n_1899_2404 : std_logic := '0';
  signal n_1910_2215 : std_logic := '0';
  signal n_196_795 : std_logic := '0';
  signal n_1990_2324 : std_logic := '0';
  signal n_1990_2404 : std_logic := '0';
  signal n_2001_2215 : std_logic := '0';
  signal n_2017_1583 : std_logic := '0';
  signal n_2018_573 : std_logic := '0';
  signal n_2026_1434 : std_logic := '0';
  signal n_2026_429 : std_logic := '0';
  signal n_2052_1926 : std_logic := '0';
  signal n_2052_918 : std_logic := '0';
  signal n_2249_2139 : std_logic := '0';
  signal n_2249_2220 : std_logic := '0';
  signal n_2339_2234 : std_logic := '0';
  signal n_2424_2234 : std_logic := '1';
  signal n_243_141 : std_logic := '0';
  signal n_244_337 : std_logic := '0';
  signal n_311_141 : std_logic := '0';
  signal n_311_337 : std_logic := '0';
  signal n_315_618 : std_logic := '0';
  signal n_3176_1633 : std_logic := '0';
  signal n_3176_624 : std_logic := '0';
  signal n_3346_1207 : std_logic := '0';
  signal n_3346_1287 : std_logic := '0';
  signal n_3346_1711 : std_logic := '0';
  signal n_3346_1791 : std_logic := '0';
  signal n_3346_2166 : std_logic := '0';
  signal n_3346_704 : std_logic := '0';
  signal n_3346_784 : std_logic := '0';
  signal n_357_795 : std_logic := '0';
  signal n_3609_1168 : std_logic := '0';
  signal n_3609_1239 : std_logic := '0';
  signal n_3609_1682 : std_logic := '0';
  signal n_3609_1753 : std_logic := '0';
  signal n_3609_2166 : std_logic := '0';
  signal n_3609_693 : std_logic := '0';
  signal n_3609_763 : std_logic := '0';
  signal n_3683_1168 : std_logic := '0';
  signal n_3683_1239 : std_logic := '0';
  signal n_3683_1682 : std_logic := '0';
  signal n_3683_1753 : std_logic := '0';
  signal n_3683_2166 : std_logic := '0';
  signal n_3683_693 : std_logic := '0';
  signal n_3683_763 : std_logic := '0';
  signal n_3791_1076 : std_logic := '0';
  signal n_3791_1579 : std_logic := '0';
  signal n_3791_2083 : std_logic := '0';
  signal n_3791_575 : std_logic := '0';
  signal n_382_141 : std_logic := '0';
  signal n_382_337 : std_logic := '0';
  signal n_3900_1056 : std_logic := '0';
  signal n_3900_1559 : std_logic := '0';
  signal n_3900_2063 : std_logic := '0';
  signal n_3900_555 : std_logic := '0';
  signal n_3934_1465 : std_logic := '0';
  signal n_3934_1969 : std_logic := '0';
  signal n_3934_461 : std_logic := '0';
  signal n_3934_962 : std_logic := '0';
  signal n_4021_1465 : std_logic := '0';
  signal n_4021_1969 : std_logic := '0';
  signal n_4021_461 : std_logic := '0';
  signal n_4021_962 : std_logic := '0';
  signal n_4150_1429 : std_logic := '0';
  signal n_4150_1933 : std_logic := '0';
  signal n_4150_425 : std_logic := '0';
  signal n_4150_926 : std_logic := '0';
  signal n_4235_1032 : std_logic := '0';
  signal n_4235_1465 : std_logic := '0';
  signal n_4235_1535 : std_logic := '0';
  signal n_4235_1969 : std_logic := '0';
  signal n_4235_2039 : std_logic := '0';
  signal n_4235_461 : std_logic := '0';
  signal n_4235_531 : std_logic := '0';
  signal n_4235_962 : std_logic := '0';
  signal n_431_618 : std_logic := '0';
  signal n_452_141 : std_logic := '0';
  signal n_453_337 : std_logic := '0';
  signal n_4698_477 : std_logic := '0';
  signal n_4698_978 : std_logic := '0';
  signal n_518_795 : std_logic := '0';
  signal n_523_141 : std_logic := '0';
  signal n_523_337 : std_logic := '0';
  signal n_607_555 : std_logic := '0';
  signal n_607_624 : std_logic := '0';
  signal n_607_720 : std_logic := '0';
  signal n_614_141 : std_logic := '0';
  signal n_614_337 : std_logic := '0';
  signal n_678_795 : std_logic := '0';
  signal n_685_337 : std_logic := '0';
  signal n_755_337 : std_logic := '0';
  signal n_785_544 : std_logic := '0';
  signal n_785_613 : std_logic := '0';
  signal n_785_672 : std_logic := '0';
  signal n_826_337 : std_logic := '0';
  signal n_839_795 : std_logic := '0';
  signal n_856_544 : std_logic := '0';
  signal n_856_613 : std_logic := '0';
  signal n_926_544 : std_logic := '0';
  signal n_997_544 : std_logic := '0';
  signal nAudOut1 : std_logic := '0';
  signal nAudOut2 : std_logic := '0';
  signal nAudOut3 : std_logic := '0';
  signal nAudOut4 : std_logic := '0';
  signal nBorrow1 : std_logic := '0';
  signal nBorrow2 : std_logic := '0';
  signal nBorrow3 : std_logic := '0';
  signal nBorrow4 : std_logic := '0';
  signal nCR1 : std_logic := '0';
  signal nCR2 : std_logic := '0';
  signal nCR3 : std_logic := '0';
  signal nCR4 : std_logic := '0';
  signal noiseSel1 : std_logic := '0';
  signal noiseSel2 : std_logic := '0';
  signal noiseSel3 : std_logic := '0';
  signal noiseSel4 : std_logic := '0';
  signal nTimer1 : std_logic := '0';
  signal nTimer2 : std_logic := '0';
  signal nTimer3 : std_logic := '0';
  signal nTimer4 : std_logic := '0';
  signal nUnderflow1 : std_logic := '0';
  signal nUnderflow2 : std_logic := '0';
  signal nUnderflow3 : std_logic := '0';
  signal nUnderflow4 : std_logic := '0';
  signal poly17Out : std_logic := '0';
  signal poly4Out : std_logic := '0';
  signal poly5Gate1 : std_logic := '0';
  signal poly5Gate2 : std_logic := '0';
  signal poly5Gate3 : std_logic := '0';
  signal poly5Gate4 : std_logic := '0';
  signal poly5Out : std_logic := '0';
  signal reload12 : std_logic := '0';
  signal reload34 : std_logic := '0';
  signal reloadSel12 : std_logic := '0';
  signal reloadSel34 : std_logic := '0';
  signal resyncTimers : std_logic := '0';
  signal rstAudPhase : std_logic := '0';
  signal sel9bitPoly : std_logic := '0';
  signal Timer3 : std_logic := '0';
  signal underflow1 : std_logic := '0';
  signal underflow2 : std_logic := '0';
  signal underflow3 : std_logic := '0';
  signal underflow4 : std_logic := '0';
begin
  dyn_not(s02, n_184_212, n_105_152);  -- INV p2 @(105,152)
  dyn_not(s02, n_185_408, n_105_348);  -- INV p2 @(105,348)
  n_184_212 <= not (n_523_141 xor poly4Out) after TG;  -- XNOR @(184,212)
  n_185_408 <= not (n_826_337 xor n_523_337) after TG;  -- XNOR @(185,408)
  dyn_not(s02, rand(7), n_196_795);  -- INV p2 @(196,795)
  dyn_not(s01, Init or n_105_152, n_243_141);  -- NOR p1 @(243,141)
  pass(s01, n_105_348, l_n_244_337);  -- NOR p1 @(244,337)
  n_244_337 <= not (l_n_244_337 or Init) after TG;
  dyn_not(s01, n_315_618, rand(7));  -- INV p1 @(244,618)
  dyn_not(s01, n_196_795, rand(6));  -- INV p1 @(267,795)
  dyn_not(s02, n_243_141, n_311_141);  -- INV p2 @(311,141)
  dyn_not(s02, n_244_337, n_311_337);  -- INV p2 @(311,337)
  dyn_not(s02, n_431_618, n_315_618);  -- INV p2 @(315,618)
  dyn_not(s01, n_311_141, n_382_141);  -- INV p1 @(382,141)
  dyn_not(s01, n_311_337, n_382_337);  -- INV p1 @(382,337)
  dyn_not(s02, rand(6), n_357_795);  -- INV p2 @(357,795)
  pass(s01, n_607_720 or n_607_624 or n_607_555, l_n_431_618);  -- NOR p1 @(431,618)
  n_431_618 <= not (l_n_431_618 or Init) after TG;
  dyn_not(s01, n_357_795, rand(5));  -- INV p1 @(428,795)
  dyn_not(s02, n_382_141, n_452_141);  -- INV p2 @(452,141)
  dyn_not(s02, n_382_337, n_453_337);  -- INV p2 @(453,337)
  dyn_not(s01, n_452_141, n_523_141);  -- INV p1 @(523,141)
  dyn_not(s01, n_453_337, n_523_337);  -- INV p1 @(523,337)
  dyn_not(s02, rand(5), n_518_795);  -- INV p2 @(518,795)
  dyn_not(s02, n_523_141, n_614_141);  -- INV p2 @(614,141)
  dyn_not(s02, n_523_337, n_614_337);  -- INV p2 @(614,337)
  dyn_not(s02, n_785_544 or sel9bitPoly, n_607_555);  -- NOR p2 @(607,555)
  dyn_not(s02, n_785_613 or n_785_672, n_607_624);  -- NOR p2 @(607,624)
  dyn_not(s02, n_785_672 or n_1489_806, n_607_720);  -- NOR p2 @(607,720)
  dyn_not(s01, n_518_795, rand(4));  -- INV p1 @(588,795)
  dyn_not(s01, n_614_141, poly4Out);  -- INV p1 @(684,141)
  dyn_not(s01, n_614_337, n_685_337);  -- INV p1 @(685,337)
  dyn_not(s02, rand(4), n_678_795);  -- INV p2 @(678,795)
  dyn_not(s01, n_678_795, rand(3));  -- INV p1 @(749,795)
  dyn_not(s02, n_685_337, n_755_337);  -- INV p2 @(755,337)
  dyn_not(s01, n_856_544, n_785_544);  -- INV p1 @(785,544)
  dyn_not(s01, n_856_613, n_785_613);  -- INV p1 @(785,613)
  n_785_672 <= not sel9bitPoly after TG;  -- INV @(785,672)
  dyn_not(s01, n_755_337, n_826_337);  -- INV p1 @(826,337)
  dyn_not(s02, n_926_544, n_856_544);  -- INV p2 @(856,544)
  dyn_not(s02, sel9bitPoly, n_856_613);  -- INV p2 @(856,613)
  dyn_not(s02, rand(3), n_839_795);  -- INV p2 @(839,795)
  poly5Out <= not n_826_337 after TG;  -- INV @(911,298)
  dyn_not(s01, n_997_544, n_926_544);  -- INV p1 @(926,544)
  dyn_not(s01, n_839_795, rand(2));  -- INV p1 @(910,795)
  dyn_not(s02, n_1067_544, n_997_544);  -- INV p2 @(997,544)
  dyn_not(s02, rand(2), n_1000_795);  -- INV p2 @(1000,795)
  dyn_not(s01, n_1138_544, n_1067_544);  -- INV p1 @(1067,544)
  dyn_not(s01, n_1000_795, rand(1));  -- INV p1 @(1070,795)
  dyn_not(s02, n_1209_544, n_1138_544);  -- INV p2 @(1138,544)
  dyn_not(s02, rand(1), n_1160_795);  -- INV p2 @(1160,795)
  poly17Out <= not n_1187_410 after TG;  -- INV @(1187,346)
  n_1187_410 <= not rand(0) after TG;  -- INV @(1187,410)
  dyn_not(s01, n_1279_544, n_1209_544);  -- INV p1 @(1209,544)
  n_1184_865 <= not rand(5) after TG;  -- INV @(1184,865)
  dyn_not(s02, n_1350_544, n_1279_544);  -- INV p2 @(1279,544)
  dyn_not(s01, n_1160_795, rand(0));  -- INV p1 @(1231,795)
  dyn_not(s01, n_1420_544, n_1350_544);  -- INV p1 @(1350,544)
  dyn_not(s02, n_1489_806, n_1307_643);  -- INV p2 @(1307,643)
  n_1332_795 <= not rand(0) after TG;  -- INV @(1332,795)
  dyn_not(s01, n_1307_643, n_1377_643);  -- INV p1 @(1377,643)
  dyn_not(s02, n_1491_544, n_1420_544);  -- INV p2 @(1420,544)
  dyn_not(s02, n_1377_643, n_1448_643);  -- INV p2 @(1448,643)
  dyn_not(s01, n_1561_544, n_1491_544);  -- INV p1 @(1491,544)
  dyn_not(s01, n_1448_643, n_1519_643);  -- INV p1 @(1519,643)
  n_1489_806 <= not (n_1332_795 xor n_1184_865) after TG;  -- XNOR @(1489,806)
  dyn_not(s02, n_1519_643, n_1561_544);  -- INV p2 @(1561,544)
  n_1869_312 <= not nUnderflow1 after TG;  -- INV @(1869,312)
  nTimer1 <= not n_1869_312 after TG;  -- INV @(1869,376)
  n_1843_964 <= not nUnderflow2 after TG;  -- INV @(1843,964)
  n_1869_1317 <= not nUnderflow3 after TG;  -- INV @(1869,1317)
  nTimer3 <= not n_1869_1317 after TG;  -- INV @(1869,1381)
  n_1843_1972 <= not nUnderflow4 after TG;  -- INV @(1843,1972)
  nTimer2 <= not n_1843_964 after TG;  -- INV @(1907,964)
  nTimer4 <= not n_1843_1972 after TG;  -- INV @(1907,1972)
  reload12 <= not n_1910_2215 after TG;  -- INV @(1910,2136)
  n_1910_2215 <= not (resyncTimers or n_1899_2324) after TG;  -- NOR @(1910,2215)
  dyn_not(s02, n_1899_2404, n_1899_2324);  -- INV p2 @(1899,2324)
  dyn_not(s01, resyncTwoTones, n_1899_2404);  -- INV p1 @(1899,2404)
  dyn_not(s01, underflow1, nUnderflow1);  -- INV p1 @(1956,286)
  dyn_not(s01, underflow2, nUnderflow2);  -- INV p1 @(1976,787)
  dyn_not(s01, underflow3, nUnderflow3);  -- INV p1 @(1956,1291)
  dyn_not(s01, underflow4, nUnderflow4);  -- INV p1 @(1976,1796)
  reload34 <= not n_2001_2215 after TG;  -- INV @(2001,2136)
  n_2001_2215 <= not (resyncTimers or n_1990_2324) after TG;  -- NOR @(2001,2215)
  dyn_not(s02, n_1990_2404, n_1990_2324);  -- INV p2 @(1990,2324)
  dyn_not(s01, resyncSerClk, n_1990_2404);  -- INV p1 @(1990,2404)
  pass(s02, nBorrow1, l_underflow1);  -- NOR p2 @(2064,286)
  underflow1 <= not (l_underflow1 or reload12) after TG;
  cntr1Ld <= not n_2026_429 after TG;  -- INV @(2050,355)
  dyn_not(s01, reloadSel12 or reload12, n_2026_429);  -- NOR p1 @(2026,429)
  n_2018_573 <= not ch2Bits16 after TG;  -- INV @(2018,573)
  pass(s02, nBorrow2, l_underflow2);  -- NOR p2 @(2064,787)
  underflow2 <= not (l_underflow2 or reload12) after TG;
  cntr2Ld <= not n_2052_918 after TG;  -- INV @(2050,856)
  dyn_not(s01, underflow2 or reload12, n_2052_918);  -- NOR p1 @(2052,918)
  pass(s02, nBorrow3, l_underflow3);  -- NOR p2 @(2064,1291)
  underflow3 <= not (l_underflow3 or reload34) after TG;
  cntr3Ld <= not n_2026_1434 after TG;  -- INV @(2050,1360)
  dyn_not(s01, reloadSel34 or reload34, n_2026_1434);  -- NOR p1 @(2026,1434)
  n_2017_1583 <= not ch4Bits16 after TG;  -- INV @(2017,1583)
  pass(s02, nBorrow4, l_underflow4);  -- NOR p2 @(2064,1796)
  underflow4 <= not (l_underflow4 or reload34) after TG;
  cntr4Ld <= not n_2052_1926 after TG;  -- INV @(2050,1865)
  dyn_not(s01, underflow4 or reload34, n_2052_1926);  -- NOR p1 @(2052,1926)
  dyn_not(s02, n_2424_2234, n_2249_2139);  -- INV p2 @(2249,2139)
  dyn_not(s01, n_2249_2139, n_2249_2220);  -- INV p1 @(2249,2220)
  dyn_not(s02, n_2249_2220, resyncTimers);  -- INV p2 @(2249,2310)
  n_2339_2234 <= not (resyncTimers or n_2424_2234) after TG;  -- NOR @(2339,2234)
  n_2424_2234 <= not (n_2339_2234 or AddrW(9)) after TG;  -- NOR @(2424,2234)
  dyn_not(s02, n_2249_2220, rstAudPhase);  -- INV p2 @(2509,2247)
  nCR1 <= not (audClock or enFastClk1 or cntr1Ld) after TG;  -- NOR @(3179,214)
  CR1 <= not (nCR1 or cntr1Ld) after TG;  -- NOR @(3199,310)
  Timer1 <= not nTimer1 after TG;  -- INV @(3168,517)
  n_3176_624 <= not ch2Bits16 after TG;  -- INV @(3176,624)
  nCR2 <= not (clk2Sel or cntr2Ld) after TG;  -- NOR @(3179,716)
  CR2 <= not (nCR2 or cntr2Ld) after TG;  -- NOR @(3199,812)
  Timer2 <= not nTimer2 after TG;  -- INV @(3168,1010)
  nCR3 <= not (audClock or cntr3Ld or enFastClk3) after TG;  -- NOR @(3179,1220)
  CR3 <= not (cntr3Ld or nCR3) after TG;  -- NOR @(3199,1316)
  Timer3 <= not nTimer3 after TG;  -- INV @(3168,1505)
  n_3176_1633 <= not ch4Bits16 after TG;  -- INV @(3176,1633)
  nCR4 <= not (clk4Sel or cntr4Ld) after TG;  -- NOR @(3179,1724)
  CR4 <= not (nCR4 or cntr4Ld) after TG;  -- NOR @(3199,1820)
  Timer4 <= not nTimer4 after TG;  -- INV @(3168,2026)
  dyn_not(s02, poly5Out, n_3346_704);  -- INV p2 @(3346,704)
  dyn_not(s01, n_3346_704, n_3346_784);  -- INV p1 @(3346,784)
  dyn_not(s02, n_3346_784, n_3346_1207);  -- INV p2 @(3346,1207)
  dyn_not(s01, n_3346_1207, n_3346_1287);  -- INV p1 @(3346,1287)
  dyn_not(s02, n_3346_1287, n_3346_1711);  -- INV p2 @(3346,1711)
  dyn_not(s01, n_3346_1711, n_3346_1791);  -- INV p1 @(3346,1791)
  dyn_not(s02, n_3346_1791, n_3346_2166);  -- INV p2 @(3346,2166)
  dyn_not(s02, poly4Out, n_3609_693);  -- INV p2 @(3609,693)
  dyn_not(s01, n_3609_693, n_3609_763);  -- INV p1 @(3609,763)
  dyn_not(s02, n_3609_763, n_3609_1168);  -- INV p2 @(3609,1168)
  dyn_not(s01, n_3609_1168, n_3609_1239);  -- INV p1 @(3609,1239)
  dyn_not(s02, n_3609_1239, n_3609_1682);  -- INV p2 @(3609,1682)
  dyn_not(s01, n_3609_1682, n_3609_1753);  -- INV p1 @(3609,1753)
  dyn_not(s02, n_3609_1753, n_3609_2166);  -- INV p2 @(3609,2166)
  dyn_not(s02, poly17Out, n_3683_693);  -- INV p2 @(3683,693)
  dyn_not(s01, n_3683_693, n_3683_763);  -- INV p1 @(3683,763)
  dyn_not(s02, n_3683_763, n_3683_1168);  -- INV p2 @(3683,1168)
  dyn_not(s01, n_3683_1168, n_3683_1239);  -- INV p1 @(3683,1239)
  dyn_not(s02, n_3683_1239, n_3683_1682);  -- INV p2 @(3683,1682)
  dyn_not(s01, n_3683_1682, n_3683_1753);  -- INV p1 @(3683,1753)
  dyn_not(s02, n_3683_1753, n_3683_2166);  -- INV p2 @(3683,2166)
  n_3791_575 <= not audc1_6 after TG;  -- INV @(3791,575)
  n_3791_1076 <= not audc2_6 after TG;  -- INV @(3791,1076)
  n_3791_1579 <= not audc3_6 after TG;  -- INV @(3791,1579)
  n_3791_2083 <= not audc4_6 after TG;  -- INV @(3791,2083)
  n_3900_555 <= not (noiseSel1 or audc1_5) after TG;  -- NOR @(3900,555)
  n_3900_1056 <= not (noiseSel2 or audc2_5) after TG;  -- NOR @(3900,1056)
  n_3900_1559 <= not (noiseSel3 or audc3_5) after TG;  -- NOR @(3900,1559)
  n_3900_2063 <= not (noiseSel4 or audc4_5) after TG;  -- NOR @(3900,2063)
  dyn_not(s02, poly5Gate1 or nTimer1, n_3934_461);  -- NOR p2 @(3934,461)
  dyn_not(s02, poly5Gate2 or nTimer2, n_3934_962);  -- NOR p2 @(3934,962)
  dyn_not(s02, poly5Gate3 or nTimer3, n_3934_1465);  -- NOR p2 @(3934,1465)
  dyn_not(s02, nTimer4 or poly5Gate4, n_3934_1969);  -- NOR p2 @(3934,1969)
  dyn_not(s01, n_3934_461, n_4021_461);  -- INV p1 @(4021,461)
  dyn_not(s01, n_3934_962, n_4021_962);  -- INV p1 @(4021,962)
  dyn_not(s01, n_3934_1465, n_4021_1465);  -- INV p1 @(4021,1465)
  dyn_not(s01, n_3934_1969, n_4021_1969);  -- INV p1 @(4021,1969)
  n_4150_425 <= audOut1 and audc1_5 after TG;  -- AND @(4150,425)
  n_4150_926 <= audc2_5 and audOut2 after TG;  -- AND @(4150,926)
  n_4150_1429 <= audc3_5 and audOut3 after TG;  -- AND @(4150,1429)
  n_4150_1933 <= audOut4 and audc4_5 after TG;  -- AND @(4150,1933)
  n_4235_461 <= not (n_4021_461 or n_4150_425 or n_3900_555) after TG;  -- NOR @(4235,461)
  dyn_not(s01, n_3934_461 or nAudOut1, n_4235_531);  -- NOR p1 @(4235,531)
  n_4235_962 <= not (n_4021_962 or n_3900_1056 or n_4150_926) after TG;  -- NOR @(4235,962)
  dyn_not(s01, n_3934_962 or nAudOut2, n_4235_1032);  -- NOR p1 @(4235,1032)
  n_4235_1465 <= not (n_4021_1465 or n_3900_1559 or n_4150_1429) after TG;  -- NOR @(4235,1465)
  dyn_not(s01, n_3934_1465 or nAudOut3, n_4235_1535);  -- NOR p1 @(4235,1535)
  n_4235_1969 <= not (n_4021_1969 or n_3900_2063 or n_4150_1933) after TG;  -- NOR @(4235,1969)
  dyn_not(s01, nAudOut4 or n_3934_1969, n_4235_2039);  -- NOR p1 @(4235,2039)
  pass(s02, n_4235_461 or n_4235_531, l_nAudOut1);  -- NOR p2 @(4390,477)
  nAudOut1 <= not (l_nAudOut1 or rstAudPhase) after TG;
  pass(s02, n_4235_1032 or n_4235_962, l_nAudOut2);  -- NOR p2 @(4390,978)
  nAudOut2 <= not (l_nAudOut2 or rstAudPhase) after TG;
  pass(s02, n_4235_1465 or n_4235_1535, l_nAudOut3);  -- NOR p2 @(4390,1481)
  nAudOut3 <= not (l_nAudOut3 or rstAudPhase) after TG;
  pass(s02, n_4235_1969 or n_4235_2039, l_nAudOut4);  -- NOR p2 @(4390,1985)
  nAudOut4 <= not (l_nAudOut4 or rstAudPhase) after TG;
  dyn_not(s01, nAudOut1, audOut1);  -- INV p1 @(4478,477)
  dyn_not(s01, nAudOut2, audOut2);  -- INV p1 @(4478,978)
  dyn_not(s01, nAudOut3, audOut3);  -- INV p1 @(4478,1481)
  dyn_not(s01, nAudOut4, audOut4);  -- INV p1 @(4478,1985)
  hpLd1 <= not nTimer3 after TG;  -- INV @(4559,671)
  hpLd2 <= not nTimer4 after TG;  -- INV @(4559,1172)
  n_4698_477 <= not audOut1 after TG;  -- INV @(4698,477)
  n_4698_978 <= not audOut2 after TG;  -- INV @(4698,978)
  audMix1 <= not (n_4698_477 xor hpQ1) after TG;  -- XNOR @(4855,488)
  audMix2 <= not (n_4698_978 xor hpQ2) after TG;  -- XNOR @(4855,989)

  -- NOR arrays (depletion pull-up, one pull-down transistor per circle)

  -- pass transistors
  mux2(n_2018_573, underflow1, ch2Bits16, underflow2, reloadSel12);  -- @(2018,517)
  mux2(n_2017_1583, underflow3, ch4Bits16, underflow4, reloadSel34);  -- @(2017,1526)
  mux2(ch2Bits16, Timer1, n_3176_624, audClock, clk2Sel);  -- @(3157,624)
  mux2(ch4Bits16, Timer3, n_3176_1633, audClock, clk4Sel);  -- @(3157,1633)
  mux2(audc1_6, poly4Out, n_3791_575, poly17Out, noiseSel1);  -- @(3791,556)
  mux2(audc2_6, n_3609_763, n_3791_1076, n_3683_763, noiseSel2);  -- @(3791,1057)
  mux2(audc3_6, n_3609_1239, n_3791_1579, n_3683_1239, noiseSel3);  -- @(3791,1560)
  mux2(audc4_6, n_3609_1753, n_3791_2083, n_3683_1753, noiseSel4);  -- @(3791,2064)

  -- numbered cells, and what the script leaves to hand
  -- AUDCTL
  audctl0 : entity work.cell_5_12 port map (d => Dw(0), ld => AddrW(8), nld => nAddrW(8), q => sel15Khz);
  audctl1 : entity work.cell_5_12 port map (d => Dw(1), ld => AddrW(8), nld => nAddrW(8), nq => disHiFltr2);
  audctl2 : entity work.cell_5_12 port map (d => Dw(2), ld => AddrW(8), nld => nAddrW(8), nq => disHiFltr1);
  audctl3 : entity work.cell_5_12 port map (d => Dw(3), ld => AddrW(8), nld => nAddrW(8), q => ch4Bits16);
  audctl4 : entity work.cell_5_12 port map (d => Dw(4), ld => AddrW(8), nld => nAddrW(8), q => ch2Bits16);
  audctl5 : entity work.cell_5_12 port map (d => Dw(5), ld => AddrW(8), nld => nAddrW(8), q => enFastClk3);
  audctl6 : entity work.cell_5_12 port map (d => Dw(6), ld => AddrW(8), nld => nAddrW(8), q => enFastClk1);
  audctl7 : entity work.cell_5_12 port map (d => Dw(7), ld => AddrW(8), nld => nAddrW(8), q => sel9bitPoly);

  -- RANDOM
  rnd : for b in 0 to 7 generate
    r : entity work.cell_9 port map (in_i => rand(b), rd => AddrR(10), nq => Dr(b));
  end generate;

  -- channel 1: AUDF1 with its counter, AUDC1, poly5 gate, DAC
  c1b0 : entity work.cell_20 port map (s01 => s01, s02 => s02, d => Dw(0), wr => AddrW(0), nwr => nAddrW(0), ld => cntr1Ld, cr => CR1, ncr => nCR1, bor => bor1(0), nbor => nbor1(0));
  c1b1 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(1), wr => AddrW(0), nwr => nAddrW(0), ld => cntr1Ld, cr => bor1(0), ncr => nbor1(0), bor => bor1(1), nbor => nbor1(1));
  c1b2 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(2), wr => AddrW(0), nwr => nAddrW(0), ld => cntr1Ld, cr => bor1(1), ncr => nbor1(1), bor => bor1(2), nbor => nbor1(2));
  c1b3 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(3), wr => AddrW(0), nwr => nAddrW(0), ld => cntr1Ld, cr => bor1(2), ncr => nbor1(2), bor => bor1(3), nbor => nbor1(3));
  c1b4 : entity work.cell_20 port map (s01 => s01, s02 => s02, d => Dw(4), wr => AddrW(0), nwr => nAddrW(0), ld => cntr1Ld, cr => bor1(3), ncr => nbor1(3), bor => bor1(4), nbor => nbor1(4));
  c1b5 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(5), wr => AddrW(0), nwr => nAddrW(0), ld => cntr1Ld, cr => bor1(4), ncr => nbor1(4), bor => bor1(5), nbor => nbor1(5));
  c1b6 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(6), wr => AddrW(0), nwr => nAddrW(0), ld => cntr1Ld, cr => bor1(5), ncr => nbor1(5), bor => bor1(6), nbor => nbor1(6));
  c1b7 : entity work.cell_24 generic map (OPTION1 => true) port map (s01 => s01, s02 => s02, d => Dw(7), wr => AddrW(0), nwr => nAddrW(0), ld => cntr1Ld, cr => bor1(6), ncr => nbor1(6), bor => open, nbor => nBorrow1);
  audc1lo : for b in 0 to 3 generate
    r : entity work.cell_5_12 port map (d => Dw(b), ld => AddrW(1), nld => nAddrW(1), nq => nVol1(b));  -- cell 12
  end generate;
  audc1b4 : entity work.cell_5_12 port map (d => Dw(4), ld => AddrW(1), nld => nAddrW(1), q => audc1_4);
  audc1b5 : entity work.cell_5_12 port map (d => Dw(5), ld => AddrW(1), nld => nAddrW(1), q => audc1_5);
  audc1b6 : entity work.cell_5_12 port map (d => Dw(6), ld => AddrW(1), nld => nAddrW(1), q => audc1_6);
  audc1b7 : entity work.cell_5_12 port map (d => Dw(7), ld => AddrW(1), nld => nAddrW(1), q => audc1_7);
  p5g1 : entity work.cell_2 port map (s01 => s01, s02 => s02, d => poly5Out, ld => Timer1, nld => nTimer1, r => audc1_7, q => poly5Gate1);
  hpf1 : entity work.cell_2 port map (s01 => s01, s02 => s02, d => audOut1, ld => hpLd1, nld => nTimer3, p => disHiFltr1, q => hpQ1);
  dac1 : entity work.cell_11 port map (nv0 => nVol1(0), nv1 => nVol1(1), nv2 => nVol1(2), nv3 => nVol1(3), vol_only => audc1_4, in_i => audMix1, on0 => AUD1(0), on1 => AUD1(1), on2 => AUD1(2), on3 => AUD1(3));

  -- channel 2: AUDF2 with its counter, AUDC2, poly5 gate, DAC
  c2b0 : entity work.cell_20 port map (s01 => s01, s02 => s02, d => Dw(0), wr => AddrW(2), nwr => nAddrW(2), ld => cntr2Ld, cr => CR2, ncr => nCR2, bor => bor2(0), nbor => nbor2(0));
  c2b1 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(1), wr => AddrW(2), nwr => nAddrW(2), ld => cntr2Ld, cr => bor2(0), ncr => nbor2(0), bor => bor2(1), nbor => nbor2(1));
  c2b2 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(2), wr => AddrW(2), nwr => nAddrW(2), ld => cntr2Ld, cr => bor2(1), ncr => nbor2(1), bor => bor2(2), nbor => nbor2(2));
  c2b3 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(3), wr => AddrW(2), nwr => nAddrW(2), ld => cntr2Ld, cr => bor2(2), ncr => nbor2(2), bor => bor2(3), nbor => nbor2(3));
  c2b4 : entity work.cell_20 port map (s01 => s01, s02 => s02, d => Dw(4), wr => AddrW(2), nwr => nAddrW(2), ld => cntr2Ld, cr => bor2(3), ncr => nbor2(3), bor => bor2(4), nbor => nbor2(4));
  c2b5 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(5), wr => AddrW(2), nwr => nAddrW(2), ld => cntr2Ld, cr => bor2(4), ncr => nbor2(4), bor => bor2(5), nbor => nbor2(5));
  c2b6 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(6), wr => AddrW(2), nwr => nAddrW(2), ld => cntr2Ld, cr => bor2(5), ncr => nbor2(5), bor => bor2(6), nbor => nbor2(6));
  c2b7 : entity work.cell_24 generic map (OPTION1 => true) port map (s01 => s01, s02 => s02, d => Dw(7), wr => AddrW(2), nwr => nAddrW(2), ld => cntr2Ld, cr => bor2(6), ncr => nbor2(6), bor => open, nbor => nBorrow2);
  audc2lo : for b in 0 to 3 generate
    r : entity work.cell_5_12 port map (d => Dw(b), ld => AddrW(3), nld => nAddrW(3), nq => nVol2(b));  -- cell 12
  end generate;
  audc2b4 : entity work.cell_5_12 port map (d => Dw(4), ld => AddrW(3), nld => nAddrW(3), q => audc2_4);
  audc2b5 : entity work.cell_5_12 port map (d => Dw(5), ld => AddrW(3), nld => nAddrW(3), q => audc2_5);
  audc2b6 : entity work.cell_5_12 port map (d => Dw(6), ld => AddrW(3), nld => nAddrW(3), q => audc2_6);
  audc2b7 : entity work.cell_5_12 port map (d => Dw(7), ld => AddrW(3), nld => nAddrW(3), q => audc2_7);
  p5g2 : entity work.cell_2 port map (s01 => s01, s02 => s02, d => n_3346_784, ld => Timer2, nld => nTimer2, r => audc2_7, q => poly5Gate2);
  hpf2 : entity work.cell_2 port map (s01 => s01, s02 => s02, d => audOut2, ld => hpLd2, nld => nTimer4, p => disHiFltr2, q => hpQ2);
  dac2 : entity work.cell_11 port map (nv0 => nVol2(0), nv1 => nVol2(1), nv2 => nVol2(2), nv3 => nVol2(3), vol_only => audc2_4, in_i => audMix2, on0 => AUD2(0), on1 => AUD2(1), on2 => AUD2(2), on3 => AUD2(3));

  -- channel 3: AUDF3 with its counter, AUDC3, poly5 gate, DAC
  c3b0 : entity work.cell_20 port map (s01 => s01, s02 => s02, d => Dw(0), wr => AddrW(4), nwr => nAddrW(4), ld => cntr3Ld, cr => CR3, ncr => nCR3, bor => bor3(0), nbor => nbor3(0));
  c3b1 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(1), wr => AddrW(4), nwr => nAddrW(4), ld => cntr3Ld, cr => bor3(0), ncr => nbor3(0), bor => bor3(1), nbor => nbor3(1));
  c3b2 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(2), wr => AddrW(4), nwr => nAddrW(4), ld => cntr3Ld, cr => bor3(1), ncr => nbor3(1), bor => bor3(2), nbor => nbor3(2));
  c3b3 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(3), wr => AddrW(4), nwr => nAddrW(4), ld => cntr3Ld, cr => bor3(2), ncr => nbor3(2), bor => bor3(3), nbor => nbor3(3));
  c3b4 : entity work.cell_20 port map (s01 => s01, s02 => s02, d => Dw(4), wr => AddrW(4), nwr => nAddrW(4), ld => cntr3Ld, cr => bor3(3), ncr => nbor3(3), bor => bor3(4), nbor => nbor3(4));
  c3b5 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(5), wr => AddrW(4), nwr => nAddrW(4), ld => cntr3Ld, cr => bor3(4), ncr => nbor3(4), bor => bor3(5), nbor => nbor3(5));
  c3b6 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(6), wr => AddrW(4), nwr => nAddrW(4), ld => cntr3Ld, cr => bor3(5), ncr => nbor3(5), bor => bor3(6), nbor => nbor3(6));
  c3b7 : entity work.cell_24 generic map (OPTION1 => true) port map (s01 => s01, s02 => s02, d => Dw(7), wr => AddrW(4), nwr => nAddrW(4), ld => cntr3Ld, cr => bor3(6), ncr => nbor3(6), bor => open, nbor => nBorrow3);
  audc3lo : for b in 0 to 3 generate
    r : entity work.cell_5_12 port map (d => Dw(b), ld => AddrW(5), nld => nAddrW(5), nq => nVol3(b));  -- cell 12
  end generate;
  audc3b4 : entity work.cell_5_12 port map (d => Dw(4), ld => AddrW(5), nld => nAddrW(5), q => audc3_4);
  audc3b5 : entity work.cell_5_12 port map (d => Dw(5), ld => AddrW(5), nld => nAddrW(5), q => audc3_5);
  audc3b6 : entity work.cell_5_12 port map (d => Dw(6), ld => AddrW(5), nld => nAddrW(5), q => audc3_6);
  audc3b7 : entity work.cell_5_12 port map (d => Dw(7), ld => AddrW(5), nld => nAddrW(5), q => audc3_7);
  p5g3 : entity work.cell_2 port map (s01 => s01, s02 => s02, d => n_3346_1287, ld => Timer3, nld => nTimer3, r => audc3_7, q => poly5Gate3);
  dac3 : entity work.cell_11 port map (nv0 => nVol3(0), nv1 => nVol3(1), nv2 => nVol3(2), nv3 => nVol3(3), vol_only => audc3_4, in_i => audOut3, on0 => AUD3(0), on1 => AUD3(1), on2 => AUD3(2), on3 => AUD3(3));

  -- channel 4: AUDF4 with its counter, AUDC4, poly5 gate, DAC
  c4b0 : entity work.cell_20 port map (s01 => s01, s02 => s02, d => Dw(0), wr => AddrW(6), nwr => nAddrW(6), ld => cntr4Ld, cr => CR4, ncr => nCR4, bor => bor4(0), nbor => nbor4(0));
  c4b1 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(1), wr => AddrW(6), nwr => nAddrW(6), ld => cntr4Ld, cr => bor4(0), ncr => nbor4(0), bor => bor4(1), nbor => nbor4(1));
  c4b2 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(2), wr => AddrW(6), nwr => nAddrW(6), ld => cntr4Ld, cr => bor4(1), ncr => nbor4(1), bor => bor4(2), nbor => nbor4(2));
  c4b3 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(3), wr => AddrW(6), nwr => nAddrW(6), ld => cntr4Ld, cr => bor4(2), ncr => nbor4(2), bor => bor4(3), nbor => nbor4(3));
  c4b4 : entity work.cell_20 port map (s01 => s01, s02 => s02, d => Dw(4), wr => AddrW(6), nwr => nAddrW(6), ld => cntr4Ld, cr => bor4(3), ncr => nbor4(3), bor => bor4(4), nbor => nbor4(4));
  c4b5 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(5), wr => AddrW(6), nwr => nAddrW(6), ld => cntr4Ld, cr => bor4(4), ncr => nbor4(4), bor => bor4(5), nbor => nbor4(5));
  c4b6 : entity work.cell_24 port map (s01 => s01, s02 => s02, d => Dw(6), wr => AddrW(6), nwr => nAddrW(6), ld => cntr4Ld, cr => bor4(5), ncr => nbor4(5), bor => bor4(6), nbor => nbor4(6));
  c4b7 : entity work.cell_24 generic map (OPTION1 => true) port map (s01 => s01, s02 => s02, d => Dw(7), wr => AddrW(6), nwr => nAddrW(6), ld => cntr4Ld, cr => bor4(6), ncr => nbor4(6), bor => open, nbor => nBorrow4);
  audc4lo : for b in 0 to 3 generate
    r : entity work.cell_5_12 port map (d => Dw(b), ld => AddrW(7), nld => nAddrW(7), nq => nVol4(b));  -- cell 12
  end generate;
  audc4b4 : entity work.cell_5_12 port map (d => Dw(4), ld => AddrW(7), nld => nAddrW(7), q => audc4_4);
  audc4b5 : entity work.cell_5_12 port map (d => Dw(5), ld => AddrW(7), nld => nAddrW(7), q => audc4_5);
  audc4b6 : entity work.cell_5_12 port map (d => Dw(6), ld => AddrW(7), nld => nAddrW(7), q => audc4_6);
  audc4b7 : entity work.cell_5_12 port map (d => Dw(7), ld => AddrW(7), nld => nAddrW(7), q => audc4_7);
  p5g4 : entity work.cell_2 port map (s01 => s01, s02 => s02, d => n_3346_1791, ld => Timer4, nld => nTimer4, r => audc4_7, q => poly5Gate4);
  dac4 : entity work.cell_11 port map (nv0 => nVol4(0), nv1 => nVol4(1), nv2 => nVol4(2), nv3 => nVol4(3), vol_only => audc4_4, in_i => audOut4, on0 => AUD4(0), on1 => AUD4(1), on2 => AUD4(2), on3 => AUD4(3));
end architecture;

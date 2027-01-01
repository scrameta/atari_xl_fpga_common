---------------------------------------------------------------------------
-- POKEY reference model, schematic sheet 2: keyboard, IRQ, SKCTL and SKSTAT
-- Simulation only. Logic from "ATARI Pokey reconstructed schematics" v1.3 by
-- Jorge Cwik (ijor).
--
-- Made by extract/build.py from the vector data of the PDF (page 3): do not edit.
-- "@(x,y)" is where the gate is drawn, in PDF points on a page of 3200 x 1900.
-- A net without a name on the schematic is n_x_y after the gate that drives it,
-- or has a name from extract/gen.py.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity pokey_decap_sheet2 is
  port (
    s01 : in std_logic;
    s02 : in std_logic;
    KR1 : in std_logic;
    KR2 : in std_logic;
    keybClk : in std_logic;
    setSdiCompl : in std_logic;
    setSdoCompl : in std_logic;
    setFramerr : in std_logic;
    sdoFinish : in std_logic;
    siDelay : in std_logic;
    sdiBusy : in std_logic;
    Timer1 : in std_logic;
    Timer2 : in std_logic;
    Timer4 : in std_logic;
    Dw : in std_logic_vector(7 downto 0);
    AddrR : in std_logic_vector(15 downto 0);
    AddrW : in std_logic_vector(15 downto 0);
    nAddrW : in std_logic_vector(15 downto 0);
    K : out std_logic_vector(5 downto 0) := (others => '0');
    Skctls : out std_logic_vector(7 downto 0) := (others => '0');
    Init : out std_logic := '0';
    Dr : inout std_logic_vector(7 downto 0);
    IRQ : inout std_logic
  );
end entity;

architecture decap of pokey_decap_sheet2 is
  signal kPad : std_logic_vector(5 downto 0) := (others => '0');
  signal nIrqst : std_logic_vector(7 downto 0) := (others => '0');
  signal nIrqen : std_logic_vector(7 downto 0) := (others => '0');
  signal kbCmp : std_logic_vector(7 downto 0) := (others => '0');
  signal kbDiff : std_logic_vector(5 downto 0) := (others => '0');
  signal kbRow : std_logic_vector(7 downto 0) := (others => '0');
  signal breakSample : std_logic := '0';
  signal debComp : std_logic := '0';
  signal iKR1 : std_logic := '0';
  signal iKR2 : std_logic := '0';
  signal irqPull : std_logic := '0';
  signal kbCmpLd : std_logic := '0';
  signal kbCnt0 : std_logic := '0';
  signal kbCnt1 : std_logic := '0';
  signal kbCnt2 : std_logic := '0';
  signal kbCnt3 : std_logic := '0';
  signal kbCnt4 : std_logic := '0';
  signal kbCnt5 : std_logic := '0';
  signal kbcodeLd : std_logic := '0';
  signal kbMatch : std_logic := '0';
  signal kbScanDis : std_logic := '0';
  signal kbSelBreak : std_logic := '0';
  signal kbSelCtrl : std_logic := '0';
  signal kbSelShift : std_logic := '0';
  signal kbT1 : std_logic := '0';
  signal kCtrl : std_logic := '0';
  signal keyD0 : std_logic := '0';
  signal keyD1 : std_logic := '0';
  signal keyOvrun : std_logic := '0';
  signal keyQ0 : std_logic := '0';
  signal keyQ1 : std_logic := '0';
  signal kShift : std_logic := '0';
  signal l_preBreak : std_logic := '0';
  signal l_skFrameErr : std_logic := '0';
  signal l_skKeyOvrun : std_logic := '0';
  signal l_skresPulse : std_logic := '0';
  signal l_skSdiOvrun : std_logic := '0';
  signal lkeyDown : std_logic := '0';
  signal n_1015_328 : std_logic := '0';
  signal n_1140_470 : std_logic := '0';
  signal n_150_365 : std_logic := '0';
  signal n_1841_798 : std_logic := '0';
  signal n_192_1071 : std_logic := '0';
  signal n_192_671 : std_logic := '0';
  signal n_192_751 : std_logic := '0';
  signal n_192_831 : std_logic := '0';
  signal n_192_911 : std_logic := '0';
  signal n_192_991 : std_logic := '0';
  signal n_1980_467 : std_logic := '0';
  signal n_2105_467 : std_logic := '0';
  signal n_2115_835 : std_logic := '0';
  signal n_2117_1435 : std_logic := '0';
  signal n_2230_467 : std_logic := '0';
  signal n_2242_1435 : std_logic := '0';
  signal n_2355_467 : std_logic := '0';
  signal n_2367_1435 : std_logic := '0';
  signal n_2480_351 : std_logic := '0';
  signal n_2605_467 : std_logic := '0';
  signal n_2730_467 : std_logic := '0';
  signal n_275_1071 : std_logic := '0';
  signal n_275_671 : std_logic := '0';
  signal n_275_751 : std_logic := '0';
  signal n_275_831 : std_logic := '0';
  signal n_275_911 : std_logic := '0';
  signal n_275_991 : std_logic := '0';
  signal n_2855_467 : std_logic := '0';
  signal n_3038_1434 : std_logic := '0';
  signal n_3038_1535 : std_logic := '0';
  signal n_3108_1432 : std_logic := '0';
  signal n_3167_1549 : std_logic := '0';
  signal n_378_1677 : std_logic := '0';
  signal n_542_1669 : std_logic := '0';
  signal n_618_1601 : std_logic := '0';
  signal n_709_1601 : std_logic := '0';
  signal n_990_1626 : std_logic := '0';
  signal nIrqAny : std_logic := '0';
  signal nKbCmpLd : std_logic := '0';
  signal nKbCnt4 : std_logic := '0';
  signal nKbCnt5 : std_logic := '0';
  signal nKbcodeLd : std_logic := '0';
  signal nKbSelCtrl : std_logic := '0';
  signal nKbSelShift : std_logic := '0';
  signal nKbT1 : std_logic := '0';
  signal nKeybClk : std_logic := '0';
  signal nLdComp : std_logic := '0';
  signal nLdKbus : std_logic := '0';
  signal nt2 : std_logic := '0';
  signal nt3 : std_logic := '0';
  signal nt4 : std_logic := '0';
  signal nt5 : std_logic := '0';
  signal nt6 : std_logic := '0';
  signal nt7 : std_logic := '0';
  signal preBreak : std_logic := '0';
  signal sdiOvrun : std_logic := '0';
  signal setBreak : std_logic := '0';
  signal setKey : std_logic := '0';
  signal skFrameErr : std_logic := '0';
  signal skKeyOvrun : std_logic := '0';
  signal skresPulse : std_logic := '0';
  signal skSdiOvrun : std_logic := '0';
  signal t2 : std_logic := '0';
  signal t3 : std_logic := '0';
  signal t4 : std_logic := '0';
  signal t5 : std_logic := '0';
  signal t6 : std_logic := '0';
  signal t7 : std_logic := '0';
begin
  kPad(0) <= not n_192_671 after TG;  -- INV @(128,671)
  kPad(1) <= not n_192_751 after TG;  -- INV @(128,751)
  kPad(2) <= not n_192_831 after TG;  -- INV @(128,831)
  kPad(3) <= not n_192_911 after TG;  -- INV @(128,911)
  kPad(4) <= not n_192_991 after TG;  -- INV @(128,991)
  kPad(5) <= not n_192_1071 after TG;  -- INV @(128,1071)
  n_150_365 <= not Skctls(0) after TG;  -- INV @(150,365)
  n_192_671 <= not n_275_671 after TG;  -- INV @(192,671)
  n_192_751 <= not n_275_751 after TG;  -- INV @(192,751)
  n_192_831 <= not n_275_831 after TG;  -- INV @(192,831)
  n_192_911 <= not n_275_911 after TG;  -- INV @(192,911)
  n_192_991 <= not n_275_991 after TG;  -- INV @(192,991)
  n_192_1071 <= not n_275_1071 after TG;  -- INV @(192,1071)
  iKR2 <= not to_x01(KR2) after TG;  -- INV @(253,1384)
  iKR1 <= not to_x01(KR1) after TG;  -- INV @(286,161)
  debComp <= not (kbMatch or n_150_365) after TG;  -- NOR @(289,376)
  n_275_671 <= not kbCnt0 after TG;  -- INV @(275,671)
  n_275_751 <= not kbCnt1 after TG;  -- INV @(275,751)
  n_275_831 <= not kbCnt2 after TG;  -- INV @(275,831)
  n_275_911 <= not kbCnt3 after TG;  -- INV @(275,911)
  n_275_991 <= not kbCnt4 after TG;  -- INV @(275,991)
  n_275_1071 <= not kbCnt5 after TG;  -- INV @(275,1071)
  n_378_1677 <= not iKR2 after TG;  -- INV @(378,1677)
  lkeyDown <= not keyQ1 after TG;  -- INV @(549,381)
  nKbSelCtrl <= not kbSelCtrl after TG;  -- INV @(513,1218)
  nKbSelShift <= not kbSelShift after TG;  -- INV @(513,1338)
  n_542_1669 <= not kbSelBreak after TG;  -- INV @(542,1669)
  nKeybClk <= not keybClk after TG;  -- INV @(621,407)
  dyn_not(s02, breakSample, n_618_1601);  -- INV p2 @(618,1601)
  kbT1 <= not nKbT1 after TG;  -- INV @(645,559)
  dyn_not(s01, n_618_1601, n_709_1601);  -- INV p1 @(709,1601)
  pass(s01, n_618_1601, l_preBreak);  -- NOR p1 @(742,1701)
  preBreak <= not (l_preBreak or breakSample) after TG;
  nKbCmpLd <= not kbCmpLd after TG;  -- INV @(866,559)
  dyn_not(s01, n_1015_328, nKbT1);  -- INV p1 @(945,328)
  dyn_not(s02, keybClk or nLdComp, kbCmpLd);  -- NOR p2 @(959,535)
  dyn_not(s02, preBreak, n_990_1626);  -- INV p2 @(990,1626)
  dyn_not(s02, keybClk, n_1015_328);  -- INV p2 @(1015,328)
  dyn_not(s02, keybClk or nLdKbus, kbcodeLd);  -- NOR p2 @(1106,410)
  dyn_not(s01, n_990_1626, setBreak);  -- INV p1 @(1060,1626)
  dyn_not(s01, kbcodeLd, n_1140_470);  -- INV p1 @(1140,470)
  nKbcodeLd <= not kbcodeLd after TG;  -- INV @(1144,560)
  kbScanDis <= not Skctls(1) after TG;  -- INV @(1259,208)
  setKey <= not n_1140_470 after TG;  -- INV @(1240,470)
  n_1841_798 <= not keyOvrun after TG;  -- INV @(1841,798)
  dyn_not(s01, nIrqen(7) or n_1980_467, nIrqst(7));  -- NOR p1 @(1992,351)
  dyn_not(s02, nIrqst(7) or setBreak, n_1980_467);  -- NOR p2 @(1980,467)
  keyOvrun <= not (nIrqst(6) and setKey) after TG;  -- NAND @(2064,555)
  dyn_not(s01, nIrqen(6) or n_2105_467, nIrqst(6));  -- NOR p1 @(2117,351)
  dyn_not(s02, nIrqst(6) or setKey, n_2105_467);  -- NOR p2 @(2105,467)
  n_2115_835 <= not sdiOvrun after TG;  -- INV @(2115,835)
  dyn_not(s02, skFrameErr or setFramerr, n_2117_1435);  -- NOR p2 @(2117,1435)
  pass(s01, n_2117_1435, l_skFrameErr);  -- NOR p1 @(2105,1571)
  skFrameErr <= not (l_skFrameErr or skresPulse) after TG;
  sdiOvrun <= not (nIrqst(5) and setSdiCompl) after TG;  -- NAND @(2189,555)
  dyn_not(s01, nIrqen(5) or n_2230_467, nIrqst(5));  -- NOR p1 @(2242,351)
  dyn_not(s02, nIrqst(5) or setSdiCompl, n_2230_467);  -- NOR p2 @(2230,467)
  dyn_not(s02, n_1841_798 or skKeyOvrun, n_2242_1435);  -- NOR p2 @(2242,1435)
  pass(s01, n_2242_1435, l_skKeyOvrun);  -- NOR p1 @(2230,1571)
  skKeyOvrun <= not (l_skKeyOvrun or skresPulse) after TG;
  dyn_not(s01, nIrqen(4) or n_2355_467, nIrqst(4));  -- NOR p1 @(2367,351)
  dyn_not(s02, nIrqst(4) or setSdoCompl, n_2355_467);  -- NOR p2 @(2355,467)
  dyn_not(s02, n_2115_835 or skSdiOvrun, n_2367_1435);  -- NOR p2 @(2367,1435)
  pass(s01, n_2367_1435, l_skSdiOvrun);  -- NOR p1 @(2355,1571)
  skSdiOvrun <= not (l_skSdiOvrun or skresPulse) after TG;
  dyn_not(s01, nIrqen(3) or sdoFinish, n_2480_351);  -- NOR p1 @(2480,351)
  dyn_not(s01, sdoFinish, nIrqst(3));  -- INV p1 @(2520,401)
  dyn_not(s02, Timer4 or nIrqst(2), n_2605_467);  -- NOR p2 @(2605,467)
  dyn_not(s01, nIrqen(2) or n_2605_467, nIrqst(2));  -- NOR p1 @(2617,351)
  dyn_not(s01, nIrqen(1) or n_2730_467, nIrqst(1));  -- NOR p1 @(2742,351)
  dyn_not(s02, Timer2 or nIrqst(1), n_2730_467);  -- NOR p2 @(2730,467)
  Init <= not (Skctls(0) or Skctls(1)) after TG;  -- NOR @(2742,1213)
  dyn_not(s01, nIrqen(0) or n_2855_467, nIrqst(0));  -- NOR p1 @(2867,351)
  dyn_not(s02, Timer1 or nIrqst(0), n_2855_467);  -- NOR p2 @(2855,467)
  dyn_not(s02, nIrqAny, irqPull);  -- INV p2 @(2969,749)
  dyn_not(s02, n_3038_1535, n_3038_1434);  -- INV p2 @(3038,1434)
  dyn_not(s01, n_3167_1549, n_3038_1535);  -- INV p1 @(3038,1535)
  pass(s01, n_3038_1434, l_skresPulse);  -- NOR p1 @(3097,1316)
  skresPulse <= not (l_skresPulse or n_3108_1432) after TG;
  n_3108_1432 <= not (AddrW(10) or skresPulse) after TG;  -- NOR @(3108,1432)
  dyn_not(s02, n_3108_1432, n_3167_1549);  -- INV p2 @(3167,1549)

  -- NOR arrays (depletion pull-up, one pull-down transistor per circle)
  nIrqAny <= not (nIrqst(7) or nIrqst(6) or nIrqst(5) or nIrqst(4) or n_2480_351 or nIrqst(2) or nIrqst(1) or nIrqst(0)) after TG;
  kbSelBreak <= not (keybClk or kbCnt0 or kbCnt1 or kbCnt2 or kbCnt3 or nKbCnt4 or nKbCnt5) after TG;
  kbSelShift <= not (keybClk or kbCnt0 or kbCnt1 or kbCnt2 or kbCnt3 or nKbCnt4 or kbCnt5) after TG;
  kbSelCtrl <= not (keybClk or kbCnt0 or kbCnt1 or kbCnt2 or kbCnt3 or kbCnt4 or kbCnt5) after TG;

  -- pass transistors
  mux2(n_542_1669, n_709_1601, kbSelBreak, n_378_1677, breakSample);  -- @(542,1612)

  -- numbered cells, and what the script leaves to hand
  cpad : for i in 0 to 5 generate K(i) <= kPad(i); end generate;
  IRQ <= pull_low(irqPull);

  -- keyboard scan counter, compare latch and KBCODE
  cnt0 : entity work.cell_3_6 port map (pa => s02, pb => s01, r => kbScanDis, t => kbT1, nt => nKbT1, q => kbCnt0, nq => open, tnext => t2, ntnext => nt2);  -- cell 3
  cnt1 : entity work.cell_3_6 port map (pa => s01, pb => s02, r => kbScanDis, t => t2, nt => nt2, q => kbCnt1, nq => open, tnext => t3, ntnext => nt3);  -- cell 6
  cnt2 : entity work.cell_3_6 port map (pa => s02, pb => s01, r => kbScanDis, t => t3, nt => nt3, q => kbCnt2, nq => open, tnext => t4, ntnext => nt4);  -- cell 3
  cnt3 : entity work.cell_3_6 port map (pa => s01, pb => s02, r => kbScanDis, t => t4, nt => nt4, q => kbCnt3, nq => open, tnext => t5, ntnext => nt5);  -- cell 6
  cnt4 : entity work.cell_3_6 port map (pa => s02, pb => s01, r => kbScanDis, t => t5, nt => nt5, q => kbCnt4, nq => nKbCnt4, tnext => t6, ntnext => nt6);  -- cell 3
  cnt5 : entity work.cell_3_6 port map (pa => s01, pb => s02, r => kbScanDis, t => t6, nt => nt6, q => kbCnt5, nq => nKbCnt5, tnext => t7, ntnext => nt7);  -- cell 6
  cmp0 : entity work.cell_4 port map (d => kbCnt0, ld => kbCmpLd, nld => nKbCmpLd, q => kbCmp(0), mismatch => kbDiff(0));
  cmp1 : entity work.cell_4 port map (d => kbCnt1, ld => kbCmpLd, nld => nKbCmpLd, q => kbCmp(1), mismatch => kbDiff(1));
  cmp2 : entity work.cell_4 port map (d => kbCnt2, ld => kbCmpLd, nld => nKbCmpLd, q => kbCmp(2), mismatch => kbDiff(2));
  cmp3 : entity work.cell_4 port map (d => kbCnt3, ld => kbCmpLd, nld => nKbCmpLd, q => kbCmp(3), mismatch => kbDiff(3));
  cmp4 : entity work.cell_4 port map (d => kbCnt4, ld => kbCmpLd, nld => nKbCmpLd, q => kbCmp(4), mismatch => kbDiff(4));
  cmp5 : entity work.cell_4 port map (d => kbCnt5, ld => kbCmpLd, nld => nKbCmpLd, q => kbCmp(5), mismatch => kbDiff(5));
  kbMatch <= not (kbDiff(0) or kbDiff(1) or kbDiff(2) or kbDiff(3) or kbDiff(4) or kbDiff(5)) after TG;
  kbCmp(6) <= kShift;
  kbCmp(7) <= kCtrl;
  kbcode : for b in 0 to 7 generate
    r : entity work.cell_1 port map (d => kbCmp(b), ld => kbcodeLd, nld => nKbcodeLd, rd => AddrR(9), q => Dr(b));
  end generate;
  ctrlLat  : entity work.cell_2 port map (s01 => s01, s02 => s02, d => iKR2, ld => kbSelCtrl, nld => nKbSelCtrl, q => kCtrl);
  shiftLat : entity work.cell_2 port map (s01 => s01, s02 => s02, d => iKR2, ld => kbSelShift, nld => nKbSelShift, q => kShift);

  -- keyboard control PLA (sheet of cells)
  keyQ1ff : entity work.cell_2 port map (s01 => s01, s02 => s02, d => keyD1, ld => nKeybClk, nld => keybClk, p => kbScanDis, q => keyQ1);
  keyQ0ff : entity work.cell_2 port map (s01 => s01, s02 => s02, d => keyD0, ld => nKeybClk, nld => keybClk, p => kbScanDis, q => keyQ0);
  kbRow(0) <= not (not iKR1 or debComp) after TG;
  kbRow(1) <= not (keyQ0 or keyQ1 or not debComp) after TG;
  kbRow(2) <= not (keyQ1 or not debComp) after TG;
  kbRow(3) <= not (keyQ0 or keyQ1) after TG;
  kbRow(4) <= not (not iKR1 or keyQ1) after TG;
  kbRow(5) <= not (not iKR1 or keyQ0 or not keyQ1 or debComp) after TG;
  kbRow(6) <= not (not iKR1 or not keyQ0 or not keyQ1) after TG;
  kbRow(7) <= not (iKR1 or keyQ0 or not debComp) after TG;
  keyD0 <= not (kbRow(0) or kbRow(1) or kbRow(6) or kbRow(7)) after TG;
  keyD1 <= not (kbRow(2) or kbRow(3) or kbRow(4) or kbRow(5)) after TG;
  nLdComp <= not kbRow(6) after TG;
  nLdKbus <= not kbRow(5) after TG;

  -- IRQEN, IRQST
  irq_regs : for b in 0 to 7 generate
    en : entity work.cell_5_12 port map (d => Dw(b), ld => AddrW(14), nld => nAddrW(14), nq => nIrqen(b));  -- cell 12
    st : entity work.cell_9 port map (in_i => nIrqst(b), rd => AddrR(14), nq => Dr(b));
  end generate;

  -- SKCTL, SKSTAT (bit 0 has no driver)
  skc : for b in 0 to 7 generate
    r : entity work.cell_5_12 port map (d => Dw(b), ld => AddrW(15), nld => nAddrW(15), q => Skctls(b));  -- cell 5
  end generate;
  sks7 : entity work.cell_9 port map (in_i => skFrameErr, rd => AddrR(15), nq => Dr(7));
  sks6 : entity work.cell_9 port map (in_i => skKeyOvrun, rd => AddrR(15), nq => Dr(6));
  sks5 : entity work.cell_9 port map (in_i => skSdiOvrun, rd => AddrR(15), nq => Dr(5));
  sks4 : entity work.cell_9 port map (in_i => siDelay, rd => AddrR(15), nq => Dr(4));
  sks3 : entity work.cell_9 port map (in_i => kShift, rd => AddrR(15), nq => Dr(3));
  sks2 : entity work.cell_9 port map (in_i => lkeyDown, rd => AddrR(15), nq => Dr(2));
  sks1 : entity work.cell_9 port map (in_i => sdiBusy, rd => AddrR(15), nq => Dr(1));
end architecture;

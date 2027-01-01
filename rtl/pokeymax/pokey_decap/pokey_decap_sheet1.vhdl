---------------------------------------------------------------------------
-- POKEY reference model, schematic sheet 1: data bus, address decoder
-- Simulation only. Logic from "ATARI Pokey reconstructed schematics" v1.3 by
-- Jorge Cwik (ijor).
--
-- Made by extract/build.py from the vector data of the PDF (page 2): do not edit.
-- "@(x,y)" is where the gate is drawn, in PDF points on a page of 2000 x 3000.
-- A net without a name on the schematic is n_x_y after the gate that drives it,
-- or has a name from extract/gen.py.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity pokey_decap_sheet1 is
  port (
    Phi2B : in std_logic;
    PreS01 : in std_logic;
    RW : in std_logic;
    CS0 : in std_logic;
    CS1 : in std_logic;
    A : in std_logic_vector(3 downto 0);
    Dr : in std_logic_vector(7 downto 0);
    Dw : out std_logic_vector(7 downto 0) := (others => '0');
    AddrR : out std_logic_vector(15 downto 0) := (others => '0');
    AddrW : out std_logic_vector(15 downto 0) := (others => '0');
    nAddrW : out std_logic_vector(15 downto 0) := (others => '0');
    D : inout std_logic_vector(7 downto 0)
  );
end entity;

architecture decap of pokey_decap_sheet1 is
  signal aLat0 : std_logic := '0';
  signal aLat1 : std_logic := '0';
  signal aLat2 : std_logic := '0';
  signal aLat3 : std_logic := '0';
  signal aMid0 : std_logic := '0';
  signal aMid1 : std_logic := '0';
  signal aMid2 : std_logic := '0';
  signal aMid3 : std_logic := '0';
  signal bA0 : std_logic := '0';
  signal bA1 : std_logic := '0';
  signal bA2 : std_logic := '0';
  signal bA3 : std_logic := '0';
  signal csWr_n : std_logic := '0';
  signal n_1064_2628 : std_logic := '0';
  signal n_1080_2757 : std_logic := '0';
  signal n_1285_2666 : std_logic := '0';
  signal n_1385_2666 : std_logic := '0';
  signal n_1485_2666 : std_logic := '0';
  signal n_1585_2666 : std_logic := '0';
  signal n_810_2667 : std_logic := '0';
  signal n_810_2757 : std_logic := '0';
  signal n_865_2291 : std_logic := '0';
  signal n_876_2405 : std_logic := '0';
  signal n_876_2500 : std_logic := '0';
  signal n_945_2667 : std_logic := '0';
  signal n_945_2757 : std_logic := '0';
  signal nA0 : std_logic := '0';
  signal nA1 : std_logic := '0';
  signal nA2 : std_logic := '0';
  signal nA3 : std_logic := '0';
  signal nRowR_0 : std_logic := '0';
  signal nRowR_1 : std_logic := '0';
  signal nRowR_2 : std_logic := '0';
  signal nRowR_3 : std_logic := '0';
  signal nRowR_4 : std_logic := '0';
  signal nRowR_5 : std_logic := '0';
  signal nRowR_6 : std_logic := '0';
  signal nRowR_7 : std_logic := '0';
  signal nRowR_8 : std_logic := '0';
  signal nRowR_9 : std_logic := '0';
  signal nRowR_A : std_logic := '0';
  signal nRowR_D : std_logic := '0';
  signal nRowR_E : std_logic := '0';
  signal nRowR_F : std_logic := '0';
  signal oeb : std_logic := '0';
  signal rowR_0 : std_logic := '0';
  signal rowR_1 : std_logic := '0';
  signal rowR_2 : std_logic := '0';
  signal rowR_3 : std_logic := '0';
  signal rowR_4 : std_logic := '0';
  signal rowR_5 : std_logic := '0';
  signal rowR_6 : std_logic := '0';
  signal rowR_7 : std_logic := '0';
  signal rowR_8 : std_logic := '0';
  signal rowR_9 : std_logic := '0';
  signal rowR_A : std_logic := '0';
  signal rowR_D : std_logic := '0';
  signal rowR_E : std_logic := '0';
  signal rowR_F : std_logic := '0';
  signal rowW_0 : std_logic := '0';
  signal rowW_1 : std_logic := '0';
  signal rowW_2 : std_logic := '0';
  signal rowW_3 : std_logic := '0';
  signal rowW_4 : std_logic := '0';
  signal rowW_5 : std_logic := '0';
  signal rowW_6 : std_logic := '0';
  signal rowW_7 : std_logic := '0';
  signal rowW_8 : std_logic := '0';
  signal rowW_9 : std_logic := '0';
  signal rowW_A : std_logic := '0';
  signal rowW_B : std_logic := '0';
  signal rowW_D : std_logic := '0';
  signal rowW_E : std_logic := '0';
  signal rowW_F : std_logic := '0';
  signal selW_0 : std_logic := '0';
  signal selW_1 : std_logic := '0';
  signal selW_2 : std_logic := '0';
  signal selW_3 : std_logic := '0';
  signal selW_4 : std_logic := '0';
  signal selW_5 : std_logic := '0';
  signal selW_6 : std_logic := '0';
  signal selW_7 : std_logic := '0';
  signal selW_8 : std_logic := '0';
  signal selW_9 : std_logic := '0';
  signal selW_A : std_logic := '0';
  signal selW_B : std_logic := '0';
  signal selW_D : std_logic := '0';
  signal selW_E : std_logic := '0';
  signal selW_F : std_logic := '0';
begin
  oeb <= not n_865_2291 after TG;  -- INV @(865,2224)
  n_865_2291 <= not (PreS01 or n_876_2405) after TG;  -- NOR @(865,2291)
  n_810_2667 <= not n_810_2757 after TG;  -- INV @(810,2667)
  n_810_2757 <= not to_x01(RW) after TG;  -- INV @(810,2757)
  n_876_2405 <= not n_876_2500 after TG;  -- INV @(876,2405)
  n_876_2500 <= not (n_1080_2757 or n_810_2757 or n_945_2667) after TG;  -- NOR @(876,2500)
  n_945_2667 <= not n_945_2757 after TG;  -- INV @(945,2667)
  n_945_2757 <= not to_x01(CS0) after TG;  -- INV @(945,2757)
  csWr_n <= not n_1064_2628 after TG;  -- INV @(1064,2548)
  n_1064_2628 <= not (n_1080_2757 or n_810_2667 or n_945_2667) after TG;  -- NOR @(1064,2628)
  n_1080_2757 <= not to_x01(CS1) after TG;  -- INV @(1080,2757)
  bA3 <= not n_1285_2666 after TG;  -- INV @(1285,2602)
  n_1285_2666 <= not aLat3 after TG;  -- INV @(1285,2666)
  nA3 <= not aLat3 after TG;  -- INV @(1320,2644)
  bA2 <= not n_1385_2666 after TG;  -- INV @(1385,2602)
  n_1385_2666 <= not aLat2 after TG;  -- INV @(1385,2666)
  nA2 <= not aLat2 after TG;  -- INV @(1420,2644)
  bA1 <= not n_1485_2666 after TG;  -- INV @(1485,2602)
  nA1 <= not aLat1 after TG;  -- INV @(1520,2644)
  n_1485_2666 <= not aLat1 after TG;  -- INV @(1485,2666)
  bA0 <= not n_1585_2666 after TG;  -- INV @(1585,2602)
  n_1585_2666 <= not aLat0 after TG;  -- INV @(1585,2666)
  nA0 <= not aLat0 after TG;  -- INV @(1620,2644)
  nRowR_F <= not rowR_F after TG;  -- INV @(1734,257)
  nRowR_E <= not rowR_E after TG;  -- INV @(1734,327)
  nRowR_D <= not rowR_D after TG;  -- INV @(1734,397)
  nRowR_A <= not rowR_A after TG;  -- INV @(1734,467)
  nRowR_9 <= not rowR_9 after TG;  -- INV @(1734,537)
  nRowR_8 <= not rowR_8 after TG;  -- INV @(1734,607)
  nRowR_7 <= not rowR_7 after TG;  -- INV @(1734,677)
  nRowR_6 <= not rowR_6 after TG;  -- INV @(1734,747)
  nRowR_5 <= not rowR_5 after TG;  -- INV @(1734,817)
  nRowR_4 <= not rowR_4 after TG;  -- INV @(1734,887)
  nRowR_3 <= not rowR_3 after TG;  -- INV @(1734,957)
  nRowR_2 <= not rowR_2 after TG;  -- INV @(1734,1027)
  nRowR_1 <= not rowR_1 after TG;  -- INV @(1734,1097)
  nRowR_0 <= not rowR_0 after TG;  -- INV @(1734,1167)
  AddrR(15) <= not (nRowR_F or PreS01) after TG;  -- INV @(1798,257)
  AddrR(14) <= not (nRowR_E or PreS01) after TG;  -- INV @(1798,327)
  AddrR(13) <= not (nRowR_D or PreS01) after TG;  -- INV @(1798,397)
  AddrR(10) <= not (nRowR_A or PreS01) after TG;  -- INV @(1798,467)
  AddrR(9) <= not (nRowR_9 or PreS01) after TG;  -- INV @(1798,537)
  AddrR(8) <= not (nRowR_8 or PreS01) after TG;  -- INV @(1798,607)
  AddrR(7) <= not (nRowR_7 or PreS01) after TG;  -- INV @(1798,677)
  AddrR(6) <= not (nRowR_6 or PreS01) after TG;  -- INV @(1798,747)
  AddrR(5) <= not (nRowR_5 or PreS01) after TG;  -- INV @(1798,817)
  AddrR(4) <= not (nRowR_4 or PreS01) after TG;  -- INV @(1798,887)
  AddrR(3) <= not (nRowR_3 or PreS01) after TG;  -- INV @(1798,957)
  AddrR(2) <= not (nRowR_2 or PreS01) after TG;  -- INV @(1798,1027)
  AddrR(1) <= not (nRowR_1 or PreS01) after TG;  -- INV @(1798,1097)
  AddrR(0) <= not (nRowR_0 or PreS01) after TG;  -- INV @(1798,1167)

  -- NOR arrays (depletion pull-up, one pull-down transistor per circle)
  rowW_0 <= not (csWr_n or bA3 or bA2 or bA1 or bA0) after TG;
  rowW_1 <= not (csWr_n or bA3 or bA2 or bA1 or nA0) after TG;
  rowW_2 <= not (csWr_n or bA3 or bA2 or nA1 or bA0) after TG;
  rowW_3 <= not (csWr_n or bA3 or bA2 or nA1 or nA0) after TG;
  rowW_4 <= not (csWr_n or bA3 or nA2 or bA1 or bA0) after TG;
  rowW_5 <= not (csWr_n or bA3 or nA2 or bA1 or nA0) after TG;
  rowW_6 <= not (csWr_n or bA3 or nA2 or nA1 or bA0) after TG;
  rowW_7 <= not (csWr_n or bA3 or nA2 or nA1 or nA0) after TG;
  rowW_8 <= not (csWr_n or nA3 or bA2 or bA1 or bA0) after TG;
  rowW_9 <= not (csWr_n or nA3 or bA2 or bA1 or nA0) after TG;
  rowW_A <= not (csWr_n or nA3 or bA2 or nA1 or bA0) after TG;
  rowW_B <= not (csWr_n or nA3 or bA2 or nA1 or nA0) after TG;
  rowW_D <= not (csWr_n or nA3 or nA2 or bA1 or nA0) after TG;
  rowW_E <= not (csWr_n or nA3 or nA2 or nA1 or bA0) after TG;
  rowW_F <= not (csWr_n or nA3 or nA2 or nA1 or nA0) after TG;
  rowR_0 <= not (bA3 or bA2 or bA1 or bA0) after TG;
  rowR_1 <= not (bA3 or bA2 or bA1 or nA0) after TG;
  rowR_2 <= not (bA3 or bA2 or nA1 or bA0) after TG;
  rowR_3 <= not (bA3 or bA2 or nA1 or nA0) after TG;
  rowR_4 <= not (bA3 or nA2 or bA1 or bA0) after TG;
  rowR_5 <= not (bA3 or nA2 or bA1 or nA0) after TG;
  rowR_6 <= not (bA3 or nA2 or nA1 or bA0) after TG;
  rowR_7 <= not (bA3 or nA2 or nA1 or nA0) after TG;
  rowR_8 <= not (nA3 or bA2 or bA1 or bA0) after TG;
  rowR_9 <= not (nA3 or bA2 or bA1 or nA0) after TG;
  rowR_A <= not (nA3 or bA2 or nA1 or bA0) after TG;
  rowR_D <= not (nA3 or nA2 or bA1 or nA0) after TG;
  rowR_E <= not (nA3 or nA2 or nA1 or bA0) after TG;
  rowR_F <= not (nA3 or nA2 or nA1 or nA0) after TG;

  -- pass transistors
  pass(PreS01, aMid3, aLat3);  -- @(1275,2713)
  pass(PreS01, to_x01(A(3)), aMid3);  -- @(1274,2756)
  pass(PreS01, aMid2, aLat2);  -- @(1375,2713)
  pass(PreS01, to_x01(A(2)), aMid2);  -- @(1374,2756)
  pass(PreS01, aMid1, aLat1);  -- @(1475,2713)
  pass(PreS01, to_x01(A(1)), aMid1);  -- @(1474,2756)
  pass(PreS01, aMid0, aLat0);  -- @(1575,2713)
  pass(PreS01, to_x01(A(0)), aMid0);  -- @(1574,2756)
  pass(Phi2B, rowW_F, selW_F);  -- @(1670,1267)
  pass(Phi2B, rowW_E, selW_E);  -- @(1670,1347)
  pass(Phi2B, rowW_D, selW_D);  -- @(1670,1427)
  pass(Phi2B, rowW_B, selW_B);  -- @(1670,1507)
  pass(Phi2B, rowW_A, selW_A);  -- @(1670,1587)
  pass(Phi2B, rowW_9, selW_9);  -- @(1670,1667)
  pass(Phi2B, rowW_8, selW_8);  -- @(1670,1747)
  pass(Phi2B, rowW_7, selW_7);  -- @(1670,1827)
  pass(Phi2B, rowW_6, selW_6);  -- @(1670,1907)
  pass(Phi2B, rowW_5, selW_5);  -- @(1670,1987)
  pass(Phi2B, rowW_4, selW_4);  -- @(1670,2067)
  pass(Phi2B, rowW_3, selW_3);  -- @(1670,2147)
  pass(Phi2B, rowW_2, selW_2);  -- @(1670,2227)
  pass(Phi2B, rowW_1, selW_1);  -- @(1670,2307)
  pass(Phi2B, rowW_0, selW_0);  -- @(1670,2387)

  -- numbered cells, and what the script leaves to hand
  -- data pads. Writes: the circle on Phi2B is a pass transistor (there is no
  -- pull-up on that line). Reads: cell 7 drives the pad while oeb is low.
  data : for b in 0 to 7 generate
    signal i1, i2, i3, m : std_logic := '0';
  begin
    i1 <= not to_x01(D(b)) after TG;
    i2 <= not i1 after TG;
    i3 <= not i2 after TG;
    pass(Phi2B, i3, m);
    Dw(b) <= not m after TG;
    D(b) <= 'Z' after TG when oeb = '1' else Dr(b) after TG;
  end generate;

  -- write address drivers
  wF : entity work.cell_22 generic map (OPTION1 => true) port map (in_i => selW_F, c => Phi2B, q => AddrW(15), nq => nAddrW(15));
  wE : entity work.cell_22 port map (in_i => selW_E, c => Phi2B, q => AddrW(14), nq => nAddrW(14));
  wD : entity work.cell_22 port map (in_i => selW_D, c => Phi2B, q => AddrW(13), nq => nAddrW(13));
  wB : entity work.cell_22 port map (in_i => selW_B, c => Phi2B, q => AddrW(11), nq => open);
  wA : entity work.cell_22 port map (in_i => selW_A, c => Phi2B, q => AddrW(10), nq => open);
  w9 : entity work.cell_22 port map (in_i => selW_9, c => Phi2B, q => AddrW(9), nq => open);
  w8 : entity work.cell_22 generic map (OPTION1 => true) port map (in_i => selW_8, c => Phi2B, q => AddrW(8), nq => nAddrW(8));
  w7 : entity work.cell_22 port map (in_i => selW_7, c => Phi2B, q => AddrW(7), nq => nAddrW(7));
  w6 : entity work.cell_22 port map (in_i => selW_6, c => Phi2B, q => AddrW(6), nq => nAddrW(6));
  w5 : entity work.cell_22 port map (in_i => selW_5, c => Phi2B, q => AddrW(5), nq => nAddrW(5));
  w4 : entity work.cell_22 port map (in_i => selW_4, c => Phi2B, q => AddrW(4), nq => nAddrW(4));
  w3 : entity work.cell_22 port map (in_i => selW_3, c => Phi2B, q => AddrW(3), nq => nAddrW(3));
  w2 : entity work.cell_22 port map (in_i => selW_2, c => Phi2B, q => AddrW(2), nq => nAddrW(2));
  w1 : entity work.cell_22 port map (in_i => selW_1, c => Phi2B, q => AddrW(1), nq => nAddrW(1));
  w0 : entity work.cell_22 port map (in_i => selW_0, c => Phi2B, q => AddrW(0), nq => nAddrW(0));
end architecture;

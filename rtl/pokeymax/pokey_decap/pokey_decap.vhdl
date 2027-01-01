---------------------------------------------------------------------------
-- POKEY reference model: the chip at its pins (simulation only).
--
-- Logic from "ATARI Pokey reconstructed schematics" v1.3 by Jorge Cwik (ijor).
-- One entity for each sheet. This level has the clock generator, which is on
-- the sheet of cells, and the precharged internal read bus.
--
-- IRQ, SOD, BCLK, OCLK and PAD (the pots) only pull low: put 'H' on them
-- outside. AUD1-4 are the gates of the DAC's pull-down transistors, so an
-- AUDn is the channel's level 0-15. The chip ties all 16 to the one AUD pin.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity pokey_decap is
  port (
    PHI2 : in std_logic;
    A    : in std_logic_vector(3 downto 0);
    D    : inout std_logic_vector(7 downto 0);
    RW   : in std_logic;
    CS0  : in std_logic;                           -- active low
    CS1  : in std_logic;                           -- active high
    IRQ  : inout std_logic;
    K    : out std_logic_vector(5 downto 0);
    KR1  : in std_logic;
    KR2  : in std_logic;
    PAD  : inout std_logic_vector(7 downto 0);     -- P0-P7
    SID  : in std_logic;
    SOD  : inout std_logic;
    BCLK : inout std_logic;
    OCLK : inout std_logic;
    AUD1, AUD2, AUD3, AUD4 : out std_logic_vector(3 downto 0)
  );
end entity;

architecture decap of pokey_decap is
  signal phi, nPhi2, phi2i, s01, s02, Phi2B, PreS01, a1, a2, b1, b2 : std_logic := '0';
  signal DrLine : std_logic_vector(7 downto 0);                       -- what the cells pull low
  signal Dr     : std_logic_vector(7 downto 0) := (others => '1');    -- the bus, with its charge
  signal Dw     : std_logic_vector(7 downto 0);
  signal AddrR, AddrW, nAddrW : std_logic_vector(15 downto 0);
  signal Skctls : std_logic_vector(7 downto 0);
  signal Init, keybClk, audClock, sel15Khz : std_logic;
  signal Timer1, Timer2, Timer4, resyncTwoTones, resyncSerClk : std_logic;
  signal setSdiCompl, setSdoCompl, setFramerr, sdoFinish, siDelay, sdiBusy : std_logic;
begin
  -- clock generator. s01 is high while PHI2 is low, s02 while it is high.
  phi    <= to_x01(PHI2);
  nPhi2  <= not phi after TG;
  phi2i  <= not nPhi2 after TG;
  a1     <= not (phi2i or s02) after TG;
  a2     <= not a1 after TG;
  s01    <= not a2 after TG;
  b1     <= not (nPhi2 or s01) after TG;
  b2     <= not b1 after TG;
  s02    <= not b2 after TG;
  Phi2B  <= not nPhi2 after TG;
  PreS01 <= not phi after TG;

  -- internal read bus: precharged by PreS01, pulled low by the selected cells
  bus_keep : for b in 0 to 7 generate
    DrLine(b) <= 'Z';
    Dr(b) <= '1' after TP when PreS01 = '1' else
             '0' after TP when DrLine(b) = '0';
  end generate;

  sheet1 : entity work.pokey_decap_sheet1 port map (
    Phi2B => Phi2B, PreS01 => PreS01, RW => RW, CS0 => CS0, CS1 => CS1, A => A, D => D,
    Dr => Dr, Dw => Dw, AddrR => AddrR, AddrW => AddrW, nAddrW => nAddrW);

  sheet2 : entity work.pokey_decap_sheet2 port map (
    s01 => s01, s02 => s02, KR1 => KR1, KR2 => KR2, K => K, IRQ => IRQ, keybClk => keybClk,
    setSdiCompl => setSdiCompl, setSdoCompl => setSdoCompl, setFramerr => setFramerr,
    sdoFinish => sdoFinish, siDelay => siDelay, sdiBusy => sdiBusy,
    Timer1 => Timer1, Timer2 => Timer2, Timer4 => Timer4, Skctls => Skctls, Init => Init,
    Dr => DrLine, Dw => Dw, AddrR => AddrR, AddrW => AddrW, nAddrW => nAddrW);

  sheet3 : entity work.pokey_decap_sheet3 port map (
    s01 => s01, s02 => s02, Init => Init, sel15Khz => sel15Khz, Skctls => Skctls,
    audClock => audClock, keybClk => keybClk, PAD => PAD,
    Dr => DrLine, AddrR => AddrR, AddrW => AddrW);

  sheet4 : entity work.pokey_decap_sheet4 port map (
    s01 => s01, s02 => s02, Init => Init, audClock => audClock, sel15Khz => sel15Khz,
    resyncTwoTones => resyncTwoTones, resyncSerClk => resyncSerClk,
    Timer1 => Timer1, Timer2 => Timer2, Timer4 => Timer4,
    AUD1 => AUD1, AUD2 => AUD2, AUD3 => AUD3, AUD4 => AUD4,
    Dr => DrLine, Dw => Dw, AddrR => AddrR, AddrW => AddrW, nAddrW => nAddrW);

  sheet5 : entity work.pokey_decap_sheet5 port map (
    s01 => s01, s02 => s02, Init => Init, SID => SID, SOD => SOD, BCLK => BCLK, OCLK => OCLK,
    Timer1 => Timer1, Timer2 => Timer2, Timer4 => Timer4, Skctls => Skctls,
    resyncTwoTones => resyncTwoTones, resyncSerClk => resyncSerClk,
    setSdiCompl => setSdiCompl, setSdoCompl => setSdoCompl, setFramerr => setFramerr,
    sdoFinish => sdoFinish, siDelay => siDelay, sdiBusy => sdiBusy,
    Dr => DrLine, Dw => Dw, AddrR => AddrR, AddrW => AddrW, nAddrW => nAddrW);
end architecture;

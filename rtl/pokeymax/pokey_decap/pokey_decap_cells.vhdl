---------------------------------------------------------------------------
-- The numbered cells of the schematic's last sheet (simulation only).
-- The inputs s01 and s02 are the two non-overlapping clock phases.
---------------------------------------------------------------------------

-- Cell 1: tri-state latch. Cell 8: the same, with nLd readable through RdK (ALLPOT)
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity cell_1 is
  port (
    d : in std_logic;
    ld : in std_logic;
    nld : in std_logic;
    rd : in std_logic;
    rdk : in std_logic := '0';
    q : out std_logic := '0'
  );
end entity;

architecture decap of cell_1 is
  signal m, i : std_logic := '0';
  signal n : std_logic := '1';
begin
  mux2(ld, d, nld, i, m);
  n <= not m after TG;
  i <= not n after TG;
  q <= pull_low((rd and n) or (rdk and nld)) after TG;
end architecture;

-- Cell 2: D latch with preset and reset
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity cell_2 is
  port (
    s01 : in std_logic;
    s02 : in std_logic;
    d : in std_logic;
    ld : in std_logic;
    nld : in std_logic;
    p : in std_logic := '0';
    r : in std_logic := '0';
    q : out std_logic := '0'
  );
end entity;

architecture decap of cell_2 is
  signal m, l2, a, l1 : std_logic := '0';
begin
  mux2(ld, d, nld, q, m);
  pass(s02, m, l2);
  a <= not (l2 or p) after TG;
  pass(s01, a, l1);
  q <= not (l1 or r) after TG;
end architecture;

-- Cells 3 and 6: binary decrement. Cell 3: pa=s02, pb=s01. Cell 6: pa=s01, pb=s02
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity cell_3_6 is
  port (
    pa : in std_logic;
    pb : in std_logic;
    r : in std_logic;
    t : in std_logic;
    nt : in std_logic;
    q : out std_logic := '0';
    nq : out std_logic := '0';
    tnext : out std_logic := '0';
    ntnext : out std_logic := '0'
  );
end entity;

architecture decap of cell_3_6 is
  signal m, l, a : std_logic := '0';
begin
  mux2(t, q, nt, nq, m);
  pass(pa, m, l);
  a <= not (l or r) after TG;
  dyn_not(pb, a, nq);
  q <= not nq after TG;
  dyn_not(pa, nt or q, tnext);
  ntnext <= not tnext after TG;
end architecture;

-- Cell 4: D latch with comparator. mismatch drives the transistor on the C line
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity cell_4 is
  port (
    d : in std_logic;
    ld : in std_logic;
    nld : in std_logic;
    q : out std_logic := '0';
    mismatch : out std_logic := '0'
  );
end entity;

architecture decap of cell_4 is
  signal m : std_logic := '0';
  signal n : std_logic := '1';
begin
  mux2(ld, d, nld, q, m);
  n <= not m after TG;
  q <= not n after TG;
  mismatch <= not (d xor n) after TG;
end architecture;

-- Cell 5: D latch, Q output. Cell 12: D latch, nQ output
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity cell_5_12 is
  port (
    d : in std_logic;
    ld : in std_logic;
    nld : in std_logic;
    q : out std_logic := '0';
    nq : out std_logic := '1'
  );
end entity;

architecture decap of cell_5_12 is
  signal m : std_logic := '0';
begin
  mux2(ld, d, nld, q, m);
  nq <= not m after TG;
  q <= not nq after TG;
end architecture;

-- Cell 9: tri-state driver
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity cell_9 is
  port (
    in_i : in std_logic;
    rd : in std_logic;
    nq : out std_logic := '0'
  );
end entity;

architecture decap of cell_9 is
begin
  nq <= pull_low(in_i and rd) after TG;
end architecture;

-- Cell 11: sound DAC. on_o are the gates of the four pull-down transistors
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity cell_11 is
  port (
    nv0 : in std_logic;
    nv1 : in std_logic;
    nv2 : in std_logic;
    nv3 : in std_logic;
    vol_only : in std_logic;
    in_i : in std_logic;
    on0 : out std_logic := '0';
    on1 : out std_logic := '0';
    on2 : out std_logic := '0';
    on3 : out std_logic := '0'
  );
end entity;

architecture decap of cell_11 is
  signal n : std_logic := '0';
begin
  n <= not (vol_only or in_i) after TG;
  on0 <= not (nv0 or n) after TG;
  on1 <= not (nv1 or n) after TG;
  on2 <= not (nv2 or n) after TG;
  on3 <= not (nv3 or n) after TG;
end architecture;

-- Cells 15, 16, 17 and 25: shift register bit. Cell 15: load=LOAD, lin=In. Cell 16: load=R, lin=0.
-- Cell 17: load=SET, lin=1. Cell 25: no load
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity cell_15 is
  port (
    d : in std_logic;
    sh : in std_logic;
    tr : in std_logic;
    rec : in std_logic;
    load : in std_logic := '0';
    lin : in std_logic := '0';
    q : out std_logic := '0'
  );
end entity;

architecture decap of cell_15 is
  signal m : std_logic := '0';
  signal n2 : std_logic := '1';
  signal n : std_logic := '1';
begin
  mux3(load, lin, sh, d, rec, q, m);
  n <= not m after TG;
  pass(tr, n, n2);
  q <= not n2 after TG;
end architecture;

-- Cell 20: binary decrement with load, and a delayed borrow
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity cell_20 is
  port (
    s01 : in std_logic;
    s02 : in std_logic;
    d : in std_logic;
    wr : in std_logic;
    nwr : in std_logic;
    ld : in std_logic;
    cr : in std_logic;
    ncr : in std_logic;
    bor : out std_logic := '0';
    nbor : out std_logic := '0'
  );
end entity;

architecture decap of cell_20 is
  signal m, i, c, a, b, e, f, l1 : std_logic := '0';
  signal n : std_logic := '1';
begin
  mux2(wr, d, nwr, i, m);
  n <= not m after TG;
  i <= not n after TG;
  mux3(ld, n, cr, b, ncr, a, c);
  dyn_not(s02, c, e);
  dyn_not(s01, e, a);
  b <= not a after TG;
  dyn_not(s02, ncr or ld or b, f);
  pass(s01, f, l1);
  nbor <= not (l1 or ld) after TG;
  bor <= not (ld or nbor) after TG;
end architecture;

-- Cells 21 and 22: write address driver. OPTION1 also holds nQ low while C is high
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity cell_22 is
  generic (OPTION1 : boolean := false);
  port (
    in_i : in std_logic;
    c : in std_logic;
    q : out std_logic := '0';
    nq : out std_logic := '0'
  );
end entity;

architecture decap of cell_22 is
  signal n, o1 : std_logic := '0';
begin
  n <= not in_i after TG;
  q <= not (n or c) after TG;
  o1 <= c when OPTION1 else '0';
  nq <= not (q or o1) after TG;
end architecture;

-- Cell 23: binary decrement with preset, no borrow delay
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity cell_23 is
  port (
    s01 : in std_logic;
    s02 : in std_logic;
    p : in std_logic;
    cr : in std_logic;
    ncr : in std_logic;
    q : out std_logic := '0';
    nq : out std_logic := '0';
    bor : out std_logic := '0';
    nbor : out std_logic := '0'
  );
end entity;

architecture decap of cell_23 is
  signal m, a, l : std_logic := '0';
begin
  mux2(cr, q, ncr, nq, m);
  dyn_not(s01, m, a);
  pass(s02, a, l);
  nq <= not (l or p) after TG;
  q <= not nq after TG;
  bor <= not (ncr or q) after TG;
  nbor <= not bor after TG;
end architecture;

-- Cell 24: binary decrement with load, no borrow delay. OPTION1 takes Ld off the nBOR gate
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity cell_24 is
  generic (OPTION1 : boolean := false);
  port (
    s01 : in std_logic;
    s02 : in std_logic;
    d : in std_logic;
    wr : in std_logic;
    nwr : in std_logic;
    ld : in std_logic;
    cr : in std_logic;
    ncr : in std_logic;
    bor : out std_logic := '0';
    nbor : out std_logic := '0'
  );
end entity;

architecture decap of cell_24 is
  signal m, i, c, a, b, e, lo : std_logic := '0';
  signal n : std_logic := '1';
begin
  mux2(wr, d, nwr, i, m);
  n <= not m after TG;
  i <= not n after TG;
  mux3(ld, n, cr, b, ncr, a, c);
  dyn_not(s02, c, e);
  dyn_not(s01, e, a);
  b <= not a after TG;
  bor <= not (ld or ncr or b) after TG;
  lo <= '0' when OPTION1 else ld;
  nbor <= not (lo or bor) after TG;
end architecture;

-- Cell 26: pot line latch
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use work.pokey_decap_pkg.all;

entity cell_26 is
  port (
    s01 : in std_logic;
    s02 : in std_logic;
    in_i : in std_logic;
    nq : out std_logic := '0'
  );
end entity;

architecture decap of cell_26 is
  signal m, i : std_logic := '0';
  signal n : std_logic := '1';
begin
  mux2(s02, in_i, s01, i, m);
  n <= not m after TG;
  i <= not n after TG;
  nq <= not i after TG;
end architecture;

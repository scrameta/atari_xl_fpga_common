---------------------------------------------------------------------------
-- Transistor-level primitives for the POKEY reference model (simulation only).
--
-- The logic follows "ATARI Pokey reconstructed schematics" v1.3 by Jorge Cwik
-- (ijor), which were reverse engineered from the die. See README.md.
--
-- A gate has a delay of TG and a pass transistor TP. The real chip relies on
-- that order in a few places (a latch closes before its data changes).
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;

package pokey_decap_pkg is
  constant TG : time := 1 ns;     -- gate
  constant TP : time := 100 ps;   -- pass transistor
  constant TF : time := 3 ns;     -- the feedback one of a latch: more than half the loop's delay,
                                  -- so that a runt pulse dies instead of going round for ever

  -- A gate drawn with a 1 or a 2 inside: its inputs come through pass
  -- transistors clocked by s01 or s02, and the gate input holds the charge.
  procedure dyn_not(phi : std_logic; a : std_logic; signal y : out std_logic);
  -- One pass transistor into a node that holds its charge.
  procedure pass(g : std_logic; a : std_logic; signal m : out std_logic);
  -- Two (three) pass transistors into such a node. The last is the feedback.
  procedure mux2(g1, a1, g2, a2 : std_logic; signal m : out std_logic);
  procedure mux3(g1, a1, g2, a2, g3, a3 : std_logic; signal m : out std_logic);
  -- Transistor(s) to ground on a line that is pulled up or precharged elsewhere.
  function pull_low(on_i : std_logic) return std_logic;
end package;

package body pokey_decap_pkg is
  procedure dyn_not(phi : std_logic; a : std_logic; signal y : out std_logic) is
  begin
    if phi = '1' then y <= not a after TG; end if;
  end procedure;

  procedure pass(g : std_logic; a : std_logic; signal m : out std_logic) is
  begin
    if g = '1' then m <= a after TP; end if;
  end procedure;

  procedure mux2(g1, a1, g2, a2 : std_logic; signal m : out std_logic) is
  begin
    if g1 = '1' then m <= a1 after TP;
    elsif g2 = '1' then m <= a2 after TF; end if;
  end procedure;

  procedure mux3(g1, a1, g2, a2, g3, a3 : std_logic; signal m : out std_logic) is
  begin
    if g1 = '1' then m <= a1 after TP;
    elsif g2 = '1' then m <= a2 after TP;
    elsif g3 = '1' then m <= a3 after TF; end if;
  end procedure;

  function pull_low(on_i : std_logic) return std_logic is
  begin
    if on_i = '1' then return '0'; else return 'Z'; end if;
  end function;
end package body;

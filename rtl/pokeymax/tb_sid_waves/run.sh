#!/bin/bash
# The combined waves in logic, and from the formula, against the captures, every point, with GHDL.
# To remake SID/wave_logic.vhdl: ./make_wave_logic.py
set -e
cd "$(dirname "$0")"
W=$(mktemp -d); trap 'rm -rf $W' EXIT
ghdl -a --std=93 --workdir=$W ../SID/wave_logic.vhdl ../SID/wave_logic_mux.vhdl
ghdl -a --std=93 --workdir=$W tb_sid_wave_logic.vhdl
ghdl --elab-run --std=93 --workdir=$W tb_sid_wave_logic -gcaptured=captured_waves.txt
ghdl -a --std=93 --workdir=$W ../SID/wave_formula_step.vhdl ../SID/wave_formula.vhdl ../SID/wave_constants.vhdl ../SID/wave_formula_mux.vhdl tb_sid_wave_formula.vhdl
for bits in 1 2; do
  ghdl --elab-run --std=93 --workdir=$W tb_sid_wave_formula -gcaptured=captured_waves.txt -gbits=$bits --ieee-asserts=disable-at-0
done

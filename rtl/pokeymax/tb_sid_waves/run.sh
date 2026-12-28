#!/bin/bash
# The combined waves in logic against the captures, every point, with GHDL.
# To remake SID/wave_logic.vhdl: ./make_wave_logic.py
set -e
cd "$(dirname "$0")"
W=$(mktemp -d); trap 'rm -rf $W' EXIT
ghdl -a --std=93 --workdir=$W ../SID/wave_logic.vhdl ../SID/wave_logic_mux.vhdl
ghdl -a --std=93 --workdir=$W tb_sid_wave_logic.vhdl
ghdl --elab-run --std=93 --workdir=$W tb_sid_wave_logic -gcaptured=captured_waves.txt

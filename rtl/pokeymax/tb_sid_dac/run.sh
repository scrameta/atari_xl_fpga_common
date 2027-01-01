#!/bin/bash
# The 6581's uneven DACs, with GHDL.
set -e
cd "$(dirname "$0")"
W=$(mktemp -d); trap 'rm -rf $W' EXIT
O="--std=08 --workdir=$W"
ghdl -a $O ../SID/amplitudeModulator.vhdl ../SID/preFilterSum.vhdl tb_sid_dac.vhdl
ghdl --elab-run $O tb_sid_dac --ieee-asserts=disable-at-0

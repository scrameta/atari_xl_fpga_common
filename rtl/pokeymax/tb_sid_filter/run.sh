#!/bin/bash
# The 6581's filter distortion, and the sum after the filter, with GHDL.
set -e
cd "$(dirname "$0")"
W=$(mktemp -d); trap 'rm -rf $W' EXIT
O="--std=08 --workdir=$W"
ghdl -a $O ../SID/f_distortion.vhdl ../SID/f_distortion_mux.vhdl tb_f_distortion.vhdl tb_f_distortion_mux.vhdl ../SID/postFilterSum.vhdl tb_postFilterSum.vhdl
ghdl --elab-run $O tb_f_distortion --ieee-asserts=disable-at-0
ghdl --elab-run $O tb_f_distortion_mux --ieee-asserts=disable-at-0
ghdl --elab-run $O tb_postFilterSum --ieee-asserts=disable-at-0

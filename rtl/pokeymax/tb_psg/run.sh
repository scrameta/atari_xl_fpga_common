#!/bin/bash
# The PSG against the AY-3-8910's die, and the mixing of the two PSGs, with GHDL.
# To remake ay_die.txt: ./make_ay_die.py
set -e
cd "$(dirname "$0")"
W=$(mktemp -d); trap 'rm -rf $W' EXIT
O="--std=08 -fsynopsys -frelaxed --workdir=$W"
ghdl -a $O ../common_functions.vhdl ../audiotypes.vhdl ../../components/{complete_address_decoder,synchronizer}.vhd* \
  ../ext_clock_enable.vhdl ../PSG/{freqdiv,noise,mixer,volume,envelope,top,volume_profile,pair}.vhdl tb_psg.vhdl tb_psg_pair.vhdl
ghdl -r $O tb_psg -gdie=ay_die.txt --ieee-asserts=disable-at-0
for latency in 1 2 4 6; do
  ghdl -r $O tb_psg_pair -glatency=$latency --ieee-asserts=disable-at-0
done
echo "ALL PASSED"

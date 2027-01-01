#!/bin/bash
# The GTIA core against the die of the NTSC GTIA, with GHDL. Prints the number of half colour clocks that differ.
# usage: run.sh [scenario] [-v] [-early=n]    see compare.py
set -e
cd "$(dirname "$0")"
W=$(mktemp -d); trap 'rm -rf $W' EXIT
ghdl -a --std=08 -fsynopsys -frelaxed --workdir=$W \
  ../../components/{complete_address_decoder,delay_line}.vhdl \
  ../{simple_counter,wide_delay_line,gtia_player,gtia_priority,gtia_priority_store,gtia}.vhdl \
  gtia_die_player.vhdl gtia_die.vhdl tb_gtia_die.vhdl 2>$W/log || { cat $W/log; exit 1; }
python3 compare.py $W "$@"

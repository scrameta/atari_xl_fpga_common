#!/bin/bash
# GHDL (4.x) test that save_logic=1 acts like save_logic=0. usage: ./run.sh
set -e
cd "$(dirname "$0")/../.."
W=$(mktemp -d); trap 'rm -rf $W' EXIT
O="--std=08 -frelaxed -Wno-hide -Wno-library -Wno-binding --workdir=$W"
ghdl -i $O components/complete_address_decoder.vhdl a8core/reg_file.vhdl pokeymax/tables.vhdl \
  pokeymax/SID/filter_tables.vhdl pokeymax/AMY/amy1_image.vhd a8core/tb_save_logic/tb_save_logic.vhd
ghdl -m $O tb_save_logic
(cd $W && ghdl -r $O tb_save_logic --ieee-asserts=disable)

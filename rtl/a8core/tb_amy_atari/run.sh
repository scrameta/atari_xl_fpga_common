#!/bin/bash
# GHDL (4.x, mcode) test of AMY in the Atari core's PokeyMAX. usage: ./run.sh [ms to play]
set -e -o pipefail
cd "$(dirname "$0")/../.."
W=$(mktemp -d); trap 'rm -rf $W' EXIT
O="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared -Wno-library -Wno-binding --workdir=$W"
# GHDL wants an "others" in adpcm.vhdl's case; Quartus doesn't
sed 's/^when "111" =>/when others =>/' pokeymax/sample/adpcm.vhdl > $W/adpcm.vhdl
ghdl -i $O $(ls pokeymax/*.vhd* pokeymax/{covox,PSG,SID,pokey}/*.vhd* pokeymax/sample/*.vhdl | grep -v adpcm.vhdl) $W/adpcm.vhdl \
  $(ls pokeymax/AMY/*.vhd | grep -v 'flat\|altera') \
  components/{complete_address_decoder,synchronizer,delay_line,latch_delay_line,generic_ram_infer,simple_low_pass_filter,syncreset_enable_divider,mult_infer}.vhd* \
  a8core/{pokeymax_atari,reg_file,wide_delay_line}.vhd* a8core/tb_amy_atari/tb_amy_atari.vhd
ghdl -m $O tb_amy_atari
ghdl -r $O tb_amy_atari -gplay_ms=${1:-6} --ieee-asserts=disable | tee $W/log
grep -q PASSED $W/log

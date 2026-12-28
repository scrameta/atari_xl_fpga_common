#!/bin/bash
# GHDL (4.x, mcode) test of PokeyMAX's SIDs in the Atari core. usage: ./run.sh (4 minutes)
set -e -o pipefail
cd "$(dirname "$0")/../.."
W=$(mktemp -d); trap 'rm -rf $W' EXIT
O="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared -Wno-library -Wno-binding --workdir=$W"
# GHDL wants an "others" in adpcm.vhdl's case; Quartus doesn't
sed 's/^when "111" =>/when others =>/' pokeymax/sample/adpcm.vhdl > $W/adpcm.vhdl
ghdl -i $O $(ls pokeymax/*.vhd* pokeymax/{covox,PSG,SID,pokey}/*.vhd* pokeymax/sample/*.vhdl | grep -v adpcm.vhdl) $W/adpcm.vhdl \
  $(ls pokeymax/AMY/*.vhd | grep -v 'flat\|altera') \
  components/{complete_address_decoder,synchronizer,delay_line,latch_delay_line,generic_ram_infer,simple_low_pass_filter,syncreset_enable_divider,mult_infer}.vhd* \
  a8core/{pokeymax_atari,reg_file,wide_delay_line}.vhd* a8core/tb_sid_atari/tb_sid_atari.vhd
ghdl -m $O tb_sid_atari
fail=0; pids=""
for g in "-gsid=0 -gsidtype=0" "-gsid=1 -gsidtype=0" "-gsid=0 -gsidtype=1" "-gsid=1 -gsidtype=1"; do
  ghdl -r $O tb_sid_atari $g --ieee-asserts=disable > "$W/log.$g" 2>&1 & pids="$pids $!"
done
for p in $pids; do wait $p || fail=1; done
grep -h "report note\|failure\|error" $W/log.* || true
[ $fail = 0 ] && echo "ALL PASSED" || { echo FAILED; exit 1; }

#!/bin/bash
# GHDL (4.x, mcode) test of PokeyMAX in the Atari core, with its sample RAM in SDRAM. usage: ./run.sh [first seed]
set -e
cd "$(dirname "$0")/../.."
W=$(mktemp -d); trap 'rm -rf $W' EXIT
O="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared -Wno-library -Wno-binding --workdir=$W"
# GHDL wants an "others" in adpcm.vhdl's case; Quartus doesn't
sed 's/^when "111" =>/when others =>/' pokeymax/sample/adpcm.vhdl > $W/adpcm.vhdl
ghdl -i $O $(ls pokeymax/*.vhd* pokeymax/{covox,PSG,SID,pokey}/*.vhd* pokeymax/sample/*.vhdl | grep -v adpcm.vhdl) $W/adpcm.vhdl \
  $(ls pokeymax/AMY/*.vhd | grep -v 'flat\|altera') \
  components/{complete_address_decoder,synchronizer,delay_line,latch_delay_line,generic_ram_infer,simple_low_pass_filter,syncreset_enable_divider,mult_infer}.vhd* \
  a8core/{address_decoder,address_decoder_pkg,ram_banks,freezer_area,atari_map,atari5200_map,pbi_cycles,memory_arbiter,memory_data_select,sdram_address,vbxe_hide,firmware_address_pkg,memory_access_pkg,memory_share,firmware_port,memory_masters,mmu,pbi_area,pokeymax_atari,pokeymax_settings_store,reg_file,cart_logic,freezer_logic,wide_delay_line,enable_divider}.vhd* \
  a8core/tb_pokeymax_atari/tb_pokeymax_atari.vhd \
  $(ls components/sdram_*.vhdl | grep -v statemachine) components/tb_sdram/sdram_model.vhd
ghdl -m $O tb_pokeymax_atari
# the pattern that ANTIC reads, for the SDRAM model
python3 -c 'for i in range(0x4000): print("%02x" % ((i*7+i//256)%256 if i>=0x2000 else 0))' > $W/pattern.hex
fail=0; pids=""; s=${1:-1}
for g in "-gfast_bits=0" "-gfast_bits=11" "-gfast_bits=0 -gturbo=1" "-gfast_bits=11 -gcycle_length=16 -gsdram_max=8" \
  "-gown_port=1" "-gown_port=1 -gfast_bits=11" "-gown_port=1 -gfast_bits=11 -gturbo=1" "-gown_port=1 -gturbo=1" "-gown_port=1 -gcalm=1" "-gown_port=1 -gcalm=1 -gfast_bits=11" \
  "-gfifo=0" "-gmode=1" "-gmode=1 -gfifo=0" "-gmode=2" "-gmode=2 -gfifo=0" "-gstore=1" "-gstore=1 -gturbo=1" "-gsave_logic=1" "-gsave_logic=1 -gstore=1" "-gsave_logic=1 -gown_port=1 -gfast_bits=11 -gturbo=1"; do
  (cd $W; exec ghdl -r $O tb_pokeymax_atari -gseed=$s $g --ieee-asserts=disable > $W/log.$s 2>&1) & pids="$pids $!"; s=$((s+1))
done
for p in $pids; do wait $p || fail=1; done
grep -h "report note\|failure\|error" $W/log.* || true
[ $fail = 0 ] && echo "ALL PASSED" || { echo FAILED; exit 1; }

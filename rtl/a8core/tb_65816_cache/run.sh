#!/bin/bash
# Full-core simulation of Step 5: 65816 + cpu_cache + real sdram_multiport + 32MB sdram_model.
# Also verifies strict VHDL-93 compilation of all Step 5 files.
set -e
cd "$(dirname "$0")/../.."
GHDL=${GHDL:-ghdl}
W=$(mktemp -d)
trap 'rm -rf $W' EXIT

echo "1. Checking VHDL-93 compatibility..."
$GHDL -a --std=93 -fsynopsys -fexplicit -Wno-hide --workdir=$W \
	components/sdram_pkg.vhdl \
	cpu_65816/cpu_65816_pkg.vhdl cpu_65816/cpu_65816.vhdl \
	cpu_cache/cpu_cache_ram.vhdl cpu_cache/cpu_write_buffer.vhdl \
	cpu_cache/cpu_cache.vhdl cpu_cache/cpu_cache_flat.vhdl \
	a8core/address_decoder_pkg.vhdl a8core/cpu6502_map_table.vhdl \
	a8core/cpu_decoder_arbiter.vhdl a8core/cpu65816_cache_bridge.vhdl
rm -f $W/*.cf $W/*.o

echo "2. Assembling Step 5 test ROM..."
ca65 --cpu 65816 -o $W/program.o a8core/tb_65816_cache/program.s
ld65 -t none -S 49152 -o $W/program.bin $W/program.o

echo "3. Building full-core + real SDRAM simulation..."
mkdir -p $W/src
O="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared -Wno-library -Wno-binding --workdir=$W"
for f in pokeymax/*.vhd* pokeymax/{covox,PSG,SID,pokey,sample,AMY}/*.vhd* \
         components/*.vhd* components/tb_sdram/sdram_model.vhd \
         a8core/*.vhd* cpu_65816/*.vhdl cpu_cache/*.vhdl \
         a8core/tb_65816_cache/*.vhd; do
	case $f in pokeymax/AMY/*flat*|pokeymax/AMY/*altera*|a8core/atari800xl.vhd|a8core/*helloworld*|a8core/atari800nx*|a8core/*simple*sdram*|a8core/internalromram_*|a8core/pbi6502.vhd) ;;
	*) cp "$f" "$W/src/${f//\//_}" ;; esac
done

python3 - $W/src <<'P'
import re, sys
d = sys.argv[1]+'/'
def edit(f, *subs):
    s = open(d+f, encoding='latin-1').read()
    for a, b, n in subs:
        s, m = re.subn(a, b, s, flags=re.M)
        assert m == n, (f, a, m)
    open(d+f, 'w', encoding='latin-1').write(s)
edit('pokeymax_sample_adpcm.vhdl', (r'^when "111" =>', 'when others =>', 1))
edit('a8core_cpu_65xx_a.vhd', (r'^(\s*)("[01-]{4}" & "[01-]{6}" & [^,\n]*?)(,?\s*--)', r"\1unsigned'(\2)\3", 256))
P

cd $W
$GHDL -i $O src/*
$GHDL -m $O tb_65816_cache

echo "4. Running tb_65816_cache (32x cached + 1x<->32x switch + 15MB SDRAM + DMA)..."
$GHDL -r $O tb_65816_cache -ginitial_turbo=32 --ieee-asserts=disable

echo "ALL STEP 5 65816 CACHE TESTS PASSED"

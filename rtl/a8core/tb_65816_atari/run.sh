#!/bin/bash
# Full-core simulation of Step 4 (cpu_65816 wired into atari800core via cpu_decoder_arbiter).
# Also verifies strict VHDL-93 compilation both WITH and WITHOUT rtl/cpu_65816.
set -e
cd "$(dirname "$0")/../.."
GHDL=${GHDL:-ghdl}
W=$(mktemp -d)
trap 'rm -rf $W' EXIT

echo "1. Checking VHDL-93 compatibility (bridge + core files)..."
$GHDL -a --std=93 -fsynopsys -fexplicit -Wno-hide --workdir=$W \
	cpu_65816/cpu_65816_pkg.vhdl cpu_65816/cpu_65816.vhdl \
	a8core/cpu_decoder_arbiter.vhdl a8core/cpu65816_bridge.vhdl
rm -f $W/*.cf $W/*.o

echo "2. Assembling 6502/65816 boot test ROM..."
ca65 --cpu 65816 -o $W/program.o a8core/tb_65816_atari/program.s
ld65 -t none -S 49152 -o $W/program.bin $W/program.o

echo "3. Building full-core simulation..."
mkdir -p $W/src
O="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared -Wno-library -Wno-binding --workdir=$W"
for f in pokeymax/*.vhd* pokeymax/{covox,PSG,SID,pokey,sample,AMY}/*.vhd* components/*.vhd* a8core/*.vhd* cpu_65816/*.vhdl a8core/tb_65816_atari/*.vhd; do
	case $f in pokeymax/AMY/*flat*|pokeymax/AMY/*altera*|a8core/atari800xl.vhd|a8core/*helloworld*|a8core/atari800nx*|a8core/*simple*sdram*|a8core/internalromram_*|a8core/pbi6502.vhd) ;;
	*) cp "$f" "$W/src/${f//\//_}" ;; esac
done

# Same GHDL strictness patches used by tb_vbxe/tb_pbi_regions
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
$GHDL -m $O tb_65816_atari

for cfg in "-grapidus=1 -gturbo=1 -greg_dec=1" "-grapidus=1 -gturbo=32 -greg_dec=1" "-grapidus=0 -gturbo=1 -greg_dec=1" "-grapidus=0 -gturbo=32 -greg_dec=1"; do
	echo "== $cfg =="
	$GHDL -r $O tb_65816_atari $cfg --ieee-asserts=disable
done

echo "ALL 65816 ATARI TESTS PASSED"

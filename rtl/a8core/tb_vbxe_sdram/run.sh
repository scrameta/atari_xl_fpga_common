#!/bin/bash
# GHDL 4.x test of the whole core with VBXE in SDRAM. usage: ./run.sh [torture]. Needs ca65 and ld65 of cc65
# Takes one to two hours, and 4 CPUs. First tb_vbxe_ports, a few minutes, which has only the memory. GHDL=ghdl-gcc FLAGS=-Wc,-O1 is slower to compile and quicker to run.
# torture: instead testbench/vbxe_torture's program, with PokeyMAX's sample engine in the same SDRAM. About half an hour
set -e
cd "$(dirname "$0")/../.."
GHDL=${GHDL:-ghdl}
W=$(mktemp -d); trap 'rm -rf $W' EXIT
O="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared -Wno-library -Wno-binding --workdir=$W"
# copy with the path in the name, as several files are called top.vhdl. Leaves out what the core doesn't use
mkdir $W/src
for f in pokeymax/*.vhd* pokeymax/{covox,PSG,SID,pokey,sample,AMY}/*.vhd* components/*.vhd* a8core/*.vhd* a8core/vbxe/{vbxe,vbxe_blitter}.vhdl a8core/vbxe/vbxe_{blitter_slots,sdram*}.vhdl a8core/tb_vbxe/vbxe_ram_sim.vhd a8core/tb_vbxe_sdram/*.vhd components/tb_sdram/sdram_model.vhd; do
  case $f in pokeymax/AMY/*flat*|pokeymax/AMY/*altera*|a8core/atari800xl.vhd|a8core/*helloworld*|a8core/atari800nx*|a8core/*simple*sdram*|a8core/internalromram_*|a8core/pbi6502.vhd) ;;
  *) cp $f $W/src/${f//\//_} ;; esac
done
# GHDL is stricter than Quartus about complete cases, slices of conversions and nested aggregates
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
edit('a8core_vbxe_vbxe.vhdl',
    (r'when "11" => (\s*gtia_prior_mod\(7 downto 4\) <= "1000")', r'when others =>\1', 1),
    (r'when "11" => ov_prior', 'when others => ov_prior', 1),
    (r'when "00" \| "11" => -- Narrow', 'when "00" => -- Narrow', 1),
    (r'(x"D0" then xdl_field_end <= \'1\'; end if;)', r"""\1
			when others => -- Narrow
				if gtia_hpos = x"3C" then xdl_field_start <= '1'; end if;
				if gtia_hpos = x"BC" then xdl_field_end <= '1'; end if;""", 1))
P
ca65 -o $W/program.o a8core/tb_vbxe_sdram/program.s; ld65 -t none -S 49152 -o $W/program.bin $W/program.o
T=../testbench/vbxe_torture
ca65 -D SIM=1 -o $W/torture.o $T/torture.s; ld65 -C $T/sim.cfg -o $W/torture.bin $W/torture.o
ca65 -D SIM=1 -D WRONG_PIXEL=1 -o $W/wrong.o $T/torture.s; ld65 -C $T/sim.cfg -o $W/wrong.bin $W/wrong.o
cd $W
$GHDL -i $O src/*
top=tb_vbxe_sdram; runs=("-gturbo=1" "-gturbo=1 -gsample_period=12" "-gturbo=8" "-gturbo=32")
if [ "$1" = torture ]; then
  top=tb_vbxe_torture; runs=("-gturbo=1" "-gturbo=2 -grounds=12" "-gturbo=32 -grounds=40" "-gturbo=32 -gprogram=wrong.bin -gwrong_pixel=true")
else
$GHDL -m $O $FLAGS tb_vbxe_ports
$GHDL -r $O tb_vbxe_ports --ieee-asserts=disable
fi
$GHDL -m $O $FLAGS $top
fail=0; pids=""
n=0
for g in "${runs[@]}"; do
  n=$((n+1)); $GHDL -r $O $top $g --ieee-asserts=disable > log.$n 2>&1 & pids="$pids $!"
done
for p in $pids; do wait $p || fail=1; done
grep -h "report note\|failure\|error" log.* || true
[ $fail = 0 ] && echo "ALL PASSED" || { echo FAILED; exit 1; }

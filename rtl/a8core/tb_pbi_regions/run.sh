#!/bin/bash
# GHDL 4.x test of the core with a cartridge and a PBI device, see tb_pbi_regions.vhd. usage: ./run.sh. Needs ca65 and ld65 of cc65
# GHDL=ghdl-gcc FLAGS=-Wc,-O1 is slower to compile and quicker to run. Then it takes about half an hour with 4 CPUs.
set -e
cd "$(dirname "$0")/../.."
GHDL=${GHDL:-ghdl}
W=$(mktemp -d); [ -n "$KEEP" ] && echo $W || trap 'rm -rf $W' EXIT
O="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared -Wno-library -Wno-binding --workdir=$W"
# copy with the path in the name, as several files are called top.vhdl. Leaves out what the core doesn't use
mkdir $W/src
for f in pokeymax/*.vhd* pokeymax/{covox,PSG,SID,pokey,sample,AMY}/*.vhd* components/*.vhd* a8core/*.vhd* a8core/vbxe/{vbxe,vbxe_blitter}.vhdl a8core/tb_vbxe/vbxe_ram_sim.vhd a8core/tb_pbi_regions/*.vhd; do
  case $f in pokeymax/AMY/*flat*|pokeymax/AMY/*altera*|a8core/atari800xl.vhd|a8core/*helloworld*|a8core/atari800nx*|a8core/*simple*sdram*|a8core/internalromram_*) ;;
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
# what the test bench watches
edit('a8core_atari800core.vhd', (r'^ENTITY atari800core IS', r'use work.tb_watch.all;\n\g<0>', 1), (r'^ENABLE_179_EARLY <= ANTIC_ENABLE_179;', r'''\g<0>
work.tb_watch.antic_fetch <= ANTIC_FETCH;
work.tb_watch.antic_ready <= MEMORY_READY_ANTIC;
work.tb_watch.antic_addr <= ANTIC_ADDR;
work.tb_watch.antic_data <= MEMORY_DATA;
work.tb_watch.old_enable <= ENABLE_179_MEMWAIT;''', 1))
# a reserved word in VHDL-2008
edit('a8core_pbi6502.vhd', (r'^\tRELEASE\b', '\tRELEASE_CYCLE', 2))
edit('a8core_vbxe_vbxe.vhdl',
    (r'when "11" => (\s*gtia_prior_mod\(7 downto 4\) <= "1000")', r'when others =>\1', 1),
    (r'when "11" => ov_prior', 'when others => ov_prior', 1),
    (r'when "00" \| "11" => -- Narrow', 'when "00" => -- Narrow', 1),
    (r'(x"D0" then xdl_field_end <= \'1\'; end if;)', r"""\1
			when others => -- Narrow
				if gtia_hpos = x"3C" then xdl_field_start <= '1'; end if;
				if gtia_hpos = x"BC" then xdl_field_end <= '1'; end if;""", 1))
P
for p in "program 49152" "cart 40960"; do set -- $p
  ca65 -o $W/$1.o a8core/tb_pbi_regions/$1.s; ld65 -t none -S $2 -o $W/$1.bin $W/$1.o; done
cd $W
$GHDL -i $O src/*
$GHDL -m $O $FLAGS tb_pbi_regions
fail=0; n=0
start() {
  n=$((n+1)); echo "$*" > name.$n
  while [ $(jobs -rp | wc -l) -ge $(nproc) ]; do sleep 0.5; done
  { $GHDL -r $O tb_pbi_regions $* --ieee-asserts=disable > log.$n 2>&1 || echo FAILED >> log.$n; } &
}
start -gregions=0 -gvbxe=0 -glatency=8 # here the memory only has what the bus leaves of the cycle
start -gregions=0 -gvbxe=1 -glatency=8 # only for its picture
start -gvbxe=0
start -gvbxe=1
start -gvbxe=0 -gturbo=2
start -gvbxe=1 -gturbo=4
start -gvbxe=0 -gturbo=32
start -gvbxe=1 -gturbo=32
wait
for i in $(seq 1 $n); do echo "== $(cat name.$i)"; sed 's/^.*(report note): //;s/^.*(assertion /(/' log.$i; done
# ANTIC and GTIA don't depend on the 6502's speed, so the picture must be the same
for v in 0 1; do
  [ $(for i in $(seq 1 $n); do case "$(cat name.$i)" in *vbxe=$((1-v))*) ;; *) grep -ho "note: picture.*" log.$i || echo none;; esac; done | sort -u | wc -l) = 1 ] || { echo "the pictures are different"; fail=1; }
done
grep -q FAILED log.* && fail=1
[ $fail = 0 ] && echo "ALL PASSED" || { echo FAILED; exit 1; }

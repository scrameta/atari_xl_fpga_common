#!/bin/bash
# GHDL 4.x measurement of the 6502's speed from block RAM and SDRAM. usage: ./run.sh
# or ./run.sh -gmemory=2 -gsize_bits=13 ...: only that one, see the generics of tb_sdram_speed
# GHDL=ghdl-gcc FLAGS=-Wc,-O2 is slower to compile and much quicker to run. Then it takes about 4 minutes, most of it
# for memory=1, today's controller.
set -e
cd "$(dirname "$0")/../.."
GHDL=${GHDL:-ghdl}
W=$(mktemp -d); trap 'rm -rf $W' EXIT
O="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared -Wno-library -Wno-binding --workdir=$W"
# copy with the path in the name, as several files are called top.vhdl. Leaves out what the core doesn't use
mkdir $W/src
for f in components/*.vhd* a8core/*.vhd* a8core/tb_sdram_speed/*.vhd components/tb_sdram/sdram_model.vhd; do
  case $f in a8core/atari800xl.vhd|a8core/*helloworld*|a8core/atari800nx*|a8core/*simple*sdram*|a8core/internalromram_*|a8core/pbi6502.vhd) ;;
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
edit('a8core_cpu_65xx_a.vhd', (r'^(\s*)("[01-]{4}" & "[01-]{6}" & [^,\n]*?)(,?\s*--)', r"\1unsigned'(\2)\3", 256))
P
cp a8core/tb_sdram_speed/speed.hex $W
cd $W
$GHDL -i $O src/*
$GHDL -m $O $FLAGS tb_sdram_speed > /dev/null
if [ -x tb_sdram_speed ]; then RUN=./tb_sdram_speed; else RUN="$GHDL -r $O tb_sdram_speed"; fi
n=0
start() { # at most one for each processor
  n=$((n+1)); echo "== $*" > name.$n
  while [ $(jobs -rp | wc -l) -ge $(nproc) ]; do sleep 0.2; done
  { $RUN $* --ieee-asserts=disable > log.$n 2>&1 || echo FAILED >> log.$n; } &
}
if [ $# -gt 0 ]; then start $*; else
  start -gmemory=1
  start -gmemory=0
  for b in 8 11 12 13; do start -gmemory=2 -gsize_bits=$b; done
  start -gmemory=2 -gload=1
  start -gmemory=2 -gfast_command=0 -gused_ports=1
  start -gmemory=2 -gfast_command=0 -gused_ports=2 -gsize_bits=12 -gregistered=1
  start -gnormal=1 -gmemory=0 -gtrace=trace.block
  start -gnormal=1 -gmemory=1 -gtrace=trace.old
  start -gnormal=1 -gmemory=2 -gtrace=trace.new
  start -gnormal=1 -gmemory=2 -gfast_command=0 -gused_ports=1 -gtrace=trace.board
  start -gnormal=1 -gmemory=2 -gfast_command=0 -gused_ports=2 -gsize_bits=12 -gregistered=1 -gtrace=trace.registered
  start -gnormal=1 -gmemory=2 -gload=2 -gtrace=trace.load
  start -gnormal=1 -gmemory=2 -gload=2 -gsize_bits=6 -gtrace=trace.small
fi
wait
for i in $(seq 1 $n); do cat name.$i; sed 's/^.*(report note): //' log.$i | grep -v @0ms; done
for t in old new board registered load small; do
  [ -f trace.$t ] || continue
  if cmp trace.block trace.$t; then echo "trace.$t: each bus cycle as with block RAM"; else echo FAILED >> log.1; fi
done
if grep -q FAILED log.*; then echo FAILED; exit 1; fi

#!/bin/bash
# Needs GHDL 4.x, cc65 and python3 with Pillow. usage: ./run.sh [commit]
# Runs program.s on the whole core of the working tree and of another commit, and compares the pictures. Without a commit there is
# nothing to compare, and it checks the interlaced sync only. About 3 minutes on 4 CPUs. The pictures go to /tmp/tb_frame.
set -e
cd "$(dirname "$0")"; here=$PWD; top=$(git rev-parse --show-toplevel)
W=/tmp/tb_frame; rm -rf $W; mkdir -p $W; cd $W
O="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared -Wno-library -Wno-binding"
for n in 1 2 3; do ca65 -DPROG=$n -o p$n.o $here/program.s; ld65 -t none -S 49152 -o p$n.bin p$n.o; done

build() { # name, folder with rtl
  mkdir -p $W/$1/src; cd $2/rtl
  for f in pokeymax/*.vhd* pokeymax/{covox,PSG,SID,pokey,sample,AMY}/*.vhd* components/*.vhd* a8core/*.vhd* a8core/vbxe/{vbxe,vbxe_blitter}.vhdl a8core/vbxe/vbxe_{blitter_slots,sdram*}.vhdl a8core/tb_vbxe/vbxe_*.vhd; do
    case $f in pokeymax/AMY/*flat*|pokeymax/AMY/*altera*|a8core/atari800xl.vhd|a8core/*helloworld*|a8core/atari800nx*|a8core/*simple*sdram*|a8core/internalromram_*|a8core/pbi6502.vhd) ;;
    *) cp $f $W/$1/src/${f//\//_} ;; esac
  done
  cp $here/tb_frame.vhd $W/$1/src; cd $W/$1
  # the changes that GHDL needs are in tb_vbxe/run.sh
  sed -n '/^python3 - /,/^P$/p' $here/../tb_vbxe/run.sh > patch.sh; W=. bash patch.sh
  ghdl -i $O src/*; ghdl -m $O tb_frame
}
build new $top; names=new
if [ -n "$1" ]; then mkdir $W/tree; git -C $top archive $1 rtl | tar x -C $W/tree; build old $W/tree; names="old new"; fi
for n in $names; do for p in "1 530" "2 520" "3 530"; do set -- $p; echo $n $1 $2; done; done | xargs -P $(nproc) -L1 bash -c \
  'cd '$W'/$0; ghdl -r '"$O"' tb_frame -gromfile=../p$1.bin -go=../$0_$1.txt -glines=$2 --ieee-asserts=disable > ../$0_$1.log 2>&1'
python3 $here/compare.py $W $names

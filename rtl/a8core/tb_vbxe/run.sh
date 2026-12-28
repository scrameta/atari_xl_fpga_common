#!/bin/bash
# GHDL 4.x test of the whole core with VBXE off and on. usage: ./run.sh
# Takes a few minutes. GHDL=ghdl-gcc FLAGS=-Wc,-O1 is slower to compile and quicker to run.
set -e
cd "$(dirname "$0")/../.."
GHDL=${GHDL:-ghdl}
W=$(mktemp -d); trap 'rm -rf $W' EXIT
O="--std=08 -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared -Wno-library -Wno-binding --workdir=$W"
# copy with the path in the name, as several files are called top.vhdl. Leaves out what the core doesn't use
mkdir $W/src
for f in pokeymax/*.vhd* pokeymax/{covox,PSG,SID,pokey,sample,AMY}/*.vhd* components/*.vhd* a8core/*.vhd* a8core/vbxe/vbxe.vhdl a8core/vbxe/vbxe_blitter.vhdl a8core/tb_vbxe/*.vhd; do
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
    (r'std_logic_vector\((unsigned\(memac_address\(15 downto 12\)\) - unsigned\(memc_reg\(7 downto 4\)\))\)\(', r'bank(\1)(', 3),
    (r'^begin\n\nprocess\(gtia_pf0', 'function bank(x:unsigned) return std_logic_vector is variable r:std_logic_vector(3 downto 0); begin r:=std_logic_vector(x); return r; end;\nbegin\n\nprocess(gtia_pf0', 1),
    (r'when "11" => (\s*gtia_prior_mod\(7 downto 4\) <= "1000")', r'when others =>\1', 1),
    (r'when "11" => ov_prior', 'when others => ov_prior', 1),
    (r'when "11" =>(\s*vram_addr\(14 downto 12\))', r'when others =>\1', 1),
    (r'when "00" \| "11" => -- Narrow', 'when "00" => -- Narrow', 1),
    (r'(x"D0" then xdl_field_end <= \'1\'; end if;)', r"""\1
			when others => -- Narrow
				if gtia_hpos = x"3C" then xdl_field_start <= '1'; end if;
				if gtia_hpos = x"BC" then xdl_field_end <= '1'; end if;""", 1))
P
cd $W
$GHDL -i $O src/*
$GHDL -m $O $FLAGS -o $W/tb_vbxe tb_vbxe
fail=0; pids=""
for s in 0 1; do $GHDL -r $O tb_vbxe -gsw=$s --ieee-asserts=disable > log.$s 2>&1 & pids="$pids $!"; done
for p in $pids; do wait $p || fail=1; done
grep -h "report note\|failure\|error" log.* || true
[ $fail = 0 ] && echo "ALL PASSED" || { echo FAILED; exit 1; }

#!/bin/bash
# Lockstep test of the SID against the one with separate logic per voice (ref/), with GHDL (mcode).
# usage: ./run.sh [ticks] [add to the seeds, a multiple of 2]
set -e
cd "$(dirname "$0")/.."
W=$(mktemp -d); trap 'rm -rf $W' EXIT
O="--std=08 -fsynopsys -fexplicit -frelaxed --workdir=$W -P$W"
# the filter isn't compared and takes most of the time: leave it empty
{ sed '/^ARCHITECTURE /I,$d' SID/filter.vhdl; echo "architecture none of SID_filter is begin end architecture;"; } > $W/filter.vhdl
{ sed '/^ARCHITECTURE /I,$d' SID/postFilterSum.vhdl; echo "architecture none of SID_postFilterSum is begin end architecture;"; } > $W/postFilterSum.vhdl
SAME="../components/complete_address_decoder.vhdl SID/amplitudeModulator.vhdl SID/preFilterSum.vhdl $W/filter.vhdl $W/postFilterSum.vhdl"
ghdl -a $O --work=sidref $SAME tb_sid/ref/{oscillator,wavegen,envelope_tapmatch,envelope,top}.vhdl
ghdl -a $O $SAME SID/{wave_logic,wave_logic_mux,wave_formula_step,wave_formula,wave_constants,wave_formula_mux,oscillator,wavegen,envelope_params,envelope_tapmatch,envelope,voices}.vhdl SID/top.vhdl tb_sid/tb_sid.vhdl
fail=0
pids=""
ticks=${1:-20000}; add=${2:-0}
# seed (odd: 6581, even: 8580), slow flash, wave_logic, bits per clock of the formula, clocks per ENABLE
for t in "1 0 0 1 57" "2 0 0 1 57" "3 1 0 1 57" "4 1 0 1 57" "5 0 1 1 57" "6 0 1 1 57" "7 0 2 1 160" "8 0 2 1 160" "9 0 2 2 100" "12 0 2 2 100"; do
  set -- $t $ticks $add
  while [ $(jobs -r | wc -l) -ge $(nproc) ]; do sleep 0.2; done
  ghdl --elab-run $O tb_sid -gseed=$(($1+$7)) -gticks=$6 -gslow_flash=$2 -gwave_logic=$3 -gwave_formula_bits=$4 -gperiod=$5 \
    --ieee-asserts=disable > $W/log.$1 2>&1 & pids="$pids $!"
done
for p in $pids; do wait $p || fail=1; done
grep -h "PASSED\|failure\|error" $W/log.* || true
[ $fail = 0 ] && [ $(grep -l PASSED $W/log.* | wc -l) = 10 ] && echo "ALL PASSED" || { echo FAILED; exit 1; }

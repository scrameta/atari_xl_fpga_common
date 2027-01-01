#!/bin/bash
# Makes the sheets again from the PDF. usage: ./regenerate.sh PokeyReSchem-13.pdf [output directory]
# Needs python3 with pymupdf.
set -e
H="$(cd "$(dirname "$0")" && pwd)"; PDF="$(realpath "$1")"; OUT="$(realpath "${2:-$H/..}")"
W=$(mktemp -d); trap 'rm -rf $W' EXIT; cd $W; cp "$PDF" p.pdf
export PYTHONPATH="$H" PYTHONDONTWRITEBYTECODE=1
for p in 2 3 4 5 6 7; do python3 "$H/netlist.py" $p > nl$p.txt; done
python3 "$H/build.py" "$OUT"
python3 "$H/check.py" "$OUT"

#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
BUILD_DIR="${BUILD_DIR:-/tmp/tb_65816_build}"

mkdir -p "$BUILD_DIR"

gcc -O2 -Wall -c "$SCRIPT_DIR/sst_harness.c" -o "$BUILD_DIR/sst_harness.o"

ghdl -a --std=08 --workdir="$BUILD_DIR" \
	"$REPO_ROOT/rtl/cpu_65816/cpu_65816_pkg.vhdl" \
	"$REPO_ROOT/rtl/cpu_65816/cpu_65816.vhdl" \
	"$SCRIPT_DIR/tb_sst_65816.vhdl"

ghdl -e --std=08 --workdir="$BUILD_DIR" \
	-Wl,"$BUILD_DIR/sst_harness.o" \
	-o "$BUILD_DIR/tb_sst_65816" \
	tb_sst_65816

exec "$BUILD_DIR/tb_sst_65816"

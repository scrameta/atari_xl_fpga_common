#!/bin/bash
# speed.c to speed.hex, with cc65
set -e
cd "$(dirname "$0")"
T=$(mktemp -d); trap 'rm -rf $T' EXIT
cp speed.c $T; (cd $T; cl65 -t none -O --start-addr 0x2000 -o speed.bin speed.c)
python3 -c "
b=bytes(0x2000)+open('$T/speed.bin','rb').read()
print('\n'.join('%02X'%x for x in b))" > speed.hex

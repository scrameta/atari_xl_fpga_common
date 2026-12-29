#!/bin/bash
# speed.c to speed.hex, with cc65
set -e
cd "$(dirname "$0")"
T=$(mktemp -d); trap 'rm -rf $T' EXIT
cp speed.c $T; (cd $T; cl65 -t none -O --start-addr 0x2000 -o speed.bin speed.c)
python3 -c "
# a display list at \$1FC0: 24 lines of mode 2 from \$2000
d=bytes([0x70]*3+[0x42,0,0x20]+[2]*23+[0x41,0xc0,0x1f])
b=bytes(0x1fc0)+d.ljust(64,bytes(1))+open('$T/speed.bin','rb').read()
print('\n'.join('%02X'%x for x in b))" > speed.hex

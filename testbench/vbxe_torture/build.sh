#!/bin/bash
set -e
cd "$(dirname "$0")"
ca65 -o torture.o torture.s
ld65 -C torture.cfg -o vbxe_torture.xex torture.o
rm torture.o
ls -l vbxe_torture.xex

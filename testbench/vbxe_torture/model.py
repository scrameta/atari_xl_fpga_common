#!/usr/bin/env python3
"""Runs torture.xex on a model of the hardware, without and with faults. Needs py65. usage: model.py torture.xex [frames]
With the 16KB ROM of -D SIM=1 instead it runs that for longer, as its rounds are short: the round counters go past 255.

Nothing here has the timing of the real thing: it shows that the program counts no errors on good hardware, and that each
test sees its own kind of fault. run.sh has the test on the real VHDL."""
import random, sys
from multiprocessing import Pool
from py65.devices.mpu6502 import MPU

STEPS = [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130,
         143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282,
         1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493,
         10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767]
NAMES = "samples ADPCM sample_RAM picture blitter MEMAC RAM".split()

class Atari:
    def __init__(self, xex, fault=None):
        self.ram, self.banks = bytearray(65536), [bytearray(16384) for _ in range(4)]
        self.sram, self.vram, self.fault = bytearray(65536), bytearray(1 << 19), fault
        self.random = random.Random(1)
        self.portb, self.nmien, self.key, self.start = 0xFF, 0, None, False
        self.s, self.v = bytearray(256), bytearray(256)
        self.channels, self.t0, self.irq_seen = [[0]*8 for _ in range(4)], [0]*4, [0]*4
        self.busy_until, self.code, self.collision = 0, 0, 0
        self.config = False
        self.rom = len(xex) == 16384
        if self.rom: self.ram[0xC000:] = xex; xex = b''
        p, d = 0, xex
        while p < len(d):
            if d[p:p+2] == b'\xff\xff': p += 2
            a, b = d[p] | d[p+1] << 8, d[p+2] | d[p+3] << 8
            self.ram[a:b+1] = d[p+4:p+5+b-a]; p += 5+b-a
        self.cpu = MPU(memory=self, pc=self.word(0xFFFC if self.rom else 0x2E0))
        self.frame = 0
    def chance(self, name, n):
        return self.fault == name and self.frame > 150 and self.random.randrange(n) == 0

    def word(self, a): return self.ram[a] | self.ram[a+1] << 8

    # memory
    def __len__(self): return 65536
    def __getitem__(self, a):
        if isinstance(a, slice): return [self[i] for i in range(*a.indices(65536))]
        if 0xD000 <= a < 0xD800: return self.read_io(a)
        if 0x4000 <= a < 0x8000 and not self.portb & 16: return self.banks[self.portb >> 2 & 3][a & 0x3FFF]
        if 0x8000 <= a < 0x9000 and self.v[0x5E] & 8 and self.v[0x5F] & 128:
            return self.vram[(self.v[0x5F] & 127) << 12 | a & 0xFFF]
        return self.ram[a]
    def __setitem__(self, a, d):
        if 0xD000 <= a < 0xD800: return self.write_io(a, d)
        if 0x4000 <= a < 0x8000:
            if self.chance('RAM', 500): return
            if not self.portb & 16: self.banks[self.portb >> 2 & 3][a & 0x3FFF] = d; return
        if 0x8000 <= a < 0x9000 and self.v[0x5E] & 8 and self.v[0x5F] & 128:
            if not self.chance('MEMAC', 5000): self.vram[(self.v[0x5F] & 127) << 12 | a & 0xFFF] = d
            return
        self.ram[a] = d

    # sample engine
    def channel(self, c):
        r = self.channels[c]
        return r[0] | r[1] << 8, r[2] | r[3] << 8, max(1, r[4] | (r[5] & 15) << 8)
    def playing(self, c):
        start, n, period = self.channel(c)
        if not self.s[0x90] >> c & 1: return self.s[0x80+c]
        i = (self.cpu.processorCycles-self.t0[c])//period % n
        if self.s[0x93] >> c & 1:
            v = k = 0
            for j in range(i+1):
                q = self.sram[start+j//2 & 0xFFFF]; q = q & 15 if j & 1 else q >> 4
                step = STEPS[k]; e = (step >> 3)+(step >> 2)*(q & 1)+(step >> 1)*(q >> 1 & 1)+step*(q >> 2 & 1)
                v = max(-32768, min(32767, v-e if q & 8 else v+e)); k = max(0, min(88, k+[-1, -1, -1, -1, 2, 4, 6, 8][q & 7]))
            if self.fault == 'ADPCM' and self.frame > 150 and i > 20: v += 512
            return (v >> 8)+128 & 255
        return self.sram[start+i & 0xFFFF] ^ (0xFF if self.chance('samples', 2000) else 0)
    def irq(self):
        r = 0
        for c in range(4):
            start, n, period = self.channel(c)
            if self.s[0x91] >> c & 1 and self.s[0x90] >> c & 1 and (self.cpu.processorCycles-self.t0[c])//(period*max(n, 1)) != self.irq_seen[c]: r |= 1 << c
        return r

    # blitter, all at once
    def blit(self):
        p, n, self.code = self.v[0x50] | self.v[0x51] << 8 | (self.v[0x52] & 7) << 16, 0, 0
        def s16(a): return (a & 0xFFF ^ 0x800)-0x800
        def s8(a): return (a ^ 128)-128
        while True:
            b = self.vram[p:p+21]; p += 21
            src, dst = b[0] | b[1] << 8 | b[2] << 16, b[6] | b[7] << 8 | b[8] << 16
            sy, dy, sx, dx = s16(b[3] | b[4] << 8), s16(b[9] | b[10] << 8), s8(b[5]), s8(b[11])
            w, h, mode = (b[12] | (b[13] & 1) << 8)+1, b[14]+1, b[20] & 7
            for y in range(h):
                for x in range(w):
                    d = self.vram[src+y*sy+x*sx & 0x7FFFF] & b[15] ^ b[16]
                    a = dst+y*dy+x*dx & 0x7FFFF
                    if mode and not d: continue
                    old = self.vram[a]
                    if mode and old and b[17] >> (old >> 5) & 1 and not self.code: self.code = old
                    if self.chance('blitter', 20000): continue
                    self.vram[a] = d if mode < 2 else old ^ d
            n += w*h*2
            if not b[20] & 8: break
        self.busy_until = self.cpu.processorCycles+n//4
    # the lines of the XDL that are in front, once
    def picture(self):
        if not self.v[0x40] & 1: return
        p = self.v[0x41] | self.v[0x42] << 8 | (self.v[0x43] & 7) << 16
        def take(n):
            nonlocal p
            p += n; return int.from_bytes(self.vram[p-n:p], 'little')
        while True:
            f = take(2); h = 1; prior = 0; text = f & 1; mapped = f & 8
            if f & 32: h = take(1)+1
            if f & 64: adr, step = take(3), take(2)
            if f & 256: take(1)
            if f & 512: mapadr, mapstep = take(3), take(2)
            if f & 1024: take(4)
            if f & 2048: take(1); prior = take(1)
            for y in range(h if prior else 0):
                line = self.vram[adr+y//(8 if text else 1)*step:][:336 if not text else 168]
                if text: line = [p for c in line[1::2] for p in (c & 0x7F, c if c & 0x80 else 0)]
                line = bytes(line)
                if self.chance('picture', 3000): line = b'\x91'+line[1:]
                if any(c and self.v[0x49] >> (c >> 5) & 1 for c in set(line)): self.collision |= 1
                if mapped: assert all(c & 8 for c in self.vram[mapadr+y*mapstep+3:][:169:4]), "map"
            if f & 32768: break

    def read_io(self, a):
        l, page = a & 255, a >> 8
        now = self.cpu.processorCycles
        if a == 0xD014: return 0x0F
        if a == 0xD01F: return 6 if self.start else 7
        if a == 0xD20C: return 1
        if a == 0xD211: return 0x20
        if a == 0xD209: return self.key or 0
        if a == 0xD20F: return 0xFB if self.key else 0xFF
        if a == 0xD301: return self.portb
        if a == 0xD40B: return now % (114*262)//228
        if page == 0xD2 and l >= 0x80:
            if l < 0x84: return self.playing(l-0x80)
            if l == 0x87:
                p = self.s[0x84] | self.s[0x85] << 8; self.s[0x84] = p+1 & 255; self.s[0x85] = (p+1 >> 8) & 255
                return self.sram[p]
            if l == 0x92: return self.irq()
            return self.s[l]
        if page == 0xD6:
            if l == 0x40: return 0x10
            if l == 0x41: return 0x26
            if l == 0x4A: return self.collision
            if l == 0x50: return self.code
            if l == 0x53: return int(now < self.busy_until)
        return 0xFF
    def write_io(self, a, d):
        l, page = a & 255, a >> 8
        now = self.cpu.processorCycles
        if a == 0xD301: self.portb = d
        if a == 0xD40E: self.nmien = d
        if page == 0xD2 and l >= 0x80:
            if 0x89 <= l <= 0x8F and 1 <= self.s[0x88] <= 4: self.channels[self.s[0x88]-1][l-0x89] = d
            if l == 0x87:
                p = self.s[0x84] | self.s[0x85] << 8; self.s[0x84] = p+1 & 255; self.s[0x85] = (p+1 >> 8) & 255
                if not self.chance('sample_RAM', 5000): self.sram[p] = d
                return
            if l == 0x90:
                for c in range(4):
                    if (d ^ self.s[l]) >> c & 1: self.t0[c] = now; self.irq_seen[c] = -1
            if l == 0x92:
                for c in range(4):
                    start, n, period = self.channel(c)
                    if not d >> c & 1 and self.s[0x90] >> c & 1: self.irq_seen[c] = (now-self.t0[c])//(period*max(n, 1))
                return
            self.s[l] = d
        if page == 0xD6:
            self.v[l] = d
            if l == 0x4A: self.collision = 0
            if l == 0x53:
                if d & 1: self.blit()
                else: self.busy_until = 0

    def run(self, frames):
        cpu, end = self.cpu, 114*248
        while self.frame < frames:
            while cpu.processorCycles < end: cpu.step()
            self.picture()
            self.frame += 1; end += 114*262
            if self.nmien & 0x40:
                cpu.stPush(cpu.pc >> 8); cpu.stPush(cpu.pc & 255); cpu.stPush(cpu.p & ~cpu.BREAK | cpu.UNUSED)
                if self.rom: cpu.pc = self.word(0xFFFA); continue
                cpu.stPush(cpu.a); cpu.stPush(cpu.x); cpu.stPush(cpu.y) # the OS
                cpu.pc = self.word(0x222)
    def screen(self):
        def ch(c): c &= 127; return chr(c+32) if c < 64 else chr(c-64) if c < 96 else chr(c)
        return "\n".join("".join(ch(c) for c in self.ram[0x800+y*40:0x828+y*40]) for y in range(14))
    def rounds(self): return [int.from_bytes(self.ram[0xD40+4*i:0xD44+4*i], 'little') for i in range(7)]
    def errors(self): return [int.from_bytes(self.ram[0xD60+2*i:0xD62+2*i], 'little') for i in range(7)]

def run(job):
    xex, fault, frames = job
    a = Atari(xex, fault); a.run(frames)
    return fault, a.rounds(), a.errors(), a.screen()

if __name__ == '__main__':
    xex = open(sys.argv[1], 'rb').read()
    frames = int(sys.argv[2]) if len(sys.argv) > 2 else 600
    if len(xex) == 16384: frames = 900
    jobs = [(xex, None, frames)]+[(xex, name, frames*2 if name in ('RAM', 'MEMAC') else frames) for name in NAMES if len(xex) != 16384]
    ok = True
    with Pool() as pool:
        for fault, rounds, errors, screen in pool.imap(run, jobs):
            seen = [n for n, e in zip(NAMES, errors) if e]
            good = seen == [fault] if fault else not seen and all(rounds)
            ok = ok and good
            if not fault: print(screen, max(rounds))
            print("fault in", fault, "seen by", ", ".join(seen) or None, "" if good else "FAILED")
    sys.exit(not ok)

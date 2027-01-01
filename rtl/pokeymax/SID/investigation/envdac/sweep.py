#!/usr/bin/env python3
# A recording (.wav) of envstep's sweep -> the envelope DAC's 2R/R. Needs numpy. See README.md
# usage: sweep.py recording.wav
# Trim the recording to one sweep: silence, 8 seconds of rising tone, a second at full level, silence.
import sys, wave
import numpy as np

def read(name):
    w = wave.open(name); b = w.getsampwidth(); ch = w.getnchannels()
    raw = np.frombuffer(w.readframes(w.getnframes()), np.uint8).reshape(-1, b)
    if b == 1: x = raw[:, 0].astype(float) - 128
    else: x = sum(raw[:, i].astype(float) * 256.0**i for i in range(b - 1)) + raw[:, -1].astype(np.int8) * 256.0**(b - 1)
    return w.getframerate(), x.reshape(-1, ch)[:, 0]

def dac(r, bits=8):
    """Levels 0 to 1 of an R/2R ladder with 2R/R = r and no resistor at the end."""
    g = np.zeros((bits, bits))
    for i in range(bits):
        g[i, i] += 1 / r
        if i: g[i, i] += 1; g[i-1, i-1] += 1; g[i, i-1] -= 1; g[i-1, i] -= 1
    w = np.linalg.solve(g, np.eye(bits) / r)[-1]
    return ((np.arange(1 << bits)[:, None] >> np.arange(bits)) & 1) @ (w / w.sum())

def measure(name):
    rate, x = read(name)
    # the tone, near 1kHz
    n = min(len(x), 1 << 19); s = np.abs(np.fft.rfft(x[-n:] * np.hanning(n), 1 << 21)); f = np.fft.rfftfreq(1 << 21, 1 / rate)
    k = (f > 900) & (f < 1150); tone = f[k][s[k].argmax()]
    step = 31251 * 17029 / 2**24 / tone                     # seconds a level, whatever the clock
    # its amplitude, over most of a level, every ms
    z = np.concatenate([[0], np.cumsum(x * np.exp(-2j * np.pi * tone * np.arange(len(x)) / rate))])
    m = int(rate * round(tone * step * .7) / tone)
    def amp(t):                                             # t: middle of the level, seconds
        i = (t * rate - m / 2).astype(int); return 2 * np.abs(z[i + m] - z[i]) / m
    c = np.arange(4, 255); best = None
    curves = [(r, dac(r)) for r in np.arange(1.9, 2.5, .01)]
    for start in np.arange(0, len(x) / rate - 256 * step, .002):
        v = amp(start + (c + .5) * step)
        if v[-1] < 4 * v[40] or v[-1] < .25 * np.abs(x).max(): continue
        for r, d in curves:
            d = d[c]; a = np.stack([d, d * d], 1)          # the amplifiers bend it a little
            p, *_ = np.linalg.lstsq(a, v, rcond=None); e = np.sqrt(((a @ p - v)**2).mean()) / v[-1]
            if best is None or e < best[0]: best = (e, r, start, v)
    return tone, c, best

if __name__ == '__main__':
    tone, c, best = measure(sys.argv[1])
    if best is None: sys.exit('no sweep found')
    e, r, start, v = best
    print('tone %.1fHz, sweep starts at %.2fs' % (tone, start))
    for l in (64, 128, 192): print('%3d to %3d: %+.1f%%' % (l - 1, l, 100 * (v[l - 4] / v[l - 5] - 1)))
    print('best 2R/R %.2f (%.2f of 255 off)' % (r, e * 255))

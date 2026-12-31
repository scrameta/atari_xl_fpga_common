#!/usr/bin/env python3
"""make_tables.py - the Rev C pitch and slope tables (AMY_REV_C_SPECIFICATION.md, section 9) from the
transcriptions of Atari's 8 MHz tables in ../original_as_markdown/tables.

A tone is 1/64 semitone, so at 8.192 MHz the same pitch needs a tone that is 768*log2(1.024) = 26.28
lower. *_8mhz and original_frequency are Atari's; frequency is what the new tone gives at 8.192 MHz.
Slopes per second are 1.024 times Atari's: calculated, not measured."""
import csv, math, os
HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, '..', 'original_as_markdown', 'tables')
RATIO = 8.192 / 8.0
SHIFT = 768 * math.log2(RATIO)


def rows(name):
    with open(os.path.join(SRC, name), newline='') as f:
        return list(csv.DictReader(f))


def write(name, head, data):
    with open(os.path.join(HERE, name), 'w', newline='') as f:
        w = csv.writer(f, lineterminator='\n'); w.writerow(head); w.writerows(data)


def tone(r):
    """the columns that tables A and B share"""
    old = int(r['tone']); new = min(8191, max(0, round(old - SHIFT)))
    freq = 440 * 2 ** ((new - 5004) / 768) * RATIO         # Atari's A 440 is tone 5004
    return [new, new >> 8, new & 255, '%02X' % (new >> 8), '%02X' % (new & 255), '%.2f' % freq, old, r['frequency']]


HEAD = ['tone', 'msb_dec', 'lsb_dec', 'msb_hex', 'lsb_hex', 'frequency', 'tone_8mhz', 'original_frequency']
write('revc_table_a_8192.csv', HEAD + ['note'], [tone(r) + [r['note']] for r in rows('table_a.csv')])
write('revc_table_b_8192.csv', HEAD, [tone(r) for r in rows('table_b.csv')])
write('revc_table_c_slopes_8192.csv', ['pos', 'neg', 'm', 'e', 'semi', 'db', 'original_semi', 'original_db'],
      [[r['pos'], r['neg'], r['m'], r['e'], '%.2f' % (float(r['semi']) * RATIO), '%.2f' % (float(r['db']) * RATIO),
        r['semi'], r['db']] for r in rows('table_c.csv')])

"""usage: compare.py folder [old] new. Draws the pictures, and says where old and new differ. See run.sh"""
import pathlib, sys
from PIL import Image
WIDTH = 456
folder, *names = sys.argv[1:]
folder = pathlib.Path(folder)


def rgb(c):  # not the real colours
    hue, l = c >> 4, (c & 15) * 17
    return Image.new('HSV', (1, 1), (hue * 16, 170 if hue else 0, l)).convert('RGB').getpixel((0, 0))


def rows(places):
    return sorted({p // WIDTH for p in places})


pal, ok = [rgb(c) for c in range(256)], True
for prog in 1, 2, 3:
    pics = []
    for name in names:
        s = ''.join((folder / f'{name}_{prog}.txt').read_text().split())
        colour, flags = [int(s[i:i + 2], 16) for i in range(0, len(s), 3)], [int(c, 16) for c in s[2::3]]
        im = Image.new('RGB', (WIDTH, len(colour) // WIDTH))
        im.putdata([pal[c] for c in colour])
        im.resize((WIDTH * 2, im.height * 4), 0).save(folder / f'{name}_{prog}.png')
        pics.append((colour, flags))
        sync = [i for i in range(1, len(flags)) if flags[i] & 1 > flags[i - 1] & 1]
        print(f'program {prog} {name}: vertical sync begins at line', ', '.join(f'{i / WIDTH:.2f}' for i in sync))
        hsync = [i for i in range(1, len(flags)) if flags[i] & 2 > flags[i - 1] & 2 and i > WIDTH * 10]
        moved = rows(i for i in hsync if i % WIDTH != hsync[0] % WIDTH)
        print('  horizontal sync:', f'moves in lines {moved}' if moved else 'steady')
    if prog == 2:
        # line 251, again from its middle, and the next field at the start of the line
        good = not moved and len(sync) == 3 and [round(i / WIDTH, 1) for i in sync] == [251.0, 251.5, 513.0]
        print('  interlaced:', 'yes' if good else 'NO')
        ok &= good
    if len(pics) == 2:
        (a, fa), (b, fb) = pics
        for what, d in (('colour', [i for i in range(len(a)) if a[i] != b[i]]),
                        ('horizontal sync', [i for i in range(len(a)) if (fa[i] ^ fb[i]) & 2]),
                        ('blank', [i for i in range(len(a)) if (fa[i] ^ fb[i]) & 4])):
            print(f'  {what}:', f'{len(d)} half colour clocks differ, lines {rows(d)}' if d else 'same')
sys.exit(not ok)

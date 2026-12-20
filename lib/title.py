"""The title screen: ZERO LAG under the logo, PATCH 1.1 beside the copyright.

Layout (title name table, rows of 8 px):
  rows 8-14   the logo, unchanged (three of its tiles are exact copies of others and point at the copies instead)
  rows 16-17  ZERO LAG, hand-drawn 12x14 letters in 16 px cells, logo face colour (2) with the logo's edge
              colour (1) as a 1 px outline, centred under PUSH START BUTTON (8 px word space)
  row 19      PUSH START BUTTON (was row 17)
  row 21      (c) 1986 NINTENDO   PATCH 1.1 (the copyright was row 19)

The title-screen PPU strings (bank 0 $82F4) are rebuilt in the space the original block used. Both name tables are
cleared to the blank tile ($FF, attributes included) before the block is drawn, so blank padding, the $20A8 run of
blanks and runs in the attribute strings are written as repeats or left out, which pays for the new strings.

The 25 ZERO LAG tiles go only in pattern-table slots that every area's graphics load overwrites ($1200-$164F and
$1800-$1FFF), so what the title leaves in the pattern table during play is exactly what 1.1 leaves:
  - 6 in the title tile block (bank 6 $8BE0, loaded only for the title): 3 slots no title or story screen uses and
    the low copy of each of the 3 duplicate logo tiles (the logo points at the high copy, which keeps its data);
  - 15 in bank 6 $8AF0-$8BDF, right before that block (lib/stage2.py extends the title tile load to start there,
    tiles $31-$3F, and loads the font first);
  - the rest as pattern strings in this block, at $92 up. "1" and "." for PATCH 1.1 are drawn in colour 1 at $90/$91.
"""
import numpy as np

BLOCK = 0x02F4                                    # bank 0 offset of the title-screen PPU strings
ZL_ROW, ZL_X0, ZL_GAP = 16, 72, 8
PUSH_ROW, PUSH_COL = 19, 8
CR_ROW, CR_COL = 21, 3
DUP = {0x42: 0x7A, 0x57: 0x68, 0x58: 0x77}       # logo tiles with an exact copy higher up: the logo uses the copy
FREE_IN_BLOCK = [0x48, 0x4B, 0x55]              # title tile block slots no title or story screen uses
LOW = list(range(0x31, 0x40))                    # tiles loaded from bank 6 $8AF0 (lib/stage2.py)
TITLE_GFX = 0x8BE0                               # bank 6: the title tile block, tiles $40-$8F
STARS = 0x18C0                                   # bank 0 $98C0: the title's 40 star sprites (y, tile, attribute, x),
                                                 # copied to work RAM by the title set-up ($C543)
STAR_MOVE = (20, 130, 214)                       # the star that peeked out at the O's corner: entry, old x, new x
import os
FILL, EDGE = 3, 1                                # ZERO LAG: letters in colour 3 of palette 2, outline colour 1
TITLE_PALETTES = (0x1586, 0x17C6)                # bank 0: the title's full palettes ($3F00, 32 bytes each), one per
                                                 # step of the fade-in, the colour cycle and the fade-out
SETTLED = bytes([0x27, 0x21, 0x12])              # palette 3 colours 1-3 once the cycle settles

GLYPHS = {
'Z': """############
############
############
.......#####
......#####.
.....#####..
....#####...
...#####....
..#####.....
.#####......
#####.......
############
############
############""",
'E': """############
############
############
####........
####........
####........
##########..
##########..
####........
####........
####........
############
############
############""",
'R': """##########..
###########.
############
####....####
####....####
####....####
###########.
##########..
###########.
####....####
####....####
####....####
####....####
####....####""",
'O': """..########..
.##########.
############
####....####
####....####
####....####
####....####
####....####
####....####
####....####
####....####
############
.##########.
..########..""",
'L': """####........
####........
####........
####........
####........
####........
####........
####........
####........
####........
####........
############
############
############""",
'A': """..########..
.##########.
############
####....####
####....####
####....####
############
############
############
####....####
####....####
####....####
####....####
####....####""",
'G': """..##########
.###########
############
####........
####........
####........
####...#####
####...#####
####....####
####....####
####....####
############
.##########.
..########..""",
}


def off(bank, a):
    return bank * 0x4000 + a - 0x8000


def zero_lag_pixels():
    """Rows 16-17 of the title as 2-bit pixels (16 x 256): ZERO LAG, colour 2 with a colour 1 outline."""
    g = np.zeros((16, 256), bool); x = ZL_X0
    for c in 'ZERO LAG':
        if c == ' ': x += ZL_GAP; continue
        rows = GLYPHS[c].split('\n'); assert len(rows) == 14 and all(len(r) == 12 for r in rows)
        g[1:15, x + 2:x + 14] = np.array([[ch == '#' for ch in r] for r in rows]); x += 16
    grown = np.zeros_like(g)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1): grown |= np.roll(np.roll(g, dy, 0), dx, 1)
    o = grown & ~g
    x = ZL_X0 + 2 * 16                                  # the R: outline drawn like the logo's at the notch where the
    for yy in range(1, 15):                             # bowl meets the leg (no pixel touching the letter only
        for xx in range(x + 1, x + 15):                 # diagonally between two outline pixels on its left)
            if o[yy, xx] and not (g[yy - 1, xx] or g[yy + 1, xx] or g[yy, xx - 1] or g[yy, xx + 1]) \
                    and o[yy - 1, xx - 1] and o[yy + 1, xx - 1]:
                o[yy, xx] = False
    pix = np.zeros((16, 256), np.uint8); pix[o] = EDGE; pix[g] = FILL
    return pix


def tile_bytes(a):
    return bytes(int(''.join(str(v & 1) for v in a[r]), 2) for r in range(8)) + \
           bytes(int(''.join(str(v >> 1) for v in a[r]), 2) for r in range(8))


def apply(prg):
    """prg: the 128K PRG (bytearray or memoryview), modified in place."""
    CH = {' ': 0xFF, '(': 0x8F}
    CH.update({str(i): i for i in range(10)}); CH.update({c: 0x0A + i for i, c in enumerate('ABCDEFGHIJKLMNOPQRSTUVWXYZ')})
    font = next(p for p in range(len(prg) - 160)       # the font's digit tiles: digits use plane 1 only
                if all(prg[p + t * 16 + y] == 0 for t in range(10) for y in range(8))
                and bytes(prg[p + 24:p + 31]) == bytes([0x18, 0x38, 0x18, 0x18, 0x18, 0x18, 0x7E]))
    one = bytes(prg[font + 16 + 8:font + 16 + 15]); dot = bytes([0, 0, 0, 0, 0, 0x18, 0x18])
    # the original block
    structs, p = [], BLOCK
    while prg[p]:
        a = prg[p] << 8 | prg[p + 1]; n = prg[p + 2]; assert not n & 0x80
        if n & 0x40: structs.append([a, 'rep', n & 0x3F, prg[p + 3]]); p += 4
        else: structs.append([a, 'str', bytes(prg[p + 3:p + 3 + n])]); p += 3 + n
    size = p - BLOCK + 1                                # with the terminating 0
    nt = {}                                             # PPU address -> byte, as the block leaves it
    for s in structs:
        if s[1] == 'rep':
            for k in range(s[2]): nt[s[0] + k] = s[3]
        else:
            for k, v in enumerate(s[2]): nt[s[0] + k] = v
    for a in [a for a in nt if 0x2000 <= a < 0x2800 and (a & 0x3FF) < 0x3C0]:
        nt[a] = DUP.get(nt[a], nt[a])
    # the old text rows go; the new ones go in
    push = [nt[a] for a in range(0x2228, 0x2239)]      # PUSH START BUTTON (17 tiles)
    cr = [nt[a] for a in range(0x2269, 0x2278)]        # (c) 1986 NINTENDO (15 tiles)
    for a in list(range(0x2200, 0x22E0)): nt.pop(a, None)          # rows 16-22 (row 23 is the ground spikes)
    assert push == [CH[c] for c in 'PUSH START BUTTON'] and cr == [CH[c] for c in '( 1986 NINTENDO']
    for k, t in enumerate(push): nt[0x2000 + PUSH_ROW * 32 + PUSH_COL + k] = t
    line = cr + [0xFF] * 3 + [CH[c] for c in 'PATCH'] + [0xFF, 0x90, 0x91, 0x90]
    for k, t in enumerate(line): nt[0x2000 + CR_ROW * 32 + CR_COL + k] = t
    # ZERO LAG tiles
    pix = zero_lag_pixels(); cells = {}; uniq = []
    for tx in range(32):
        for r in range(2):
            a = pix[r * 8:r * 8 + 8, tx * 8:tx * 8 + 8]
            if not a.any(): continue
            k = next((i for i, u in enumerate(uniq) if np.array_equal(u, a)), None)
            if k is None: uniq.append(a.copy()); k = len(uniq) - 1
            cells[(ZL_ROW + r, tx)] = k
    slots = FREE_IN_BLOCK + sorted(DUP) + LOW
    extra = len(uniq) - len(slots)
    slots += [0x92 + i for i in range(max(0, extra))]
    for (row, tx), k in cells.items(): nt[0x2000 + row * 32 + tx] = slots[k]
    pattern = {0x1900: one, 0x1910: dot}
    hi = []
    for k, a in enumerate(uniq):
        t = slots[k]; d = tile_bytes(a)
        if t >= 0x90: hi.append(d)
        elif t >= 0x40: prg[off(6, TITLE_GFX + (t - 0x40) * 16):off(6, TITLE_GFX + (t - 0x40) * 16) + 16] = d
        else: prg[off(6, TITLE_GFX + (t - 0x40) * 16):off(6, TITLE_GFX + (t - 0x40) * 16) + 16] = d
    # attributes (title name table): rows 16-19 all text palette; row 21's 16 px blocks: text palette, or the copyright
    # digits' palette (2) where a digit is; row 22-23 halves stay the ground's (0)
    def setattr_(a, tx, ty, v):
        i = 0x23C0 + (ty // 4) * 8 + tx // 4; sh = ((ty // 2) & 1) * 4 + ((tx // 2) & 1) * 2
        nt[i] = (nt.get(i, 0xFF) & (0xFF ^ (3 << sh))) | (v << sh)
    for tx in range(0, 32, 2):
        setattr_(nt, tx, ZL_ROW, 2)                     # ZERO LAG: palette 2 (its colour 3 is unused elsewhere)
        setattr_(nt, tx, PUSH_ROW, 3)
    for tx in range(0, 32, 2):
        cs = [nt.get(0x2000 + CR_ROW * 32 + c, 0xFF) for c in (tx, tx + 1)]
        if all(v == 0xFF for v in cs): setattr_(nt, tx, CR_ROW, 0)
        else: setattr_(nt, tx, CR_ROW, 2 if any(v <= 9 for v in cs) else 3)
    # encode: name-table and attribute bytes that differ from the cleared screen ($FF), as runs
    blk = bytearray()
    def emit(a, data):
        i = 0
        while i < len(data):
            j = i
            while j < len(data) and data[j] == data[i]: j += 1
            if j - i >= 5:
                n = j - i
                while n: k = min(n, 0x3F); blk.extend([a + i >> 8, a + i & 255, 0x40 | k, data[i]]); i += k; n -= k
                continue
            k = i                                       # a literal run up to the next long repeat
            while k < len(data):
                m = k
                while m < len(data) and data[m] == data[k]: m += 1
                if m - k >= 5: break
                k = m
            lit = data[i:k]
            while lit:
                part = lit[:0x3F]; blk.extend([a + i >> 8, a + i & 255, len(part)]); blk.extend(part); i += len(part); lit = lit[len(part):]
    addrs = sorted(a for a, v in nt.items() if v != 0xFF)
    runs, cur = [], []
    for a in addrs:                                     # group into runs, bridging gaps of up to 2 blanks
        if cur and a - cur[-1] <= 3 and (a & ~0x1F) == (cur[0] & ~0x1F): cur.append(a)
        else:
            if cur: runs.append(cur)
            cur = [a]
    runs.append(cur)
    for r in runs:
        emit(r[0], bytes(nt.get(a, 0xFF) for a in range(r[0], r[-1] + 1)))
    for a, d in pattern.items():
        r = d.lstrip(b'\x00'); blk.extend([a + len(d) - len(r) >> 8, a + len(d) - len(r) & 255, len(r)]); blk.extend(r)
    if hi:
        d = b''.join(hi); a = 0x1920
        while d: part = d[:0x30]; blk.extend([a >> 8, a & 255, len(part)]); blk.extend(part); a += len(part); d = d[len(part):]
    blk.append(0)
    # ZERO LAG's fill (palette 2 colour 3): the logo's face colour (palette 3 colour 2) at every step, except the
    # settled palette after the cycle, where it takes the logo's dark colour (palette 3 colour 3)
    a = TITLE_PALETTES[0]
    while a <= TITLE_PALETTES[1]:
        assert bytes(prg[a:a + 3]) == bytes([0x3F, 0x00, 0x20]) and prg[a + 35] == 0, hex(a)
        d = a + 3; p3 = bytes(prg[d + 13:d + 16])
        prg[d + 11] = p3[2] if p3 == SETTLED else p3[1]
        a += 36
    e, x0, x1 = STAR_MOVE; o = STARS + e * 4
    assert prg[o + 1] in (0xCC, 0xCD, 0xCE, 0xCF) and prg[o + 3] == x0, bytes(prg[o:o + 4]).hex()
    prg[o + 3] = x1
    assert len(blk) <= size, 'title block %d bytes > %d' % (len(blk), size)
    prg[BLOCK:BLOCK + len(blk)] = blk
    for i in range(BLOCK + len(blk), BLOCK + size): prg[i] = 0
    apply.report = dict(block=len(blk), room=size, tiles=len(uniq), bank0_strings=len(hi))

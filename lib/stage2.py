"""Stage 2: the sound and controller routines, sprite drawing, the enemy-hit loop, the frozen-enemy and wall
tests, and the room drawer (asm/sound, sprites, graphics, hit_loop, frozen, walls, room_drawer), on top of
stage 1.

Each source file is split into chunks (';@chunk Name [$ADDR]'). Chunks with an address are pinned there (hooks
and in-place rewrites); the rest go wherever the recorded layout (lib/layout.py) puts them: fixed-bank space
freed by replaced routines, the padding at the end of every bank (chunks named *_P), spare work RAM, and work
RAM the game only uses on the title screen (chunks named *_W must be in work RAM). Work-RAM code is stored in
bank 6 and copied into place by WLoad whenever graphics are loaded.

The build also rewrites some of the game's tables from the input ROM: each bank's sprite placement table as
a block of y offsets followed by a block of x offsets, each area's metatile table as four corner tables, and
the graphics load sequences as lists read from the original code; and it works out, per room, which rows the
room fill can skip (with the Python room drawer, lib/roomdraw.py).
"""
import os, re
import asm6502, frames, title
from asm6502 import assemble
import layout

ASM = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'asm')
NL = chr(10)
ORG = '        .org $%04X' + NL

# sprite placement regions: (pointer table, slots, region lo, region hi); object frames live in every area bank
PLACE_EN = {1: (0x9F0E, 16, 0x9F2E, 0x9FC2), 2: (0x9D78, 14, 0x9D94, 0x9E0A), 3: (0xA540, 16, 0xA560, 0xA5C8),
            4: (0x9E25, 16, 0x9E45, 0x9ED9), 5: (0x9D04, 15, 0x9D22, 0x9DD8)}
PLACE_OBJ = (0x86DF, 15, 0x86FD, 0x87CB)
# fixed-bank space freed by replaced routines (pinned chunks take their own addresses first)
FREE = [(0xF0A0, 0xF0EC), (0xD979, 0xD9A2), (0xC5D7, 0xC6DF), (0xDCB7, 0xDCF4), (0xDDB0, 0xDE34), (0xDE3D, 0xDE46),
        (0xDE47, 0xDF2C), (0xDF32, 0xDFDE), (0xE038, 0xE048), (0xCA35, 0xCAF4), (0xC6E0, 0xC7AA), (0xC7AE, 0xC7D4),
        (0xEC9B, 0xED64), (0xED7A, 0xED96),   # the old-room cleanup (asm/flip.asm: Clean); $ED65 is still called, $ED97 (RTS) is a branch target of ScanForItems
        (0xCB1C, 0xCB28),                    # ClearScreenData: never called (no code, table or pointer reaches it)
        (0xC46E, 0xC47C),                    # an unlabeled NMI-and-screen-on routine after ScreenNmiOff: never called
        (0xFFDB, 0xFFE8),                    # $FF padding of the internal header's title field (nothing reads it)
        (0xC003, 0xC019),                    # RandomNumbers (asm/scans.asm: Rand, reached by a JMP left at $C000)
        (0xF93E, 0xF948),                    # UpdateAllEnProjectiles' loop (Ep)
        (0xF348, 0xF350),                    # UpdateAllEnemies' loop (EnL)
        (0xF085, 0xF09C),                    # CollisionDetection's door loop (Dl)
        (0xFDFC, 0xFE04),                    # UpdateTourianItems' zebetite loop (Tz)
        (0xC042, 0xC0B6), (0xC37E, 0xC3C5), (0xC8E4, 0xC929), (0xC1BC, 0xC1D3),   # moved to bank 0 (COLD, below)
        (0xC583, 0xC58F), (0xC5CD, 0xC5CF),
        (0xC2B3, 0xC2BD), (0xC42C, 0xC433)]  # AddYToPtr02, WaitNMIPass: called from bank 0 only (cold_moves)  # InitBank2, 4, 5 (asm/graphics.asm: InitB, pinned at $C5B6, takes the rest)
# Code moved from the fixed bank to bank 0 (cold_moves): the power-on set-up after the RAM clear ($C03F-$C0B6, which
# runs with bank 0 mapped: a JMP is left at $C03F), PrepPPUPaletteString ($C37E-$C3C5, the title's star palettes, called
# only from bank 0), and SamusInit ($C8D1-$C929, once at the start of each area: a stub maps bank 0 around it). They go
# where stage 1 kept its work-RAM image, which stage 2 stores in bank 6 instead (stage1.FREE, bank 0 entries).
COLD = 0x945F, 0x955F
COLD2 = 0x81EE, 0x822C
COLD3 = 0x828A                                # RemoveIntroSprites ($C1BC-$C1D3, called only from bank 0), exactly in place of
                                              # UnusedIntroRoutine3 ($828A-$82A1), whose RTS at $82A2 its BEQ then uses
PAD = [(0xBFA0, 0xBFAF), (0xBFD5, 0xBFDF), (0xBFE0, 0xBFF9)]   # zero padding before the reset stub and vectors, the same in banks 0-6:
                                              # chunks named *_P (read-only, gameplay) go there, in every bank
APAD = [(0x8D3C, 0x8D5D)]                     # stray bytes after the area banks' shared code, the same place in
                                              # banks 1-5: chunks named *_Q (read-only, run with an area bank mapped)
BG_FREE = [(0xE7E1, 0xE81D)]
# blocks in the area banks that the game never reads (left over after each bank's metatile table and before its sound
# engine): asm/area.asm, assembled on its own. (bank, lo, hi)
AREA_FREE = [(1, 0xAFF4, 0xAFFF), (2, 0xAFE4, 0xAFFF), (3, 0xAF21, 0xAFFF), (3, 0xB1A0, 0xB1FF),
             (3, 0x8058, 0x80AF),   # EnemyMove itself: replaced in Tourian by EMT
             (3, 0x822B, 0x8295), (3, 0x82A5, 0x8317),
             (3, 0x9120, 0x9180), (3, 0x9434, 0x9480), (3, 0x9520, 0x955F),   # Kraid's / Ridley's sprite tiles not
             # loaded from here any more, or overwritten by entry $19 (GFX_SPLIT)
             (3, 0x80D1, 0x80F5), (3, 0x8114, 0x812E), (3, 0x814D, 0x8168), (3, 0x8187, 0x81AB), (3, 0x81B1, 0x81C6),
             # EnemyIfMoveFailed*'s landing branches and EnemyTriggerResting*: taken only when data1F <> 0 or for
             # movement-string enemies. In Tourian data1F is always 0 (DestroyEnemies clears it on every way in; its
             # only writers are the movement-string code, $F67E storing bits 2-3 of $977B, 0 for every Tourian type,
             # and $FB90/$FB93's INC/DEC)   # EnemyGetDeltaY's entry (now unused: EMT calls GDY) and its
             # movement-string code: only enemies whose $977B entry has bit 6 clear take it, and in Tourian only Metroids
             # (bit 6 set) reach EnemyMove
             (1, 0x9965, 0x99A0), (4, 0x9280, 0x935F), (4, 0x98C9, 0x9904), (5, 0x94B0, 0x951F),   # stage 1's work-RAM image
             # blocks (lib/stage1.py FREE: never read by the game; stage 2 keeps that image in bank 6, and area_code puts the
             # original bytes back after stage1_wram has read them)
             (1, 0x9520, 0x955F), (2, 0x9520, 0x955F), (4, 0x9520, 0x955F), (5, 0x9520, 0x955F),   # graphics never seen
             # (GFX_TAILS: banks 1, 2, 4; bank 5's $94B0-$955F is loaded by no graphics entry)
             (1, 0x8D5E, 0x8D5F), (2, 0x8D5E, 0x8D5F), (3, 0x8D5E, 0x8D5F), (4, 0x8D5E, 0x8D5F), (5, 0x8D5E, 0x8D5F),
             # the last two stray bytes after the shared code (APAD): each area bank's FastHit hit vector
             (4, 0xACD6, 0xAFFF), (4, 0xB0E7, 0xB1FF), (5, 0xABA7, 0xAFFF), (5, 0xB0E7, 0xB19F)]                  # the old wall and floor tile loop
ROOM_FIXED = [(0xEA42, 0xEA5C), (0xEA60, 0xEABB), (0xEF13, 0xEFF3), (0xEFF8, 0xF017), (0xF01C, 0xF033)]
                                              # the old room drawer (the new one still reads its mask table $EFF4 and
                                              # fill table $F018; $EABC-$EAC9 stay: the $FE path and AddToRoomPtr)
GLIST = 0xBF00                                # bank 6: the graphics load lists (were code at $C5D7-$C6DF)
GFX_CODE = (0xC5D7, 0xC6E0)
BANK0_GFX_CALLS = {0x9124: 'GC6D6', 0x9314: 'GTitle2', 0x9367: 'GC6D6', 0x93A8: 'GC6D6'}
WRAM_RES = [(0x74FE, 0x752E)]                 # the room fill table (48 bytes) and its area tag
WRAM_DEAD = [(0x752F, 0x754F), (0x76FC, 0x7738), (0x75E7, 0x7668)]
                                              # stage 1 code no longer reachable: its power-on generator (the unrolled
                                              # code is in the image now), its enemy-hit loop and frozen-enemy box test
WRAM_FREE = [(0x69B4, 0x6AF3), (0x6830, 0x6871), (0x6FF8, 0x6FFF), (0x690C, 0x6986), (0x6F50, 0x6FEF), (0x6D4B, 0x6DFF), (0x6C74, 0x6C7F), (0x77E2, 0x77EF), (0x6F22, 0x6F2F), (0x6F31, 0x6F3F),
             (0x6F41, 0x6F4F)] + WRAM_DEAD    # spare work RAM; $6FF0-$6FFA belong to the room drawer
                                              # ($690C: the continue code at bank 0 $8D95 counts tanks in every other
                                              # byte of the item history up to $690B, used or not, so no code below that)
WRAM_TITLE = [(0x6E00, 0x6F1F), (0x0110, 0x01BC)]
                                              # title and ending sprite memory, and page 1 below the deepest the stack
                                              # can reach ($01CA; only $0100-$010F are variables): copied only in play
WLOAD = 0xB9A8                                # bank 6, after the moved graphics table (29 entries + GFX_SPLIT's)
GFXT = 0xB8C0                                 # bank 6, unused block: the graphics table ($C6E0, 203 bytes) moves here


def off(bank, a): return bank * 0x4000 + a - 0x8000 if a < 0xC000 else 7 * 0x4000 + a - 0xC000


def split_places(prg, bank, spec):
    """Rewrite one placement region as [y bytes][x bytes] and re-point its frames; return N (x = y + N)."""
    ptab, slots, lo, hi = spec
    assert (hi - lo) % 2 == 0
    data = bytes(prg[off(bank, lo):off(bank, hi)])
    n = (hi - lo) // 2
    prg[off(bank, lo):off(bank, hi)] = data[0::2] + data[1::2]
    for k in range(slots):
        a = off(bank, ptab + 2 * k)
        p = prg[a] | prg[a + 1] << 8
        if lo <= p < hi:
            assert (p - lo) % 2 == 0, 'odd placement pointer'
            q = lo + (p - lo) // 2 - 3          # biased: Y starts at 3 (the frame header)
            prg[a] = q & 0xFF; prg[a + 1] = q >> 8
    return n


# Kraid's and Ridley's sprite tiles (bank 3 $8D60 / $9160, 1K each, loaded to $0C00 by graphics entries $11 / $13) take
# room in Tourian's bank. Their last 64 bytes are never seen: both load lists load entry $19 ($0FC0-$0FFF) right after
# them. And three runs of Ridley's are in other banks byte for byte: they are loaded from there (new entries $1D-$20).
# Freed in bank 3 (AREA_FREE): $9120-$9180, $9434-$9480, $9520-$955F.
GFX_TAILS = (0x06, 0x0E, 0x10)    # Brinstar's / Norfair's sprites (entry $19 follows: $0FC0-$0FFF), Kraid's BG3 ($16 follows:
                                  # $1FC0-$1FFF): their last 64 bytes (bank 1 / 2 / 4, $9520-$955F) are never seen
GFX_SPLIT = dict(
    kraid=(0x11, 0x3C0),                                            # entry $11: length $400 -> $3C0
    ridley=(0x13, (3, 0x9181, 0x0C21, 0x2B3)),                      # entry $13: bank 3 $9181-$9433 -> $0C21
    new=[(0x1D, (0, 0x8738, 0x0C00, 0x21)),                         # = bank 3 $9160-$9180
         (0x1E, (2, 0x9034, 0x0ED4, 0x2C)),                         # = bank 3 $9434-$945F
         (0x1F, (0, 0x8738, 0x0F00, 0x21)),                         # = bank 3 $9460-$9480
         (0x20, (3, 0x9481, 0x0F21, 0x9F))])                        # bank 3 $9481-$951F


def gfx_split(prg, orig_prg):
    """Rewrite graphics entries $11 / $13 and add $1D-$20 (GFX_SPLIT). Checks that what reaches the pattern table is
    the original's: each piece's source holds the original bytes for its destination (gfx_split_check, at the end)."""
    def put(i, e):
        a = off(6, GFXT + 7 * i)
        prg[a:a + 7] = bytes([e[0], e[1] & 255, e[1] >> 8, e[2] & 255, e[2] >> 8, e[3] & 255, e[3] >> 8])
    for k in GFX_TAILS:                                  # loads always followed by one over their last 64 bytes
        a = off(6, GFXT + 7 * k); n = (prg[a + 5] | prg[a + 6] << 8) - 0x40; prg[a + 5] = n & 255; prg[a + 6] = n >> 8
    k, n = GFX_SPLIT['kraid']; a = off(6, GFXT + 7 * k)
    assert prg[a:a + 7] == bytes([3, 0x60, 0x8D, 0x00, 0x0C, 0x00, 0x04]); prg[a + 5] = n & 255; prg[a + 6] = n >> 8
    k, e = GFX_SPLIT['ridley']; a = off(6, GFXT + 7 * k)
    assert prg[a:a + 7] == bytes([3, 0x60, 0x91, 0x00, 0x0C, 0x00, 0x04]); put(k, e)
    for i, e in GFX_SPLIT['new']:
        assert i == 29 + GFX_SPLIT['new'].index((i, e)) and GFXT + 7 * i + 7 <= WLOAD; put(i, e)


def gfx_split_check(prg, orig_prg):
    """After the whole build: Ridley's tiles $0C00-$0FBF come out of the pieces exactly as from the original block."""
    want = orig_prg[off(3, 0x9160):off(3, 0x9160) + 0x3C0]
    got = bytearray(0x3C0)
    for b, src, dest, n in [GFX_SPLIT['ridley'][1]] + [e for _, e in GFX_SPLIT['new']]:
        got[dest - 0xC00:dest - 0xC00 + n] = prg[off(b, src):off(b, src) + n]
    assert bytes(got) == want, 'split Ridley tiles differ'
    assert prg[off(3, 0x8D60):off(3, 0x8D60) + 0x3C0] == orig_prg[off(3, 0x8D60):off(3, 0x8D60) + 0x3C0], 'Kraid tiles changed'


RLD_SRC = """
; RLD: a compressed graphics block to the PPU (LoadGFX, lib/stage2.py gfx_compress). $01/$02 = the stream, $03/$04 =
; the PPU address. Stream: $00-$7F n: n+1 bytes follow as they are; $80-$FD n: the next byte n-$7D times; $FE lo hi:
; the stream goes on at that address (same bank); $FF: end.
        .org $%04X
RLD:    LDA $04
        STA $2006
        LDA $03
        STA $2006
        LDY #$00
rd0:    LDA ($01),Y
        INY
        BNE rd1
        INC $02
rd1:    CMP #$FE
        BCC rd4
        BNE rd9                 ; $FF: end
        LDA ($01),Y             ; $FE lo hi: the stream goes on at that address
        TAX
        INY
        BNE rd7
        INC $02
rd7:    LDA ($01),Y
        STA $02
        STX $01
        LDY #$00
        BEQ rd0
rd4:    CMP #$80
        BCS rd5
        TAX
        INX
rd2:    LDA ($01),Y
        STA $2007
        INY
        BNE rd3
        INC $02
rd3:    DEX
        BNE rd2
        BEQ rd0
rd5:    SBC #$7D
        TAX
        LDA ($01),Y
        INY
        BNE rd6
        INC $02
rd6:    STA $2007
        DEX
        BNE rd6
        BEQ rd0
rd9:    RTS
"""
RLD_LEN = 83
SXT = 0x9100                                      # bank 3: asm/area.asm SXT (asm/frozen.asm jumps there)
GFX_FREED = []                                    # (bank, lo, hi): block tails gfx_compress no longer needs


def rle(d):
    out = bytearray(); i = 0; lit = bytearray()
    def flush():
        nonlocal lit
        while lit:
            out.append(min(len(lit), 128) - 1); out.extend(lit[:128]); lit = lit[128:]
    while i < len(d):
        j = i
        while j < len(d) and d[j] == d[i] and j - i < 128: j += 1
        if j - i >= 3: flush(); out.append(0x80 + (j - i) - 3); out.append(d[i]); i = j
        else: lit.append(d[i]); i += 1
    flush(); out.append(0xFF)
    return bytes(out)


def unrle(s, rd=None):
    """Decode a stream; rd(addr, n) -> bytes follows $FE hops (s: bytes at the start, or None with rd and an address)."""
    if rd is None: rd = lambda a, n: s[a:a + n]
    out = bytearray(); i = 0 if not isinstance(s, int) else s
    while True:
        c = rd(i, 1)[0]; i += 1
        if c == 0xFF: return bytes(out)
        if c == 0xFE: lo, hi = rd(i, 2); i = lo | hi << 8; continue
        if c < 0x80: out.extend(rd(i, c + 1)); i += c + 1
        else: out.extend(rd(i, 1) * (c - 0x7D)); i += 1


def gfx_entries(prg, n):
    return [tuple(prg[off(6, GFXT + 7 * k) + i] for i in range(7)) for k in range(n)]


def rle_tokens(c):
    """Split an encoded stream (without its $FF) into tokens: literal runs and repeats."""
    out = []; i = 0
    while c[i] != 0xFF:
        n = c[i] + 2 if c[i] < 0x80 else 2
        out.append(bytes(c[i:i + n])); i += n
    return out


def gfx_compress(prg):
    """Run-length encode the graphics blocks that one table entry reads (or several, identically): bank 6's in place
    (stream at the block's start), bank 3's into bank 6's freed space, its streams hopping between free blocks ($FE).
    The entry's length field holds bank 6's decoder (RLD; >= $8000 marks a compressed block for CopyGFXBlock,
    asm/graphics.asm CGB) and bank 3's entries now read bank 6. Freed: GFX_FREED (bank 3's also to AREA_FREE)."""
    n = 29 + len(GFX_SPLIT['new'])
    ents = gfx_entries(prg, n)
    def rng(e): return (e[0], e[1] | e[2] << 8, e[5] | e[6] << 8)
    plan = {}
    for k, e in enumerate(ents):
        b, s, ln = rng(e)
        if b not in (3, 6): continue
        others = [rng(f) for j, f in enumerate(ents) if j != k and f[0] == b]
        if any(not (s + ln <= s2 or s2 + l2 <= s) and (s2, l2) != (s, ln) for _, s2, l2 in others): continue   # overlaps another block
        c = rle(bytes(prg[off(b, s):off(b, s) + ln]))
        if b == 6 and ln - len(c) < 9: continue
        plan.setdefault((b, s, ln), []).append(k)
    free6 = []
    for (b, s, ln), ks in sorted(plan.items()):
        if b != 6: continue
        c = rle(bytes(prg[off(b, s):off(b, s) + ln])); assert unrle(c) == bytes(prg[off(b, s):off(b, s) + ln])
        prg[off(b, s):off(b, s) + len(c)] = c
        free6.append([s + len(c), s + ln - 1])
    free6.sort(key=lambda r: r[0])
    big = max(free6, key=lambda r: r[1] - r[0])           # bank 6's decoder
    dec = big[0]
    code, lab = assemble(RLD_SRC % dec); assert len(code) == RLD_LEN, len(code)
    for a, v in code.items(): prg[off(6, a)] = v
    big[0] += RLD_LEN
    where = {}
    for (b, s, ln), ks in sorted(plan.items(), key=lambda t: -t[0][2]):
        if b != 3: continue                              # bank 3's blocks: into bank 6's free space
        toks = rle_tokens(rle(bytes(prg[off(b, s):off(b, s) + ln])))
        start = None; cur = None
        while toks:
            blk = max(free6, key=lambda r: r[1] - r[0]) if cur is None else cur
            room = blk[1] - blk[0] + 1
            if start is None: start = blk[0]
            a = blk[0]; out = bytearray()
            while toks:
                t = toks[0]; last = len(toks) == 1
                need = len(t) + (1 if last else 3)       # + $FF at the end, or room for a hop after it
                if len(out) + need <= room:
                    out += t; toks.pop(0)
                elif t[0] < 0x80 and room - len(out) - 3 >= 2:     # a literal run: split it to fill the block
                    k_ = room - len(out) - 3 - 1
                    out += bytes([k_ - 1]) + t[1:1 + k_]; toks[0] = bytes([t[0] - k_]) + t[1 + k_:]
                else:
                    break
            if not toks:
                out += b'\xFF'
                prg[off(6, a):off(6, a) + len(out)] = out; blk[0] += len(out); cur = None
            else:
                free6.remove(blk)
                nxt = max(free6, key=lambda r: r[1] - r[0])
                out += bytes([0xFE, nxt[0] & 255, nxt[0] >> 8])
                assert len(out) <= room, 'stream piece overflows its block'
                prg[off(6, a):off(6, a) + len(out)] = out
                if a + len(out) <= blk[1]: free6.append([a + len(out), blk[1]])
                cur = nxt
        rd = lambda a, n_: bytes(prg[off(6, a):off(6, a) + n_])
        assert unrle(start, rd) == bytes(prg[off(b, s):off(b, s) + ln]), 'bank 3 stream does not decode'
        where[(b, s, ln)] = start
        GFX_FREED.append((3, s, s + ln - 1))
    for (b, s, ln), ks in plan.items():
        for k in ks:
            a = off(6, GFXT + 7 * k); prg[a + 5] = dec & 255; prg[a + 6] = dec >> 8
            if b == 3: prg[a] = 6; prg[a + 1] = where[(b, s, ln)] & 255; prg[a + 2] = where[(b, s, ln)] >> 8
    for lo, hi in free6:
        if hi >= lo: GFX_FREED.append((6, lo, hi))
    for b, lo, hi in GFX_FREED:
        if b == 3 and (3, lo, hi) not in AREA_FREE: AREA_FREE.append((3, lo, hi))


ZL_LIST = [0x00, 0xFE, 0x1B, 0x14, 0x17, 0x15, 0x18, 0x19, 0x16, 0xFF]
ZL_E21 = ((6, 0xE0, 0x8B, 0x00, 0x14, 0x00, 0x05), (6, 0xF0, 0x8A, 0x10, 0x13, 0xF0, 0x05))   # (bank, src, dest, length)


def gfx_compress_areas(prg):
    """The area banks' (1, 2, 4, 5) graphics blocks run-length encoded in place, as gfx_compress does bank 6's: each bank
    gets its own copy of the decoder (RLD) in its freed space, and its entries' length fields hold that address. A small
    entry that reads bytes inside a block being compressed (bank 2's entry $1E, a copy of Ridley's tiles) gets a raw
    copy of its bytes in the freed space. What is left goes to AREA_FREE (the bank's code space)."""
    n = 29 + len(GFX_SPLIT['new'])
    ents = gfx_entries(prg, n)
    def rng(e): return (e[0], e[1] | e[2] << 8, e[5] | e[6] << 8)
    for b in AREA_GFX_BANKS:
        blocks = {}
        for k, e in enumerate(ents):
            bb, s, ln = rng(e)
            if bb == b and ln < 0x8000: blocks.setdefault((s, ln), []).append(k)
        inner = {}                                       # small entries inside a bigger block: copied out
        for (s, ln), ks in list(blocks.items()):
            outer = [(s2, l2) for (s2, l2) in blocks if (s2, l2) != (s, ln) and s2 <= s and s + ln <= s2 + l2]
            if outer: inner[(s, ln)] = blocks.pop((s, ln))
        for (s, ln) in blocks:
            assert not any((s2, l2) != (s, ln) and s < s2 + l2 and s2 < s + ln for (s2, l2) in blocks), 'overlapping blocks'
        free, done = [], []
        for (s, ln), ks in sorted(blocks.items()):
            raw = bytes(prg[off(b, s):off(b, s) + ln]); c = rle(raw)
            if ln - len(c) < 16: continue
            keep = {(s2, l2): bytes(prg[off(b, s2):off(b, s2) + l2]) for (s2, l2) in inner if s <= s2 and s2 + l2 <= s + ln}
            assert unrle(c) == raw
            prg[off(b, s):off(b, s) + len(c)] = c
            free.append([s + len(c), s + ln - 1]); done.append(((s, ln), ks, keep))
        if not done: continue
        free.sort(key=lambda r: r[0])
        big = max(free, key=lambda r: r[1] - r[0])
        assert big[1] - big[0] + 1 >= RLD_LEN + 8, 'bank %d: no room for the decoder' % b
        dec = big[0]
        code, _ = assemble(RLD_SRC % dec); assert len(code) == RLD_LEN
        for a, v in code.items(): prg[off(b, a)] = v
        big[0] += RLD_LEN
        for (s, ln), ks, keep in done:
            for k in ks:
                a = off(6, GFXT + 7 * k); prg[a + 5] = dec & 255; prg[a + 6] = dec >> 8
            for (s2, l2), data in keep.items():          # the inner entry's bytes, raw, in the freed space
                blk = next(r for r in free if r[1] - r[0] + 1 >= l2)
                d = blk[0]; prg[off(b, d):off(b, d) + l2] = data; blk[0] += l2
                for k in inner[(s2, l2)]:
                    a = off(6, GFXT + 7 * k); prg[a + 1] = d & 255; prg[a + 2] = d >> 8
        for lo, hi in free:
            if hi >= lo:
                GFX_FREED.append((b, lo, hi)); AREA_FREE.append((b, lo, hi))


AREA_GFX_BANKS = (1, 2, 4, 5)


def auto_org(prg, orig_prg, b, used, need):
    """Section placement 'auto': the start of bank b's longest run of AREA_FREE bytes that nothing has changed and the
    bank's other sections (used) do not take (the freed graphics tails are where these go; one auto group per bank)."""
    best = (0, None)
    ok = lambda a: prg[off(b, a)] == orig_prg[off(b, a)] and a not in used
    for bb, lo, hi in AREA_FREE:
        if bb != b: continue
        a = lo
        while a <= hi:
            if not ok(a): a += 1; continue
            e = a
            while e + 1 <= hi and ok(e + 1): e += 1
            if e - a + 1 > best[0]: best = (e - a + 1, a)
            a = e + 1
    assert best[1] is not None and best[0] >= need, 'bank %d: no free run of %d bytes for an auto section' % (b, need)
    return best[1]


def gfx_check(prg, orig_prg, glists):
    """Every load list: the pattern memory the new table writes (decoding compressed blocks) is the original's."""
    ref = bytearray(orig_prg); title.apply(ref)          # the original with the new title's tiles and its wider load
    oe = [tuple(orig_prg[off(7, 0xC6E0) + 7 * k + i] for i in range(7)) for k in range(29)]
    assert oe[21] == ZL_E21[0]; oe[21] = ZL_E21[1]
    orig_prg = ref
    ne = gfx_entries(prg, 29 + len(GFX_SPLIT['new']))
    og = gfx_lists(orig_prg)
    def apply(ents, ids, rom, comp):
        mem = [None] * 0x2000
        for i in ids:
            e = ents[i]; b = e[0]; s = e[1] | e[2] << 8; d = e[3] | e[4] << 8
            if e[6] & 0x80:
                data = unrle(s, lambda a, n_, b=b: bytes(rom[off(b, a):off(b, a) + n_]))
            else:
                data = bytes(rom[off(b, s):off(b, s) + (e[5] | e[6] << 8)])
            for j, v in enumerate(data): mem[(d + j) & 0x1FFF] = v
        return mem
    def lists(g):
        out = []; i = 0
        while i < len(g):
            j = g.index(0xFF, i); out.append((i, [x for x in g[i:j] if x != 0xFE])); i = j + 1
        return out
    for i, ids in lists(og):
        if i == 0x2D: continue                        # Ridley's old list (IB5 uses the copy at the end)
        new_ids = ids
        if 0x13 in ids:
            new_ids = ids[:ids.index(0x13) + 1] + [x for x, _ in GFX_SPLIT['new']] + ids[ids.index(0x13) + 1:]
        assert apply(oe, ids, orig_prg, False) == apply(ne, new_ids, prg, True), 'graphics list $%02X differs' % i
    ridl = len(og); assert glists[ridl:ridl + 12][:5] == [0x04, 0x05, 0x0A, 0x12, 0x13]
    o = apply(oe, [0x04, 0x05, 0x0A, 0x12, 0x13, 0x19, 0x16], orig_prg, False)
    nn = apply(ne, [x for x in glists[ridl:glists.index(0xFF, ridl)]], prg, True)
    assert o == nn, 'Ridley list differs'
    zi = len(glists) - len(ZL_LIST); assert glists[zi:] == ZL_LIST
    ids = [x for x in ZL_LIST if x not in (0xFE, 0xFF)]
    assert apply(oe, ids, orig_prg, False) == apply(ne, ids, prg, True), 'title list differs'


def gfx_lists(orig_prg):
    """The graphics load sequences at $C5D7-$C6DF (LDY #id / JSR $C7AB ... LDY #id / JMP $C7AB) as lists of ids:
    $FE where the code skips the next load unless $69B3 is zero, $FF at the end of each sequence."""
    out = []; a = GFX_CODE[0]
    while a < GFX_CODE[1]:
        b = [orig_prg[off(7, a + i)] for i in range(5)]
        if b[0] == 0xA0 and b[2] in (0x20, 0x4C) and b[3:] == [0xAB, 0xC7]:
            out.append(b[1])
            if b[2] == 0x4C: out.append(0xFF)
        elif b == [0xAD, 0xB3, 0x69, 0xF0, 0x05]:
            out.append(0xFE)
        else:
            raise SystemExit('unexpected graphics load code at $%04X' % a)
        a += 5
    return out


def chunks(src):
    out = []; cur = None
    for line in src.splitlines(keepends=True):
        m = re.match(r';@chunk\s+(\w+)(?:\s+\$([0-9A-Fa-f]{4}))?', line)
        if m:
            cur = [m.group(1), int(m.group(2), 16) if m.group(2) else None, '']; out.append(cur); continue
        if cur is None: continue
        cur[2] += line
    return out


def regions():
    return ([list(r) + ['pad'] for r in PAD] + [list(r) + ['apad'] for r in APAD] + [list(r) + ['fixed'] for r in FREE + ROOM_FIXED + BG_FREE] +
            [list(r) + ['wram'] for r in WRAM_FREE] + [list(r) + ['wram_t'] for r in WRAM_TITLE])


FIXED_ONLY = ('Vw',)                          # runs in the NMI on the title screen too, before work RAM has the code
ALLOW = {'fixed': ('fixed',), 'fw': ('fixed', 'wram'), 'any': ('fixed', 'wram', 'wram_t')}


def fits(name, kind, region_kind):
    if (region_kind == 'pad') != name.endswith('_P'): return False
    if region_kind == 'pad': return True
    if name.endswith('_Q') or region_kind == 'apad': return name.endswith('_Q') and region_kind == 'apad'
    if name in FIXED_ONLY: return region_kind == 'fixed'
    return region_kind in ALLOW[kind] and not (name.endswith('_W') and region_kind == 'fixed')


def place(parts, head, repack=False):
    """parts: [(source, kind)]. Returns (assembled bytes, labels, layout used)."""
    cs = []
    for src, kind in parts:
        cs += [(n, p, body, kind) for n, p, body in chunks(src)]
    s = head; at = 0x1000; starts = {}
    for name, pin, body, kind in cs:                       # measure every chunk
        a0 = pin if pin is not None else at
        s += ORG % a0 + body; starts[name] = a0
        if pin is None: at += 0x200
    o, _ = assemble(s)
    order = sorted(starts.values()) + [0x10000]
    nxt = {a: order[i + 1] for i, a in enumerate(order[:-1])}
    size = {name: max(a for a in o if starts[name] <= a < nxt[starts[name]]) - starts[name] + 1 for name, _, _, _ in cs}
    rec = layout.LAYOUT
    if not repack:
        changed = [n for n, p, b, k in cs if n not in rec or rec[n][1] != size[n]]
        if changed:
            raise SystemExit('code pieces changed size: %s; run build.py with --repack' % ', '.join(changed))
        org = {n: rec[n][0] for n, p, b, k in cs}
        for n, p, b, k in cs:                               # pinned pieces stay pinned
            assert p is None or org[n] == p, n
    else:
        import pack
        org = pack.pack(cs, size, regions(), fits)
        if os.environ.get('SLACK'):                       # report: free bytes left per kind of region
            used = {}
            for n, p_, b, k in cs:
                if p_ is None: used[n] = size[n]
            for r in regions():
                u = sum(size[n] for n in used if r[0] <= org[n] <= r[1])
                print('  %04X-%04X %-6s size %4d used %4d left %4d' % (r[0], r[1], r[2], r[1] - r[0] + 1, u, r[1] - r[0] + 1 - u))
    check(cs, org, size)
    s = head
    for name, pin, body, kind in cs:
        s += ORG % org[name] + body
    out, lab = assemble(s)
    return out, lab, {n: (org[n], size[n]) for n, p, b, k in cs}


def check(cs, org, size):
    """Every unpinned piece lies inside a region it may use, and no two pieces overlap."""
    regs = regions(); used = []
    for name, pin, body, kind in cs:
        a, n = org[name], size[name]
        if pin is None:
            assert any(r[0] <= a and a + n - 1 <= r[1] and fits(name, kind, r[2]) for r in regs), 'piece %s at $%04X' % (name, a)
        for b, m, other in used:
            assert a + n <= b or b + m <= a, 'pieces %s and %s overlap' % (name, other)
        used.append((a, n, name))


WLOAD_SRC = """
; bank 6: copy the work-RAM code segments into work RAM (called from LoadGFX with bank 6 mapped).
        .org $%04X
; LoadList's body (asm/graphics.asm maps this bank and jumps here): the WRAM code (WLoad, which reads the real
; $23), then the list, with $23 = 6 meanwhile so that each LoadGFX ends with this bank mapped again instead
; of the area's. Ends as the original lists: $23 back, that bank mapped, A = Y = bank, X = $FF.
LoadL6: TXA
        PHA
        JSR WLoad
        PLA
        TAX
        LDA $23
        PHA
        LDA #$06
        STA $23
ll0:    LDA GLIST,X
        INX
        CMP #$FF
        BEQ ll9
        CMP #$FE
        BNE ll2
        LDA GLIST,X
        INX
        LDY $69B3
        BEQ ll0
ll2:    TAY
        TXA
        PHA
        JSR $C7AB
        PLA
        TAX
        JMP ll0
ll9:    PLA
        STA $23
        TAY
        LDX #$FF
        JMP $C4EF
WLoad:  LDA $1D                 ; title, password screen: the rooms go back to the original's two buffers
        BEQ wl0                 ;  ($6000, $6400), where that code and the next game expect them (asm/flip.asm)
        LDA $26
        CMP #$78
        BNE wc2
        LDX #$00
wc1:    LDA $7800,X
        STA $6000,X
        LDA $7900,X
        STA $6100,X
        LDA $7A00,X
        STA $6200,X
        LDA $7B00,X
        STA $6300,X
        INX
        BNE wc1
wc2:    LDA $27
        CMP #$7C
        BNE wc4
        LDX #$00
wc3:    LDA $7C00,X
        STA $6400,X
        LDA $7D00,X
        STA $6500,X
        LDA $7E00,X
        STA $6600,X
        LDA $7F00,X
        STA $6700,X
        INX
        BNE wc3
wc4:    LDA #$%02X
        STA $26
        LDA #$%02X
        STA $27
        LDA #$%02X
        STA $21
wl0:    LDX #$00                ; the sprite clear at $7400: 64 x STA $0200+4k
        LDY #$00
wg1:    LDA #$8D
        STA $7400,X
        TYA
        STA $7401,X
        LDA #$02
        STA $7402,X
        INX
        INX
        INX
        INY
        INY
        INY
        INY
        BNE wg1
        LDX #$00                ; the HUD copy at $6C80: 40 x LDA #template / STA $0200+k,X, then JMP
wg2:    LDA #$A9
        STA $6C80,X
        LDA $E1B9,Y
        STA $6C81,X
        LDA #$9D
        STA $6C82,X
        TYA
        STA $6C83,X
        LDA #$02
        STA $6C84,X
        TXA
        CLC
        ADC #$05
        TAX
        INY
        CPY #$28
        BNE wg2
        LDA #$4C
        STA $6D48
        LDA #HTLO
        STA $6D49
        LDA #HTHI
        STA $6D4A
        LDA #$FF                ; nothing pre-drawn, nothing in progress
        STA $6828
        STA $6829
        LDA #$00
        STA $F8
        STA $22
        LDX #$00
wl1:    LDA WTab+1,X
        BEQ wl9
        CMP #$FF                ; marker: the gameplay-only segments follow
        BNE wl1a
        LDA $1D                 ; title / ending: leave their sprite RAM alone
        BNE wl9
        INX
        INX
        INX
        INX
        INX
        BNE wl1
wl1a:   STA $03
        LDA WTab,X
        STA $02
        LDA WTab+2,X
        STA $00
        LDA WTab+3,X
        STA $01
        LDY WTab+4,X
wl2:    DEY
        LDA ($00),Y
        STA ($02),Y
        TYA
        BNE wl2
        TXA
        CLC
        ADC #$05
        TAX
        BNE wl1
wl9:    LDX $23                 ; the area's fill table for the room drawer (asm/room_drawer.asm)
        DEX
        CPX #$05
        BCS wl10
        LDA TBOFF,X
        TAX
        LDY #$00
wt1:    LDA TBALL,X
        STA $74FE,Y
        INX
        INY
        CPY #$30
        BNE wt1
        LDA $23
        STA $752E
wl10:   RTS
TBOFF:  .byte $00,$30,$60,$90,$C0
TBALL:
%s
WTab:
"""


def stage1_wram(prg):
    """Stage 1's work-RAM code: the static image its power-on copier assembles from the chunk table at bank 0
    $8206 (bank, lo, hi, length ... $FF) into $74C0, plus what its generator writes: the sprite clear at $7400
    (64 x STA $0200+4i) and the HUD copy at $6C80 (40 x LDA #template / STA $0200+i,X, then JMP HudTail)."""
    w = {}; i = off(0, 0x8206); img = []
    while prg[i] != 0xFF:
        b, lo, hi, n = prg[i], prg[i + 1], prg[i + 2], prg[i + 3]
        a = lo | hi << 8; img += list(prg[off(b, a):off(b, a) + n]); i += 4
    for k, v in enumerate(img): w[0x74C0 + k] = v
    for k in range(64): w[0x7400 + 3 * k] = 0x8D; w[0x7401 + 3 * k] = 4 * k; w[0x7402 + 3 * k] = 0x02
    pat = bytes([0x8A, 0x08, 0x18, 0x69, 0x28, 0xAA, 0x28, 0xA9, 0x28, 0xA0, 0x28, 0xC0, 0x28, 0x60])
    ht = 0x74C0 + bytes(img).index(pat)                      # HudTail
    for x in range(40):
        a = 0x6C80 + 5 * x
        w[a] = 0xA9; w[a + 1] = prg[off(7, 0xE1B9 + x)]; w[a + 2] = 0x9D; w[a + 3] = x; w[a + 4] = 0x02
    w[0x6D48] = 0x4C; w[0x6D49] = ht & 255; w[0x6D4A] = ht >> 8
    for lo, hi in WRAM_DEAD + WRAM_RES:
        for a in range(lo, hi + 1): w.pop(a, None)
    return w


def fill_tables(orig_prg):
    """Per area bank 1-5, per room (48 bytes each): the byte offset of the first fill store the room drawer runs.
    The fill stores go outside in (rows 0, 14, 1, 13, ...); k = min(top, bottom) name-table rows the room's
    structures cover completely lets it skip 2k stores (6k bytes); 45 = every row covered (attribute fill only)."""
    import roomdraw as R
    frames.load(orig_prg)
    class D2(R.Draw):
        def init_tables(self):
            super().init_tables(); self.track = set()
        def put(self, addr, v):
            if hasattr(self, 'track'): self.track.add(addr & 0x3FF)
            super().put(addr, v)
    out = []
    for bank in R.AREA_BANKS:
        rd16 = lambda a: frames.rd(bank, a) | frames.rd(bank, a + 1) << 8
        n = (rd16(R.AREA_POINTERS + 2) - rd16(R.AREA_POINTERS)) // 2
        assert n <= 48
        tab = []
        for room in range(n):
            nt = {a for a in D2(bank, room, 0x60).track if a < 0x3C0}
            full = [all((r * 64 + k) in nt for k in range(64)) for r in range(15)]
            if all(full): tab.append(45); continue
            t = 0
            while full[t]: t += 1
            bb = 0
            while full[14 - bb]: bb += 1
            tab.append(6 * min(t, bb))
        out += tab + [0] * (48 - n)
    return out


FREE_REPORT = {}
FLIP_INIT = tuple(int(x, 16) for x in os.environ.get('FLIP_INIT', '60,64').split(','))   # test hook: start in the spare buffers


def flip_patches(prg, lab):
    """Tourian (bank 3): the two places that build a room RAM high byte from $61 (asm/flip.asm)."""
    t = lab['Base1'] & 0xFFFF
    a = off(3, 0x9D67); assert bytes(prg[a:a + 5]) == bytes([0x0A, 0x0A, 0x09, 0x61, 0x60])
    prg[a:a + 3] = bytes([0x4C, t & 255, t >> 8])
    a = off(3, 0x9FB2); assert bytes(prg[a:a + 4]) == bytes([0x0A, 0x0A, 0x09, 0x61])
    prg[a:a + 4] = bytes([0x20, t & 255, t >> 8, 0xEA])
    t = lab['ZCmp'] & 0xFFFF                            # the zebetite cleanup's comparison (see ZCmp)
    a = off(3, 0x9C8E); assert bytes(prg[a:a + 6]) == bytes([0x20, 0x64, 0x9D, 0x5D, 0x5A, 0x07])
    prg[a:a + 6] = bytes([0x20, t & 255, t >> 8, 0xEA, 0xEA, 0xEA])
    t = lab['MbHi'] & 0xFFFF                            # her explosion and final sweep (see MbHi)
    a = off(3, 0x9F1A); assert bytes(prg[a:a + 8]) == bytes([0x08, 0xA5, 0x9D, 0x0A, 0x0A, 0x28, 0x69, 0x61])
    prg[a:a + 8] = bytes([0x20, t & 255, t >> 8] + [0xEA] * 5)
    a = off(3, 0xA08C); assert bytes(prg[a:a + 10]) == bytes([0x08, 0xA5, 0x9D, 0x0A, 0x0A, 0x09, 0x61, 0x28, 0x69, 0x00])
    prg[a:a + 10] = bytes([0x20, t & 255, t >> 8] + [0xEA] * 7)


def cold_moves(prg, snap):
    """Copy the bank-0-only code (COLD, above) from stage 1's result into bank 0 and point its callers there.
    The pieces are moved whole, so their relative branches still land inside them; none has an absolute operand
    inside itself (checked), and nothing outside reaches into them but the entries redirected here."""
    import dis6502
    s7 = lambda a, n: list(snap[off(7, a):off(7, a) + n])
    def plain(lo, hi):                                   # no JSR/JMP/absolute operand into its own range
        a = lo
        while a <= hi:
            mn, md = dis6502.OPS[snap[off(7, a)]]; n = dis6502.SIZE[md]
            if n == 3 and md != 'rel':
                t = snap[off(7, a) + 1] | snap[off(7, a) + 2] << 8
                assert not lo <= t <= hi, 'absolute operand at $%04X into the moved range' % a
            a += n
        assert a == hi + 1, 'instruction runs past $%04X' % hi
    blk = []; at = COLD[0]
    # the power-on set-up, $C03F-$C0B6. Its $C06D-$C070 is stage 1's hook (JSR to its copier, NOP), which no longer
    # copies anything (stage 2 copies the work-RAM code, from bank 6): the two instructions it displaced, LDA #$0E /
    # STA $25, come back here, after setting $FF (the PPUCTRL copy: ClearNameTables at $C084 writes $2000 from it
    # before $C08F sets it, and an uninitialized $FF can turn NMI on in the middle of the start-up code) and the
    # pre-drawer's $22 and $F8 (asm/flip.asm: none running or suspended; reset does not clear page 0) to 0.
    assert snap[off(7, 0xC06D)] == 0x20 and snap[off(7, 0xC070)] == 0xEA
    plain(0xC03F, 0xC06C); plain(0xC071, 0xC0B6)
    boot = at
    blk += s7(0xC03F, 0xC06D - 0xC03F)
    blk += [0xA9, 0x00, 0x85, 0xFF, 0x85, 0x22, 0x85, 0xF8, 0xA9, 0x0E, 0x85, 0x25]
    blk += s7(0xC071, 0xC0B7 - 0xC071) + [0x4C, 0xB7, 0xC0]
    pal = at + len(blk)                                  # PrepPPUPaletteString, then on into SeparateControlBits
    plain(0xC37E, 0xC3C5)
    blk += s7(0xC37E, 0xC3C6 - 0xC37E) + [0x4C, 0xC6, 0xC3]
    # SamusInit: the stub left at $C8D1 stores AreaSamusY (the area bank's $95D9, read while that bank is mapped),
    # maps bank 0, calls the rest and maps the area's bank again. The rest runs as two pieces, $C8D1-$C901 in COLD2 and
    # $C902-$C929 (without the $95D9 store, $C90E-$C913) here; the one branch that crosses a gap is inside the second.
    assert bytes(snap[off(7, 0xC90E):off(7, 0xC914)]) == bytes([0xAD, 0xD9, 0x95, 0x8D, 0x0D, 0x03])
    assert snap[off(7, 0xC92A)] == 0x60
    plain(0xC8D1, 0xC901); plain(0xC902, 0xC90D); plain(0xC914, 0xC929)
    sib = at + len(blk)
    blk += s7(0xC902, 0xC90E - 0xC902) + s7(0xC914, 0xC92A - 0xC914) + [0x60]
    sia = COLD2[0]
    a2 = s7(0xC8D1, 0xC902 - 0xC8D1) + [0x4C, sib & 255, sib >> 8]
    assert sia + len(a2) - 1 <= COLD2[1]
    for k, v in enumerate(a2): prg[off(0, sia + k)] = v
    stub = [0xAD, 0xD9, 0x95, 0x8D, 0x0D, 0x03, 0xA0, 0x00, 0x20, 0xEF, 0xC4, 0x20, sia & 255, sia >> 8, 0xA4, 0x23, 0x4C, 0xEF, 0xC4]
    assert 0xC8D1 + len(stub) - 1 < 0xC8E4
    prg[off(7, 0xC8D1):off(7, 0xC8D1) + len(stub)] = bytes(stub)
    # AddYToPtr02 ($C2B3-$C2BD) and WaitNMIPass ($C42C-$C433): whole routines (nothing runs into them), called only from
    # bank 0 code ($8AF9; $90B4, $9373, $93C6): moved as they are, their callers pointed at the copies
    plain(0xC2B3, 0xC2BD); plain(0xC42C, 0xC433)
    wnp = at + len(blk); blk += s7(0xC42C, 8)
    ay2 = sia + len(a2); assert ay2 + 10 <= COLD2[1]
    for k, v in enumerate(s7(0xC2B3, 11)): prg[off(0, ay2 + k)] = v
    for a, t, was in ((0x8AF9, ay2, 0xC2B3), (0x90B4, wnp, 0xC42C), (0x9373, wnp, 0xC42C), (0x93C6, wnp, 0xC42C)):
        o = off(0, a); assert prg[o] == 0x20 and prg[o + 1] | prg[o + 2] << 8 == was, hex(a)
        prg[o + 1] = t & 255; prg[o + 2] = t >> 8
    assert at + len(blk) - 1 <= COLD[1], 'bank 0 block overflows by %d' % (at + len(blk) - 1 - COLD[1])
    for k, v in enumerate(blk): prg[off(0, at + k)] = v
    prg[off(7, 0xC03F):off(7, 0xC03F) + 3] = bytes([0x4C, boot & 255, boot >> 8])
    plain(0xC1BC, 0xC1D3)
    assert snap[off(7, 0xC1CF)] == 0xF0 and snap[off(7, 0xC1D0)] == 0xEA and snap[off(7, 0xC1BB)] == 0x60   # BEQ $C1BB (the RTS before it)
    assert snap[off(0, 0x82A2)] == 0x60
    ri = s7(0xC1BC, 0xC1D4 - 0xC1BC); ri[0xC1D0 - 0xC1BC] = 0x82A2 - (COLD3 + 0xC1D1 - 0xC1BC)
    for k, v in enumerate(ri): prg[off(0, COLD3 + k)] = v
    for a, op, t, was in ((0x8AED, 0x20, pal, 0xC37E), (0x8AFC, 0x4C, pal, 0xC37E), (0x8022, 0x20, COLD3, 0xC1BC)):
        o = off(0, a); assert prg[o] == op and prg[o + 1] | prg[o + 2] << 8 == was
        prg[o + 1] = t & 255; prg[o + 2] = t >> 8
    FREE_REPORT['bank0'] = COLD[1] - (at + len(blk)) + 1


def meta_counts(prg):
    """Metatiles per area bank (1..5): the highest metatile any room's structures use, plus one."""
    rd = lambda b, a: prg[b * 0x4000 + a - 0x8000]
    rd16 = lambda b, a: rd(b, a) | rd(b, a + 1) << 8
    out = {}
    for bank in range(1, 6):
        room_t, st_t = rd16(bank, 0x959A), rd16(bank, 0x959C)
        used = set()
        for r in range((st_t - room_t) // 2):
            p = rd16(bank, room_t + 2 * r) + 1
            while rd(bank, p) not in (0xFF, 0xFD, 0xFE): used.add(rd(bank, p + 1)); p += 3
        mx = 0
        for sidx in used:
            p = rd16(bank, st_t + 2 * sidx)
            assert rd(bank, p) != 0xFF, 'empty structure'
            while rd(bank, p) != 0xFF:
                n = rd(bank, p) & 15 or 16
                mx = max([mx] + [rd(bank, p + 1 + k) for k in range(n)]); p += n + 1
        out[bank] = mx + 1
    return out


def split_meta(prg, orig_prg):
    """Each area's metatile table as four tables M apart (top left, top right, bottom left, bottom right)."""
    mc = meta_counts(orig_prg)
    for bank, m in mc.items():
        meta = orig_prg[off(bank, 0x959E)] | orig_prg[off(bank, 0x959F)] << 8
        a = off(bank, meta)
        data = bytes(orig_prg[a:a + 4 * m])
        assert bytes(prg[a:a + 4 * m]) == data, 'stage 1 changed a metatile table'
        prg[a:a + 4 * m] = data[0::4] + data[1::4] + data[2::4] + data[3::4]
    return mc


def read(name): return open(os.path.join(ASM, name)).read()


def area_code(prg, orig_prg, wlab=None):
    """asm/area.asm: code in the area banks' unused blocks (AREA_FREE), per bank as AREA_SECTIONS lists, and each area
    bank's four stubs at $AFF4 (the bank's own routine, or the original). Every byte lands inside AREA_FREE on a byte
    nothing else changed, except the JMP over EnemyMove's entry ($8058) in banks with the emk section."""
    L = layout.LAYOUT
    import stage1
    for b_, a_, n_ in stage1.FREE:                   # stage 1's image copies in the area banks: unused now (see AREA_FREE)
        if 1 <= b_ <= 5: prg[off(b_, a_):off(b_, a_) + n_] = orig_prg[off(b_, a_):off(b_, a_) + n_]
    src = read('area.asm').replace('LS_ADDR', '$%04X' % L['LS'][0]).replace('CTL_ADDR', '$%04X' % L['Ctl'][0]).replace('L00_ADDR', '$%04X' % L['L00'][0]).replace('ZF_ADDR', '$%04X' % (L['ZV'][0] + 1)).replace('ZFZ_ADDR', '$%04X' % (L['ZV'][0] + 1 - 0x0E)).replace('ZV_ADDR', '$%04X' % L['ZV'][0])
    if wlab:                                         # MDF's constants: PalT[3] and bank 3's placement offset N (NE[3])
        tb = lambda a: prg[off(3 if a < 0xC000 else 7, a)]   # (PalT and NE are in the bank padding, the same in banks 0-6)
        src = src.replace('#PALT3', '#$%02X' % tb((wlab['PalT'] & 0xFFFF) + 3)).replace('#NE3', '#$%02X' % tb((wlab['NE'] & 0xFFFF) + 3))
    if wlab:                                         # labels of the placed fixed-bank / work-RAM code
        for k, nm in (('SFH_ADDR', 'SfH'), ('SFN_ADDR', 'SfN'), ('SFX_ADDR', 'SfX')): src = src.replace(k, '$%04X' % (wlab[nm] & 0xFFFF))
    parts = {}
    if wlab and 3 in AREA_SECTIONS and 'mdr' in [n for n, _ in AREA_SECTIONS[3]]:
        src += mx_section(prg, L['L00'][0])
    for chunk in src.split(';@')[1:]:
        name, _, body = chunk.partition('\n')
        parts[name.split()[0]] = body
    o = {}
    for b in range(1, 6):
        place = AREA_SECTIONS.get(b, ())
        secs = [n for n, _ in place]
        def sections_text(pl):
            t = '        .bank %d\n' % b
            for n, org in pl:                        # org None: right after the previous section
                if org is not None: t += '        .org $%04X\n' % org
                t += parts[n] + ('' if '%sEnd:' % n.capitalize() in parts[n] else '\n%sEnd:\n' % n.capitalize())
            return t
        autos = [i for i, (n, org) in enumerate(place) if org == 'auto']
        if autos:                                    # 'auto' groups: assemble once with each out of the way (at $6000 +
            dummy = {i: 0x6000 + 0x400 * k for k, i in enumerate(autos)}                # $400 k) to see their sizes and
            ob0, _ = assemble(sections_text([(n, dummy.get(i, org)) for i, (n, org) in enumerate(place)]))   # what the rest
            used = {a & 0xFFFF for a in ob0 if (a & 0xFFFF) >= 0x8000}                       # occupies; largest first
            size = {i: sum(1 for a in ob0 if dummy[i] <= (a & 0xFFFF) < dummy[i] + 0x400) for i in autos}
            got = {}
            for i in sorted(autos, key=lambda i: -size[i]):
                got[i] = auto_org(prg, orig_prg, b, used, size[i])
                used |= set(range(got[i], got[i] + size[i]))
            place = [(n, got.get(i, org)) for i, (n, org) in enumerate(place)]
        text = sections_text(place)
        stub = [('MelC' if 'mel' in secs else '$F03B'), ('LSK' if 'fast' in secs else '$%04X' % L['LS'][0]),
                ('L00K' if 'fast' in secs else 'MDX' if 'mdx' in secs else 'MDR0' if 'mdr' in secs else '$%04X' % L['L00'][0]), ('L01K' if 'fast' in secs else '$%04X' % L['L01'][0])]
        text += '        .org $AFF4\n' + ''.join('        JMP %s\n' % t for t in stub)
        hv = 'HTA' if 'hta' in secs else '$F140'     # FastHit's same-nametable exit: JMP ($8D5E)
        text += '        .org $8D5E\n        .byte <%s,>%s\n' % (hv, hv)
        if wlab:                                     # SfLoop's seam case: JMP ($955E)
            sv = 'SXT' if 'sxt' in secs else '$%04X' % (wlab['SfX'] & 0xFFFF)
            text += '        .org $955E\n        .byte <%s,>%s\n' % (sv, sv)
        ob, lab = assemble(text)
        rngs = []                                    # no two sections (or the stubs and vectors) share a byte
        prev = None
        for n, org in place:
            lo_ = org if org is not None else prev
            hi_ = lab[n.capitalize() + 'End'] & 0xFFFF
            rngs.append((lo_, hi_, n)); prev = hi_
        rngs += [(0xAFF4, 0xB000, 'stubs'), (0x8D5E, 0x8D60, '$8D5E'), (0x955E, 0x9560, '$955E')]
        rngs.sort()
        for (l1, h1, n1), (l2, h2, n2) in zip(rngs, rngs[1:]):
            assert h1 <= l2, 'bank %d: %s ($%04X-$%04X) overlaps %s ($%04X-$%04X)' % (b, n1, l1, h1, n2, l2, h2)
        if 'mdr' in secs:                            # the Metroid frames and placements MDR draws without reading them
            for fa, t0 in ((0xA5D7, 0xC0), (0xA5E4, 0xC3)):
                assert orig_prg[off(b, fa):off(b, fa) + 13] == bytes([0x32, 0x0C, 0x0C] + [t0 + d for d in (0, 1, 2, 0x10, 0x11, 0x12, 0x20, 0x21, 0x22)] + [0xFF])
            assert orig_prg[off(b, 0xA57A):off(b, 0xA57A) + 18] == bytes(sum(([y, x] for y in (0xF4, 0xFC, 0x04) for x in (0xF4, 0xFC, 0x04)), []))
            assert orig_prg[off(b, 0xA540 + 4):off(b, 0xA540 + 6)] == bytes([0x7A, 0xA5])   # placement 2 = $A57A
        if 'mdf' in secs:                            # what MDQ / MDF do without reading it: UpdateEnemy $F410-$F42F, DrawEnemy's start
            ue = bytes.fromhex('2094E020588' + '0A64BBD0F04100' + '8A56B3004A9A3856BBDF46AF00320' + '8BDDA64B')
            assert orig_prg[off(7, 0xF410):off(7, 0xF42F)] == ue and prg[off(7, 0xF410):off(7, 0xF42F)] == ue
            assert orig_prg[off(7, 0xDD8B):off(7, 0xDD92)] == bytes([0xA6, 0x4B, 0xBD, 0xF7, 0x6A, 0xC9, 0xF7])
            assert orig_prg[off(7, 0xDE3D):off(7, 0xDE40)] == bytes([0x38, 0xE9, 0x10])        # ReduceYRadius: SEC / SBC #$10
            for fa in (0xA5D7, 0xA5E4): assert orig_prg[off(b, fa) + 1:off(b, fa) + 3] == bytes([0x0C, 0x0C])
            assert lab['MdfEnd'] & 0xFFFF <= 0x9434
        if 'umk' in secs: assert lab['UmK'] & 0xFFFF == 0xAF90       # scans.asm's Um jumps there
        ends = sorted((lab[n.capitalize() + 'End'] & 0xFFFF, n) for n in secs)
        starts = sorted((org or 0, n) for n, org in place)
        for n, org in place:                         # each section ends inside the free block it starts in
            st = org if org is not None else None
        for i, (n, org) in enumerate(place):
            lo = org if org is not None else lab[place[i - 1][0].capitalize() + 'End'] & 0xFFFF
            hi = lab[n.capitalize() + 'End'] & 0xFFFF
            blk = [r for r in AREA_FREE if r[0] == b and r[1] <= lo <= r[2]] or [r for r in AREA_FREE if r[0] == b and lo == r[2] + 1]
            assert blk and hi <= blk[0][2] + 1 and not (lo < 0xAFF4 <= hi - 1), 'area section %s in bank %d: $%04X-$%04X' % (n, b, lo, hi)
        for a, v in ob.items():
            assert a not in o; o[a] = v
    for a, v in o.items():
        bank, ad = (a >> 16) - 1, a & 0xFFFF
        if 'fcu' in [n for n, _ in AREA_SECTIONS.get(bank, ())] and (0x8403 <= ad <= 0x8405 or 0x84B5 <= ad <= 0x84B7):   # the JSRs to FCU / FCL
            assert orig_prg[off(bank, 0x8403):off(bank, 0x8406)] == bytes([0x20, 0x70, 0xE7]) and orig_prg[off(bank, 0x84B5):off(bank, 0x84B8)] == bytes([0x20, 0xF1, 0xE8])
            prg[off(bank, ad)] = v; continue
        if 'fcd' in [n for n, _ in AREA_SECTIONS.get(bank, ())] and (0x8459 <= ad <= 0x845B or 0x850C <= ad <= 0x850E):   # the JSRs to FCD / FCR
            assert orig_prg[off(bank, 0x8459):off(bank, 0x845C)] == bytes([0x20, 0x7B, 0xE7]) and orig_prg[off(bank, 0x850C):off(bank, 0x850F)] == bytes([0x20, 0xFC, 0xE8])
            prg[off(bank, ad)] = v; continue
        if 'emk' in [n for n, _ in AREA_SECTIONS.get(bank, ())] and 0x8058 <= ad <= 0x805A:   # EnemyMove's entry: JMP EMK over LDX $4B / LDA
            assert orig_prg[off(bank, 0x8058):off(bank, 0x805B)] == bytes([0xA6, 0x4B, 0xBD])
            prg[off(bank, ad)] = v; continue
        if 'cns' in [n for n, _ in AREA_SECTIONS.get(bank, ())] and 0x95AE <= ad <= 0x95B9:   # the area vectors -> CNC / CNS / ZLM / ZLZ
            assert orig_prg[off(bank, 0x95AE):off(bank, 0x95BA)] == bytes.fromhex('4C6F9C4CE69C4C219D4C3D9D')
            assert orig_prg[off(7, 0xEEAE):off(7, 0xEEEE)] == prg[off(7, 0xEEAE):off(7, 0xEEEE)]   # ZLM / ZLZ's callers
            prg[off(bank, ad)] = v; continue
        if 'snd' in [n for n, _ in AREA_SECTIONS.get(bank, ())] and 0xB3CA <= ad <= 0xB3CF:   # SoundEngine's three chain calls -> JSR SEK
            assert orig_prg[off(bank, 0xB3CA):off(bank, 0xB3D6)] == bytes([0x20, 0x1B, 0xB3, 0x20, 0x4B, 0xB3, 0x20, 0x3D, 0xB3, 0x20, 0x36, 0xBC])
            prg[off(bank, ad)] = v; continue
        assert any(b == bank and lo <= ad <= hi for b, lo, hi in AREA_FREE), 'area code outside AREA_FREE: %d:%04X' % (bank, ad)
        assert prg[off(bank, ad)] == orig_prg[off(bank, ad)], 'area code over changed byte %d:%04X' % (bank, ad)
        prg[off(bank, ad)] = v
    AREA_REPORT.update({b: sum(1 for a in o if (a >> 16) - 1 == b) for b in range(1, 6)})


NOBJ_N = None
MX_FRAME = 0x8A26                                # bank 3: the bomb explosion's 12-sprite frame (header $08, attributes by FD)


def mx_section(prg, l00):
    """asm/area.asm's L00 stub target in Tourian (section mdx): the frame at MX_FRAME compiled, the Metroid frames to MDA
    (as MDR0), anything else to L00. The compiled frame does what L00 (and Ctl for its FD bytes) does for it, with the
    same results: the OAM bytes, $5B, X, Y, $00/$01 (moved past the FD bytes), $05 / $0F (the last FD's attribute), A and
    N/V/Z/C at L00's JMP $DF2D. Only with $6B = 0 (attributes as in the frame), the object placement it is drawn with
    ($02/$03 and $06/$07) and X <= $D0 (no wrap). Built from the ROM's own frame and placement bytes."""
    b3 = lambda a: prg[off(3, a)]
    fp = MX_FRAME
    hdr = b3(fp)
    pp = b3(0x86DF + 2 * (hdr & 0x0F)) | b3(0x86E0 + 2 * (hdr & 0x0F)) << 8   # ObjD's placement table
    xp = pp + NOBJ_N
    sprites, y, i, adv, attrs = [], 3, 3, 0, []
    while True:
        v = b3(fp + i)
        if v == 0xFF: break
        if v == 0xFD:                                    # new attribute byte; Ctl moves the frame pointer by 2
            attrs.append((len(sprites), b3(fp + i + 1))); i += 2; adv += 2; continue
        assert v < 0xFC, 'mx frame: control byte %02X' % v
        sprites.append((v, b3(pp + y), b3(xp + y))); i += 1; y += 1
    n = len(sprites); assert 0 < n and 4 * n <= 0x30 and (fp & 0xFF) + adv < 0x100 and (fp + adv) >> 8 == fp >> 8
    seg = [None] * n                                     # attribute per sprite: None = $0F as Dr0 left it
    for k0, a in attrs:
        for k in range(k0, n): seg[k] = a
    out = [';@mdx', 'mxm:    LDA $00                 ; the Metroid frames, as MDR0', '        CMP #$D7', '        BEQ mx0', '        CMP #$E4',
           '        BNE mxh', 'mx0:    CPX #$DC', '        BCS mxh', '        JMP MDA', 'mxh:    JMP $%04X' % l00, 'MDX:    LDA $01', '        CMP #$A5', '        BEQ mxm', '        CMP #$%02X' % (fp >> 8), '        BNE mxh',
           '        LDA $00', '        CMP #$%02X' % (fp & 0xFF), '        BNE mxh', '        LDA $6B', '        BNE mxh']
    for zp, v in ((0x02, pp & 0xFF), (0x03, pp >> 8), (0x06, xp & 0xFF), (0x07, xp >> 8)):
        out += ['        LDA $%02X' % zp, '        CMP #$%02X' % v, '        BNE mxh']
    out += ['        CPX #$%02X' % (0x101 - 4 * n), '        BCS mxh']
    def stores(off_, groups):
        for val, ks in groups:
            out.append(val)
            out.extend('        STA $%04X,X' % (0x200 + 4 * k + off_) for k in ks)
    tiles = {}
    for k, (t, dy, dx) in enumerate(sprites): tiles.setdefault(t, []).append(k)
    stores(1, [('        LDA #$%02X' % t, ks) for t, ks in tiles.items()])
    at = {}
    for k in range(n): at.setdefault(seg[k], []).append(k)
    stores(2, [('        LDA $0F' if a is None else '        LDA #$%02X' % a, ks) for a, ks in at.items()])
    ys = {}
    for k, (t, dy, dx) in enumerate(sprites): ys.setdefault(dy, []).append(k)
    stores(0, [('        LDA $0A\n        CLC\n        ADC #$%02X' % d, ks) for d, ks in ys.items()])
    xs = {}
    for k, (t, dy, dx) in enumerate(sprites): xs.setdefault(dx, []).append(k)
    stores(3, [('        LDA $0B\n        CLC\n        ADC #$%02X' % d, ks) for d, ks in xs.items()])
    last = [a for a in seg if a is not None]
    out += ['        TXA', '        CLC', '        ADC #$%02X' % (4 * n), '        STA $5B',
            '        LDA #$%02X' % ((fp + adv) & 0xFF), '        STA $00']
    if last: out += ['        LDA #$%02X' % last[-1], '        STA $05', '        STA $0F']
    out += ['        LDA $0B                 ; V as L00 leaves it: the last sprite\'s x add',
            '        CLC', '        ADC #$%02X' % sprites[-1][2],
            '        LDX $5B', '        LDY #$%02X' % (3 + n), '        LDA #$FF', '        CMP #$FF', '        JMP $DF2D', 'MdxEnd:', '']
    return '\n'.join(out)


AREA_REPORT = {}
AREA_SECTIONS = {                                # per area bank: (asm/area.asm section, address or None = after the last,
                                                 # or 'auto' = the bank's longest free run)
    1: (('snd', 'auto'),),                                                     # Brinstar
    2: (('snd', 'auto'),),                                                     # Norfair
    3: (('snd', 0xAF21), ('gdy', 0xB1A0), ('gdx', 0x82A5), ('emt', 0x8058), ('mvb', 0x8F90), ('mvt', 0xAFD7),
        ('hta', 0x8F00),
        ('mdr', 0x9120), ('mdt', 0x9434), ('mda', 0x9520), ('fcu', 0x8D60), ('fcl', None), ('sxt', SXT),
        ('mdf', 0x9181), ('mdx', None), ('eth', 0x9481), ('fcd', 'auto'), ('fcr', 'auto'), ('fcw', 'auto'), ('cns', 'auto'), ('zln', 'auto'), ('zlk', 'auto'), ('zlz', 'auto')),                                       # Tourian
    4: (('mel', 0xACD6), ('fast', None), ('umk', 0xAF90), ('snd', 'auto'), ('fcu', 'auto'), ('fcl', 'auto'), ('fcd', 'auto'),
        ('fcr', 'auto'), ('fcw', 'auto')),                                                       # Kraid
    5: (('fast', 0xABA7), ('emk', None), ('snd', 'auto'), ('fcu', 'auto'), ('fcl', 'auto'), ('fcd', 'auto'), ('fcr', 'auto'), ('fcw', 'auto')),   # Ridley (no mellows there)
}


def segments(addrs):
    if not addrs: return []
    out = []; s0 = addrs[0]; p = s0
    for a in addrs[1:]:
        if a != p + 1 or a - s0 >= 255: out.append((s0, p)); s0 = a
        p = a
    out.append((s0, p)); return out


def build(rom, orig_prg, repack=False):
    """rom: bytearray, the stage 1 iNES file (16-byte header). orig_prg: the original 128K PRG. Applied in place.
    Returns the layout used."""
    prg = memoryview(rom)[16:]
    snap = bytes(prg)                                    # stage 1's result, before anything below moves
    asm6502.ROM_READ = lambda bk, a: orig_prg[off(bk, a)]
    ne = [0] * 8
    for bank, spec in PLACE_EN.items():
        ne[bank] = split_places(prg, bank, spec)
    nobj = None
    for bank in range(1, 6):
        n = split_places(prg, bank, PLACE_OBJ)
        assert nobj in (None, n); nobj = n
    glists = gfx_lists(orig_prg)
    ridl = len(glists)                                   # Ridley's list again at the end, with GFX_SPLIT's extra loads
    i = glists.index(0x13, 0x2D); j = glists.index(0xFF, 0x2D)
    assert glists[0x2D:j] == [0x04, 0x05, 0x0A, 0x12, 0x13, 0x19, 0x16]
    glists = glists + glists[0x2D:i + 1] + [id_ for id_, _ in GFX_SPLIT['new']] + glists[i + 1:j + 1]
    assert glists[:10] == [0x15, 0x00, 0xFE, 0x1B, 0x14, 0x17, 0x18, 0x19, 0x16, 0xFF]
    ztl = len(glists)                                    # the title's list (GTitle): the font before the title tiles,
    glists += ZL_LIST                                    # whose load now starts at $1310 (ZERO LAG, lib/title.py)
    for i, v in enumerate(glists): prg[off(6, GLIST + i)] = v
    subst = lambda s: s.replace('GFXT', '$%04X' % GFXT).replace('WLOADA', '$%04X' % WLOAD).replace('GLIST', '$%04X' % GLIST)
    subst0 = subst
    subst = lambda s_: subst0(s_).replace('GTitle:  LDX #$00', 'GTitle:  LDX #$%02X' % ztl)
    src = subst(read('sprites.asm') + read('graphics.asm')).replace('IB5:    LDX #$2D', 'IB5:    LDX #$%02X' % ridl)
    src = src[:src.index(';@chunk GfxJ')]                # sprite pieces (+ graphics.asm's preamble); the graphics
    gsrc = subst(read('graphics.asm')).replace('IB5:    LDX #$2D', 'IB5:    LDX #$%02X' % ridl) + read('flip_fixed.asm')                   # pieces are placed on their own, fixed bank only
    src += read('frozen.asm') + read('hit_loop.asm') + read('walls.asm') + read('sound.asm') + read('scans.asm')
    rsrc = read('room_drawer.asm') + read('flip.asm')
    for b, m in split_meta(prg, orig_prg).items(): rsrc = rsrc.replace('$MT%d' % b, '$%02X' % m)
    prg[off(6, GFXT):off(6, GFXT) + 203] = orig_prg[off(7, 0xC6E0):off(7, 0xC6E0) + 203]
    e = off(6, GFXT) + 21 * 7                            # ZERO LAG: the title tile load starts 15 tiles earlier,
    assert bytes(prg[e:e + 7]) == bytes(ZL_E21[0])      # bank 6 $8AF0 -> tiles $31-$3F (lib/title.py)
    prg[e:e + 7] = bytes(ZL_E21[1])
    title.apply(prg)                                     # the title screen (bank 0 strings, its tiles in bank 6), before
                                                         # the graphics are compressed
    gfx_split(prg, orig_prg)
    gfx_compress(prg)
    gfx_compress_areas(prg)
    src = src.replace('$NOBJ', '$%02X' % nobj)
    for i in range(8): src = src.replace('$NE%d' % i, '$%02X' % ne[i])
    head = src[:re.search(r'^;@chunk', src, re.M).start()] + rsrc[:re.search(r'^;@chunk', rsrc, re.M).start()]
    out, lab, used = place([(src, 'fw'), (gsrc, 'fixed'), (rsrc, 'any')], head, repack)
    wram = stage1_wram(bytes(prg))
    for a, v in out.items():
        if 0x6000 <= a < 0x8000 or 0x100 <= a < 0x200: wram[a] = v; continue
        if 0xB4BD <= a <= 0xB4FA:                        # the sound routine the code banks 0-5 share
            for bk in range(6): prg[off(bk, a)] = v
            continue
        if 0x8D3C <= a <= 0x8D5F:                        # after the shared area code: the same in banks 1-5
            for bk in range(1, 6): prg[off(bk, a)] = v
            continue
        if 0xBFA0 <= a < 0xBFFA:                         # bank padding: the same in banks 0-6
            for bk in range(7): prg[off(bk, a)] = v
            continue
        assert a >= 0xC000, hex(a)
        prg[off(7, a)] = v
    flip_patches(prg, lab)
    global NOBJ_N
    NOBJ_N = nobj
    area_code(prg, orig_prg, lab)
    cold_moves(prg, snap)
    for a, name in BANK0_GFX_CALLS.items():              # bank 0 callers of the old load sequences
        assert prg[off(0, a)] == 0x20
        t = lab[name] & 0xFFFF
        prg[off(0, a) + 1] = t & 255; prg[off(0, a) + 2] = t >> 8
    # work-RAM image: contiguous segments, stored in bank 6 after WLoad and its table. The sprite clear at $7400
    # and the HUD copy at $6C80 are regular, so WLoad writes them with two loops instead of storing them.
    ht = wram[0x6D49] | wram[0x6D4A] << 8
    for a in list(range(0x7400, 0x74C0)) + list(range(0x6C80, 0x6D4B)): del wram[a]
    intitle = lambda a: any(lo <= a <= hi for lo, hi in WRAM_TITLE)
    segs = segments(sorted(a for a in wram if not intitle(a)))
    tsegs = segments(sorted(a for a in wram if intitle(a)))
    ft = fill_tables(orig_prg)
    wsrc = WLOAD_SRC % (WLOAD, FLIP_INIT[0], FLIP_INIT[1], FLIP_INIT[0] ^ FLIP_INIT[1], NL.join('        .byte ' + ','.join('$%02X' % v for v in ft[i:i + 16]) for i in range(0, len(ft), 16)))
    if FLIP_INIT != (0x60, 0x64):
        # test build only: the rooms are now in $6000/$6400 (for the title and password code); keep the same rooms
        # in the start buffers too, so that $26/$27 = FLIP_INIT point at them and a second WLoad copies nothing stale
        wm = ['wc4:    LDX #$00', 'wm1:'] + ['        LDA $%04X,X\n        STA $%04X,X' % (0x6000 + p * 0x100, ((FLIP_INIT[p >> 2] << 8) + (p & 3) * 0x100)) for p in range(8)]
        wsrc = wsrc.replace('wc4:    LDA #$', NL.join(wm + ['        INX', '        BNE wm1', '        LDA #$']), 1)
        wsrc = wsrc.replace('        BEQ wl0 ', '        BNE wt0\n        JMP wl0\nwt0:    ', 1)
    wsrc = wsrc.replace('HTLO', '$%02X' % (ht & 255)).replace('HTHI', '$%02X' % (ht >> 8)).replace('GLIST', '$%04X' % GLIST)
    spare = 8                                            # table entries kept for segments split between blocks
    nseg = len(segs) + len(tsegs) + (1 if tsegs else 0) + spare
    code0, _ = assemble(wsrc + '        .byte $00,$00' + NL)
    tab_end = max(code0) + 1 + 5 * nseg + 2
    blocks = [[tab_end, 0xBEFF], [0x99C0, 0x9D9F], [0x8AA0, 0x8AEF], [0x98A0, 0x997F], [GLIST + len(glists), 0xBF9F]]
    gf = sorted([lo, hi] for b, lo, hi in GFX_FREED if b == 6 and hi - lo + 1 >= 8)   # graphics tails compression freed
    for lo, hi in gf: assert not any(lo <= b_[1] and b_[0] <= hi for b_ in blocks), 'freed graphics overlap a block'
    blocks += gf
    def store(lo, hi):                                   # -> [(work RAM address, bank 6 address, length)]
        out = []
        while lo <= hi:
            n = hi - lo + 1
            fit = [bl for bl in blocks if bl[1] - bl[0] + 1 >= n]
            if fit: bl = fit[0]
            else:
                bl = max(blocks, key=lambda b: b[1] - b[0]); n = bl[1] - bl[0] + 1
                if n < 8: raise SystemExit('bank 6 has no room for the work-RAM code (%d bytes left over)' % (hi - lo + 1))
            out.append((lo, bl[0], n)); bl[0] += n; lo += n
        return out
    pieces = [x for lo, hi in segs for x in store(lo, hi)]
    tpieces = [x for lo, hi in tsegs for x in store(lo, hi)]
    assert len(pieces) + len(tpieces) + (1 if tpieces else 0) <= nseg, 'more split segments than table entries kept'
    tab = ''
    for lo, d, n in pieces + ([(None, 0, 0)] if tpieces else []) + tpieces:
        if lo is None:
            tab += '        .byte $00,$FF,$00,$00,$00' + NL; continue
        tab += ('        .byte $%02X,$%02X,$%02X,$%02X,$%02X' + NL) % (lo & 255, lo >> 8, d & 255, d >> 8, n)
    code, _ = assemble(wsrc + tab + '        .byte $00,$00' + NL)
    assert max(code) + 1 <= tab_end
    for a, v in code.items(): prg[off(6, a)] = v
    for lo, d, n in pieces + tpieces:
        for k in range(n): prg[off(6, d + k)] = wram[lo + k]
    for x in range(40):                                  # the HUD template WLoad reads is where stage 1 read it
        assert prg[off(7, 0xE1B9 + x)] == orig_prg[off(7, 0xE1B9 + x)]
    FREE_REPORT['bank6'] = sum(b[1] - b[0] + 1 for b in blocks)
    gfx_check(prg, orig_prg, glists)                     # (bank 0 and bank 6 are final here)
    return used

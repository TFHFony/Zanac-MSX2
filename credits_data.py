"""The pages of the end credits as cells that stay on the screen while the ground scrolls under them (src/credits.inc).
The game's own table (4775h/47AAh) lists, for each page, the lines (screen row: text); here they are rendered once:
a line is its text between two blanks in black cells, centred on column 12 (even length: length + 2 cells, odd length:
length + 3 cells, the text half a cell off the middle of the block so that it is exactly centred).  A table cell that the scroll
shows in two parts (R#23 mod 8 = f) is a pair: the lines of the cell above and of its own line, 16 bytes; the Z80 code makes
table set f from it:  lines 0..f-1 = the last f lines of the one above, lines f..7 = the first 8-f lines of its own."""
import hashlib
PAGES = [{5: 'GAME DESIGN', 7: 'JANUS', 8: 'MOO', 9: 'JEMINI'}, {5: 'PROGRAM', 7: 'MOO', 8: 'JEMINI'}, {5: 'MUSIC', 7: 'MIYAMOTO'},
         {5: 'SOUND', 7: 'JEMINI'}, {5: 'SOUND', 6: 'PROGRAM', 8: 'JEMINI'}, {5: 'GRAPHICS', 7: 'JANUS', 8: 'YORIKI'},
         {5: 'THANKS', 7: 'PAL', 8: 'LUNARIAN', 9: 'WAO'}]
GPAT = bytes([191, 253, 119, 252, 95, 251, 254, 215])   # the ground tile 39 (colour C2h): what the strips next to a block show
CODE0 = 0xB0                        # first tile code of the text cells (the logo tiles B0h-E6h, which the logo page restores)
MAXCODES = 55
NPATS = 12                          # sprite patterns (16 x 16, 4 numbers each) at the end of the table: slots 52..63, borrowed
SPAT0 = (64 - NPATS) * 4            # their first pattern number
MAXSPR = [0]
MAXLINE = [0]

def make(rom):
    glyph = lambda ch: bytes(rom[0x608A - 0x4000 + (ord(ch) - 0x41) * 8:][:8]) if ch != ' ' else bytes(8)
    assert glyph('Z').hex() == '007f0e1c38707f00' and glyph('A').hex() == '003e7171717f7100'
    out = ['; made by credits_data.py: the end credits pages as cells', 'cr_tab:']
    sigs = []
    body = []
    for p, page in enumerate(PAGES):
        lines = {}
        for r, t in page.items():
            n = len(t)
            w = n + 2 if n % 2 == 0 else n + 3
            x0 = (w * 8 - n * 8) // 2
            img = [0] * 8                                   # the whole line as a bit string per pixel row
            for i, ch in enumerate(t):
                g = glyph(ch)
                for y in range(8):
                    img[y] |= g[y] << (w * 8 - x0 - 8 * (i + 1))
            lines[r] = (12 - w // 2, w, img)
        sig = sum(r * (len(t) + 2) for r, t in page.items()) & 255
        assert sig not in sigs, 'page signatures are not unique'
        sigs.append(sig)
        def sl(r, x):                                       # 8 bytes of the cell in column x of line r, zeros if it is not in the line
            if r not in lines: return bytes(8)
            c0, w, img = lines[r]
            if not (c0 <= x < c0 + w): return bytes(8)
            sh = (w - 1 - (x - c0)) * 8
            return bytes((img[y] >> sh) & 255 for y in range(8))
        span = lambda r: set(range(lines[r][0], lines[r][0] + lines[r][1])) if r in lines else set()
        # the box: every text line (a band of 8 lines = 2 halves of 4) with a margin of half a band above and below it.  Half h:
        # black where some line r has 2r-1 <= h <= 2r+2 and the cell is in its span.  Ring cell k shows at f' = 0 the halves 2k, 2k+1
        # and at f' = 4 the halves 2k-1, 2k.  A cell is a tile (black, with text) in a phase when both halves it shows are black;
        # otherwise it keeps the real ground tile.  The rest of the black (the margin halves in cells that show ground in the other
        # half) is drawn by sprites, which stand still on the screen: the real ground stays visible next to it.
        def black(h, x): return any(2 * r - 1 <= h <= 2 * r + 2 and x in span(r) for r in lines)
        t0 = lambda k, x: black(2 * k, x) and black(2 * k + 1, x)
        t4 = lambda k, x: black(2 * k - 1, x) and black(2 * k, x)
        jmin = min(page) - 1; jmax = max(page) + 1
        keys = []; rows = []; first = None
        for j in range(jmin, jmax + 1):
            cells = []
            for x in range(24):
                assert not (t0(j, x) and not t4(j, x)), (p, j, x)
                if t4(j, x): cells.append((x, t0(j, x)))
            if not cells:
                assert first is None or j == jmax or not any(t4(jj, x) for jj in range(j, jmax + 1) for x in range(24)), (p, j)
                continue
            if first is None: first = j
            cols = [c[0] for c in cells]
            assert cols == list(range(cols[0], cols[-1] + 1)) and len(cols) <= 14, (p, j, cols)
            codes = []
            for x, st in cells:
                ab = sl(j - 1, x); bl = sl(j, x)
                k = bytes(4) + ab[4:] + bl + bytes([0])
                if k not in keys: keys.append(k)
                codes.append(CODE0 + keys.index(k))
            tg = [not c[1] for c in cells]                  # True: shows the real ground at f' = 0 (the foot of the block)
            ml = 0
            while ml < len(tg) and tg[ml]: ml += 1
            if ml == len(tg): mr = 0
            else:
                mr = 0
                while tg[len(tg) - 1 - mr]: mr += 1
            assert sum(tg) == ml + mr, (p, j, tg)
            rows.append((cols[0], len(cols), ml, mr, 1 if ml + mr else 0, 0, codes))
        assert len(keys) <= MAXCODES, (p, len(keys))
        # the sprites (16 x 16, one every 16 pixels): a black half that is not a tile cell in both phases.  One sprite carries up to
        # 4 strips (of 4 lines) that are within 16 lines of each other (the top and the foot of a block of one line).
        hs = sorted({h for r in lines for h in range(2 * r - 1, 2 * r + 3)})
        need = {}
        for x in range(24):
            need[x] = tuple(h for h in hs if black(h, x) and not (t0(h >> 1, x) and t4((h + 1) >> 1 if h & 1 else h >> 1, x)))
        spr = []; pats = []
        x = 0
        while x < 24:
            if not need[x]: x += 1; continue
            e = x
            while e + 1 < 24 and need[e + 1] == need[x]: e += 1
            c = x
            while c <= e:
                half = 0 if c + 1 <= e else 1
                left = list(need[x])
                while left:
                    g0 = left[0]
                    grp = [h for h in left if h < g0 + 4]
                    left = [h for h in left if h >= g0 + 4]
                    mask = 0
                    for h in grp: mask |= 1 << (h - g0)
                    if (mask, half) not in pats: pats.append((mask, half))
                    spr.append((g0, c * 8, pats.index((mask, half))))
                c += 1 if half else 2
            x = e + 1
        assert len(pats) <= NPATS, (p, len(pats))
        for line in range(0, 200):                          # sprites on a line (16 high); the plane has 2 and is far below
            cnt = sum(1 for g0, xp, pi in spr if 4 * g0 <= line <= 4 * g0 + 15)
            MAXLINE[0] = max(MAXLINE[0], cnt)
        MAXSPR[0] = max(MAXSPR[0], len(spr))

        body.append('cr_page%d:  db      %d' % (p + 1, len(keys)))
        body.append('            dw      cr_cells%d' % (p + 1))
        body.append('            dw      cr_spr%d' % (p + 1))
        for k in keys:
            body.append('            db      ' + ','.join('%d' % b for b in k))
        body.append('cr_cells%d: db      %d,%d' % (p + 1, first, len(rows)))
        for c0, n, ml, mr, mt, ci, codes in rows:
            body.append('            db      %d,%d,%d,%d,%d,%d,' % (c0, n, ml, mr, mt, ci) + ','.join('%d' % c for c in codes + [0] * (14 - n)))
        body.append('cr_spr%d:   db      %d' % (p + 1, len(spr)))
        for g0, xp, pi in spr:
            body.append('            db      %d,%d,%d' % (g0, xp, SPAT0 + 4 * (NPATS - len(pats) + pi)))
        body.append('            db      %d' % len(pats))
        for mask, half in pats:
            left = bytes(255 if mask >> (i >> 2) & 1 else 0 for i in range(16))
            body.append('            db      ' + ','.join('%d' % b for b in left + (bytes(16) if half else left)))
    for p, sig in enumerate(sigs):
        out.append('            db      %d' % sig)
        out.append('            dw      cr_page%d' % (p + 1))
    out.append('cr_tab_end:')
    return '\n'.join(out + body) + '\n', sigs

if __name__ == '__main__':
    import sys
    rom = open(sys.argv[1], 'rb').read()
    txt, sigs = make(rom)
    print(sigs, len(txt))

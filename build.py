"""Build the MSX2 smooth scroll version of Zanac: python build.py
Needs the original 32 KB ROM (zanac.rom next to this script, or env ZANAC_ROM) and sjasmplus (env SJASMPLUS, or sjasmplus.exe
next to this script, or the one on the PATH).  Output: build/zanac-msx2-smooth [ASCII16].rom (64 KB, ASCII16 mapper), the same
under its release name, and patch/<release name>.ips, the IPS patch that makes it from the original ROM."""
import os, sys, json, subprocess, shutil, hashlib
R = os.path.dirname(os.path.abspath(__file__))
rom = bytearray(open(os.environ.get('ZANAC_ROM', os.path.join(R, 'zanac.rom')), 'rb').read())
assert len(rom) == 32768, 'expected the 32 KB ROM'
original = bytes(rom)
if hashlib.sha1(rom).hexdigest() != '46e9ed7b7f6dfda8eee266476c9ebc4dd9d8fcc2':
    print('warning: not the ROM this was made for (SHA-1 46e9ed7b7f6dfda8eee266476c9ebc4dd9d8fcc2)')
POOLMAX = 112
RELEASE = 'Zanac A.I. Enhanced - Compile (1986)[Enhanced by The File-Hunter v0.80E].rom'
B = os.path.join(R, 'build'); os.makedirs(B, exist_ok=True)

# ---- per round: tile codes that may be redefined (status bar pairs and the cells of texts that stay put): not shown on the
# playfield and not used by the tile animation.  The status bar reads its own tiles from a copy, so its codes are free as well.
codes = json.load(open(os.path.join(R, 'data', 'tile_codes.json')))
anim = set(range(0x3A, 0x40)) | set(range(0xA7, 0xAB))
native = {ord(ch) for ch in '0123456789' 'GAMEOVRUNDBSP'}      # texts the game shows on the playfield: ROUND, GAME OVER, BONUS, PAUSE
lines = []
for r in range(0, 9):                                                   # round 0: the ending (title logo tiles, credits)
    c = codes[str(r)]
    used = set(c['playfield']) | {0x20, 0, 1, 2, 3} | anim
    used |= native if r else set(c['hud']) | set(range(0x30, 0x5B))
    free = [x for x in range(255, -1, -1) if x not in used]
    old = set(c['hud']) | set(range(0x30, 0x5B))
    plain = [x for x in free if x not in old]                          # codes that nothing at all shows
    bar = [x for x in free if x in old]                                # codes that only the status bar shows (it uses the copy)
    pool = (plain[:90] + bar + plain[90:])[:100]                       # status bar (76 at most seen) + a text (22)
    count = min(len(pool), int(os.environ.get('POOLTEST', POOLMAX)))        # POOLTEST: stress test with few status bar codes
    lines.append('            db      %d' % count)
    lines.append('            db      ' + ','.join(str(x) for x in pool + [0] * (POOLMAX - len(pool))))
open(os.path.join(R, 'src', 'pools.inc'), 'w').write('\n'.join(lines) + '\n')

asm = os.environ.get('SJASMPLUS') or (os.path.join(R, 'sjasmplus.exe') if os.path.exists(os.path.join(R, 'sjasmplus.exe')) else shutil.which('sjasmplus'))
assert asm, 'sjasmplus not found'
opts = ['-D%s=%s' % (n, os.environ[n]) for n in ('HUDROWS', 'NOLATERSND', 'NOLATERHUD') if os.environ.get(n)]      # options, see mx2.asm
r = subprocess.run([asm, '--nologo'] + opts + ['--raw=' + os.path.join(B, 'bank2.bin'), '--lst=' + os.path.join(B, 'mx2.lst'), '--sym=' + os.path.join(B, 'mx2.sym'), 'mx2.asm'],
                   cwd=os.path.join(R, 'src'), capture_output=True, text=True)
print((r.stdout + r.stderr).strip())
assert r.returncode == 0, 'assembly failed'
bank2 = open(os.path.join(B, 'bank2.bin'), 'rb').read()
assert len(bank2) == 0x4000, len(bank2)
# loaders and emulators that do not know this ROM guess its mapper from instructions that write bank registers; without a hint
# the 64 KB look like Konami SCC.  LD (77FFh),A, an address only ASCII16 code uses, in the unused end of bank 2:
assert bank2[-12:] == bytes([0xFF]) * 12, 'bank 2 is full'
bank2 = bank2[:-12] + bytes([0x32, 0xFF, 0x77]) * 4

# ---- mapper bank 3: the sound routine (8000h while it runs)
open(os.path.join(B, 'envptrs.bin'), 'wb').write(bytes(rom[0x527D - 0x4000:0x537D - 0x4000]))
r = subprocess.run([asm, '--nologo', '--raw=' + os.path.join(B, 'bank3.bin'), '--lst=' + os.path.join(B, 'snd.lst'), '--sym=' + os.path.join(B, 'snd.sym'), 'snd.asm'],
                   cwd=os.path.join(R, 'src'), capture_output=True, text=True)
print((r.stdout + r.stderr).strip())
assert r.returncode == 0, 'assembly failed'
bank3 = open(os.path.join(B, 'bank3.bin'), 'rb').read()
assert len(bank3) <= 0x4000, len(bank3)
# ... and the status bar update at 9000h (hud3.asm), with the symbols of mx2.asm that it uses
NEED = ('GENLEFT HUDBAR ROWLEFT HUDDIRTY HROW PCDIRTY QNR POSTPONE GLAST HUDN HUDC TIMERV HSAME PCT CELLS TMPROW CODEIDX KEYA CNT CHG KEEPING BLANK '
        'USED POOLN CURSOR TXR GADDR BUF B16 VDPC VDPD vsetr vsetw rd_block wr_block ringaddr hash unhash poolcode txt_leave '
        'GDELTA1 RING').split()
with open(os.path.join(B, 'hudsyms.inc'), 'w') as f:
    msym = {l.split(':')[0]: l.split('EQU')[1].strip() for l in open(os.path.join(B, 'mx2.sym')) if 'EQU' in l}
    for n in NEED:
        print('%-11s EQU     %s' % (n, msym[n]), file=f)
r = subprocess.run([asm, '--nologo'] + opts + ['--lst=' + os.path.join(B, 'hud3.lst'), '--sym=' + os.path.join(B, 'hud3.sym'), 'hud3.asm'],
                   cwd=os.path.join(R, 'src'), capture_output=True, text=True)
print((r.stdout + r.stderr).strip())
assert r.returncode == 0, 'assembly failed'
hud3 = open(os.path.join(B, 'hud3.bin'), 'rb').read()
assert len(bank3) <= 0x1000, 'the sound routine reaches 9000h'
bank3 = bank3 + bytes([0xFF]) * (0x1000 - len(bank3)) + hud3
# ... and at A000h the sound routine for a machine with a second PSG (snd.asm with PSG2)
r = subprocess.run([asm, '--nologo', '-DPSG2=1', '--raw=' + os.path.join(B, 'bank3b.bin'), '--lst=' + os.path.join(B, 'snd2.lst'),
                    '--sym=' + os.path.join(B, 'snd2.sym'), 'snd.asm'], cwd=os.path.join(R, 'src'), capture_output=True, text=True)
print((r.stdout + r.stderr).strip())
assert r.returncode == 0, 'assembly failed'
assert len(bank3) <= 0x2000, 'the status bar code reaches A000h'
bank3 = bank3 + bytes([0xFF]) * (0x2000 - len(bank3)) + open(os.path.join(B, 'bank3b.bin'), 'rb').read()
# ... and at B000h the debug screen (menu.asm), with the symbols of mx2.asm that it uses.  The logo on it is the one of the title
# screen: 5 rows of 32 tile numbers, taken from the original's layout (ROM address, first column, tiles)
logo = bytearray([0x20]) * 160
for n, (a, col, size) in enumerate(((0x4828, 8, 16), (0x483D, 10, 11), (0x484F, 9, 12), (0x4861, 8, 16), (0x4873, 7, 18))):
    logo[32 * n + col:32 * n + col + size] = rom[a - 0x4000:a - 0x4000 + size]
open(os.path.join(B, 'title_logo.bin'), 'wb').write(logo)
msym = {l.split(':')[0]: l.split('EQU')[1].strip() for l in open(os.path.join(B, 'mx2.sym')) if 'EQU' in l}
with open(os.path.join(B, 'menusyms.inc'), 'w') as f:
    for n in 'CPUHAS TURBOON PSG2HAS PSG2ON GOD PANAFAST CPUSPD MCUR MPREV MHOOK MREGS MBUF REGS2 PCHAIN gp_test snd_call.go pana_snd.go'.split():
        print('%-11s EQU     %s' % (n.replace('.', '_'), msym[n]), file=f)
r = subprocess.run([asm, '--nologo', '--lst=' + os.path.join(B, 'menu.lst'), '--sym=' + os.path.join(B, 'menu.sym'), 'menu.asm'],
                   cwd=os.path.join(R, 'src'), capture_output=True, text=True)
print((r.stdout + r.stderr).strip())
assert r.returncode == 0, 'assembly failed'
assert len(bank3) <= 0x3000, 'the second sound routine reaches B000h'
bank3 = bank3 + bytes([0xFF]) * (0x3000 - len(bank3)) + open(os.path.join(B, 'menu.bin'), 'rb').read()
assert len(bank3) <= 0x4000
bank3 += bytes([0xFF]) * (0x4000 - len(bank3))

# ---- patches of the original code
def patch(addr, old, new):
    o = addr - 0x4000
    assert bytes(rom[o:o + len(old)]) == old, 'unexpected bytes at %04X: %s' % (addr, rom[o:o + len(old)].hex())
    assert len(new) == len(old)
    rom[o:o + len(new)] = new
def h(s): return bytes.fromhex(s)
J = {n: 0xC000 + 3 * i for i, n in enumerate('start setwrt setrd filvrm wrtvrm ldirvm ldirmv anim isr scrollwr acc pass ground saty step load wipe'.split())}
def call(n): return bytes([0xCD, J[n] & 255, J[n] >> 8])
def jp(n): return bytes([0xC3, J[n] & 255, J[n] >> 8])

patch(0x4004, rom[4:12], h('3E02 320070 C30080'.replace(' ', '')))      # stub in the unused header words: bank 2 -> page 2, run it
patch(0x4028, h('CD3F51'), h('CD0440'))                                  # after the slot setup: load our code (it ends in JP 513F)
BIOS = {'setwrt': 0x53, 'setrd': 0x50, 'filvrm': 0x56, 'wrtvrm': 0x4D, 'ldirvm': 0x5C, 'ldirmv': 0x59, 'anim': 0x53, 'load': 0x53}
SITES = {'setwrt': (0x4197, 0x49B9, 0x4B84, 0x4C5C, 0x5BBE, 0x5C28, 0x759A, 0x75B1, 0x87FC, 0x8911, 0x8C42, 0x9276, 0xBFE3),
         'load': (0x5CD4,), 'anim': (0x970D,), 'filvrm': (0x4298, 0x4AC3), 'wrtvrm': (0x42A0,), 'ldirmv': (0x4DCE, 0x9230),
         'ldirvm': (0x4DE6, 0x4DF4, 0x4E05, 0x8747, 0x9210), 'setrd': (0x9B0A,)}
for n, sites in SITES.items():
    for a in sites:
        patch(a, bytes([0xCD, BIOS[n], 0]), call(n))
patch(0x43EA, h('21803BCD5300'), jp('isr') + h('000000'))                # interrupt: scroll registers and sprites, goes on at 444A
patch(0x9A79, h('DD2100E7'), jp('scrollwr') + h('00'))
patch(0x94B8, h('DD7711'), call('acc'))
patch(0x445F, h('2100E0'), call('pass'))
for a in (0x8A61, 0x8F2C, 0x8F46):
    patch(a, h('3A00E7'), call('ground'))
patch(0x97FC, h('DD7114'), call('step'))
patch(0x4177, h('2100E7'), call('wipe'))
# the ending: the credits roll with the ground (see mx2.asm)
sym = {l.split(':')[0]: int(l.split('EQU')[1], 16) for l in open(os.path.join(B, 'mx2.sym')) if 'EQU' in l}
def callsym(n): return bytes([0xCD, sym[n] & 255, sym[n] >> 8])
patch(0x46DD, h('CDCE4A'), callsym('roll_init'))                         # the credits start: load the code
patch(0x46ED, h('FD2185E1'), h('FD21') + (sym['SMASK'] + 5).to_bytes(2, 'little'))      # the masks of a group: not on the screen
patch(0x4727, h('CD5300'), callsym('roll_setwrt'))                       # ... and its text: into the old name table
patch(0x475C, h('CDA846'), callsym('roll_wait'))                         # the wait after a group: roll it in
# title screen: the four lines move from column 3 to column 0, a fifth one (32 characters) goes under them and the logo one row down
for a, old, new in ((0x5AC8, 0x39E3, 0x39E0), (0x5AE7, 0x3A03, 0x3A00), (0x5B02, 0x3A23, 0x3A20), (0x5B23, 0x3A43, 0x3A40),
                    (0x5B44, 0x3A8E, 0x3AAE), (0x5B4E, 0x3AAE, 0x3ACE)):
    patch(a, bytes([0x21, old & 255, old >> 8]), bytes([0x21, new & 255, new >> 8]))
patch(0x5B47, h('CD285C'), callsym('title_line'))
# the sound routine: ours, in mapper bank 3; the original note reader's way back into the original ("end of the tune"): a RET
snd = sym['snd_call' if os.environ.get('NOLATERSND') else 'isr_snd']     # isr_snd: the call made later in the frame
patch(0x444D, h('CD7B4E'), bytes([0xCD, snd & 255, snd >> 8]))
# the end of the game's work of a tick, before its frame wait: what the interrupt has put off (mx2.asm, "later in the frame")
patch(0x9396, h('CD0643'), callsym('wait_hook'))
patch(0x4F9B, h('C3CD4E'), h('C90000'))
# the countdown that is written every tick while the scroll stands still
timer = sym['timer_setwrt']
patch(0x907D, h('CD5300'), bytes([0xCD, timer & 255, timer >> 8]))
# the loop over the entities: our version of its first part, which writes that register only when needed
loop = sym['ent_loop']
patch(0x446B, h('CDF842'), bytes([0xC3, loop & 255, loop >> 8]))
# "vertical blank interrupt on": directly instead of through the BIOS
ei = sym['vdp_ei']
patch(0x42F8, h('C5ED4B'), bytes([0xC3, ei & 255, ei >> 8]))

# the debug screen: ESC on the title screen (the two places where the title reads the buttons)
for a in (0x5A4A, 0x5AC2):
    patch(a, h('CDBC46'), callsym('title_key'))
# one life less: through h_lives (unlimited lives)
patch(0x4651, h('3A0AE13D'), callsym('h_lives') + h('00'))

# ---- the object routines (obj.asm): code in places of the original that nothing uses any more, and its callers
with open(os.path.join(B, 'objsyms.inc'), 'w') as f:
    print('SATGATE     EQU     #%04X' % sym['h_saty.gate'], file=f)
    print('GPTEST      EQU     #%04X' % sym['gp_test'], file=f)
r = subprocess.run([asm, '--nologo', '--lst=' + os.path.join(B, 'obj.lst'), '--sym=' + os.path.join(B, 'obj.sym'), 'obj.asm'],
                   cwd=os.path.join(R, 'src'), capture_output=True, text=True)
print((r.stdout + r.stderr).strip())
assert r.returncode == 0, 'assembly failed'
obj = {l.split(':')[0]: int(l.split('EQU')[1], 16) for l in open(os.path.join(B, 'obj.sym')) if 'EQU' in l}
# (start, end of the room, first bytes of what is there now)
for start, end, old in ((0x43F0, 0x444A, '3A1FE1'), (0x44D4, 0x453E, '3A4EE1'), (0x48DE, 0x4912, 'DD6601'),
                        (0x4E7B, 0x4F4A, '2100E2'), (0x5099, 0x513F, 'DD7E02'), (0x9A7D, 0x9AE4, 'DDCB00')):
    blk = open(os.path.join(B, 'obj_%04X.bin' % start), 'rb').read()
    assert len(blk) <= end - start, 'block %04X too long' % start
    assert rom[start - 0x4000:].startswith(h(old)), 'unexpected bytes at %04X: %s' % (start, rom[start - 0x4000:][:4].hex())
    rom[start - 0x4000:start - 0x4000 + len(blk)] = blk
def word(a): return bytes([a & 255, a >> 8])
patch(0x4898, h('DDCB0C'), h('C3') + word(obj['upd']))                      # move, animate and draw
patch(0x48B8, h('2A22E1'), h('C3') + word(obj['draw']))                     # draw only
for a, old, new in ((0x44A9, 0x44D4, 'g_chain'), (0x44B3, 0x44EA, 'p_chain'), (0x44BD, 0x44D4, 'g_chain'),
                    (0x44C3, 0x44F9, 's_chain'), (0x44CD, 0x44F9, 's_chain')):   # the collision tests
    patch(a, h('CD') + word(old), h('CD') + word(obj[new]))

def ips(old, new):
    """The IPS patch that turns old into new.  new may be longer: every byte beyond old is written, so the length comes out
    right.  A record: offset (3 bytes), size (2), the bytes; size 0: a length (2) and the one byte that is repeated."""
    def record(at, size, data): return at.to_bytes(3, 'big') + size.to_bytes(2, 'big') + data
    def differs(i): return i >= len(old) or old[i] != new[i]
    assert len(old) <= len(new) <= 0x10000                  # (no offset can look like the end mark "EOF", 454F46h)
    out, i = bytearray(b'PATCH'), 0
    while i < len(new):
        if not differs(i):
            i += 1
            continue
        j = i
        while j < len(new) and differs(j) and j - i < 0xFFFF:
            j += 1
        while i < j:                                        # i..j differs: long runs of one value as repeat records
            k = i
            while k < j and new[k] == new[i]:
                k += 1
            if k - i >= 9:
                out += record(i, 0, (k - i).to_bytes(2, 'big') + new[i:i + 1])
            else:
                k = i
                while k < j and not (k + 9 <= j and new[k:k + 9] == new[k:k + 1] * 9):
                    k += 1
                out += record(i, k - i, new[i:k])
            i = k
    return bytes(out + b'EOF')

out = bytes(rom) + bank2 + bank3
name = os.path.join(B, ('stress-' if os.environ.get('POOLTEST') else '') + ('opt-' if opts else '') + 'zanac-msx2-smooth [ASCII16].rom')
open(name, 'wb').write(out)
print('wrote', name, len(out), 'bytes, sha1', hashlib.sha1(out).hexdigest())
if not opts and not os.environ.get('POOLTEST'):                               # the same ROM under the name it is handed out with
    open(os.path.join(B, RELEASE), 'wb').write(out)
    print('wrote', RELEASE)
    P = os.path.join(R, 'patch'); os.makedirs(P, exist_ok=True)
    patchfile = ips(original, out)
    name = os.path.splitext(RELEASE)[0] + '.ips'
    open(os.path.join(P, name), 'wb').write(patchfile)
    print('wrote patch/' + name, len(patchfile), 'bytes, sha1', hashlib.sha1(patchfile).hexdigest())

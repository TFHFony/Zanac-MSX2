; ============================================================================
; Zanac (MSX1, 32 KB) -> MSX2 smooth vertical scroll.  This is the code of mapper bank 2: it is copied to RAM C000h at start-up
; (C000h-DFFFh is not used by the game).  build.py patches the original ROM (banks 0 and 1) to call the jump table below.
;
; Display (V9938, still SCREEN 2 with sprite mode 1):
;  * "pass" mode (title and other screens): the original VRAM layout, nothing changes.
;  * "ring" mode (from the first scroll write of the game): SCREEN 4 (same tables as SCREEN 2, sprite mode 2: 8 sprites per
;    line), two sprite tables used in turn (colour table 4C00h / attributes 4E00h and 5000h / 5200h).  Name table of 32 rows at
;    4800h, scrolled with R#23.  Playfield columns
;    0-23 of ring row t = (spos + screen row) & 31.  The status bar (columns 24-31) must not move: there are 8 copies of the
;    pattern/colour tables (one per fine scroll value, R#3/R#4/R#10 select it) and the status bar uses "pair codes" whose pattern in
;    copy f is the bottom f lines of the status bar cell above followed by the top 8-f lines of the cell itself.
;    All three screen thirds use the same tile bank (R#3/R#4 masks), the game keeps its three banks identical anyway.
;  * The game keeps writing its status bar to the old name table at 3800h (never shown in ring mode); we read it from there.
; The game logic is not changed, except that the scroll accumulator is set to FFh when a stopped scroll has been drawn out.
;  * ROUND n and GAME OVER stay put while the map scrolls per pixel under them: each of their screen cells covers two ring cells,
;    which get codes borrowed from the status bar pool; table set f of such a code holds map and text mixed for fine scroll f.
; ============================================================================
VDPD        EQU     #98
VDPC        EQU     #99
CHPUT       EQU     #00A2
INITXT      EQU     #006C
BIOS_SETRD  EQU     #0050
BIOS_SETWRT EQU     #0053
BIOS_FILVRM EQU     #0056
BIOS_LDIRMV EQU     #0059
BIOS_LDIRVM EQU     #005C

RING        EQU     #0800               ; ring name table: R#14 = 1, address 0800h (VRAM 4800h)
POOLMAX     EQU     112
BLANK       EQU     #20

; ---- variables (RAM)
MODE        EQU     #D000               ; 0 = pass, 1 = ring
SPOS        EQU     #D001               ; ring row of screen row 0 (after the last scroll write)
PEND        EQU     #D002               ; scroll steps of the map, not yet drawn
STEPS       EQU     #D003               ; steps drawn by this interrupt
GLAST       EQU     #D004               ; ring row where status bar row 0 is drawn (FFh = not drawn)
OFF         EQU     #D005               ; R#23 of this frame (also added to the sprite Y)
DP          EQU     #D006               ; display phase 0..8: the picture is 8 - DP lines behind the game's tile rows
HUDDIRTY    EQU     #D007
FLUSHED     EQU     #D008
NPAIR       EQU     #D009               ; pool codes in use
RSW         EQU     #D03A               ; swap.asm: 1 = work is due (the tiles of a round change)
SWAP        EQU     #B800               ; swap.asm in mapper bank 3
HOLD        EQU     #D02F               ; 1 = picture held aligned (wipe, text on the playfield), until a map step without text
SBUF        EQU     #D030               ; sprite table on the screen (ring mode): 0..3, 0/1 normal order, 2/3 reversed
TGT         EQU     #D09E               ; the table that this interrupt writes
TNEXT       EQU     #D09C               ; 2: which of its two tables each order wrote last
REV         EQU     #D031               ; 1 = sprites uploaded in reverse order this frame
SAFECNT     EQU     #D032               ; frames until the next safety refresh row
GENLEFT     EQU     #D033               ; new status bar tiles that may still be made in this interrupt
POSTPONE    EQU     #D034               ; the pair row being built needs a tile that has to wait
GANY        EQU     #D035               ; the current entity pass has seen a ground bound entity
HUDBAR      EQU     #D036               ; the status bar was redrawn at new ring rows in this interrupt
ROWLEFT     EQU     #D037               ; status bar rows that may still be built in this interrupt
DPN         EQU     #D038               ; display phase of a tick with a map step
DPWAIT      EQU     #D039               ; 1 = DPN counts from the interrupt that draws that step
KEEPING     EQU     #D0A4               ; pair_row: unchanged cells hold on to their tiles
CHG         EQU     #D0A3               ; pair_row: the cells that need a tile
CELLS       EQU     #D0B0               ; 16: pair_row: upper and own cells of the row
REGS2       EQU     #D1C8               ; 11: registers 0..10 of the second PSG (sound effects)
CPUSPD      EQU     #D1D3               ; Panasonic: the speed the main loop runs at (port 41h)
CPUHAS      EQU     #D1D4               ; faster processor: 0 none, 1 turbo R, 2 Panasonic 5.37 MHz
TURBOON     EQU     #D1D5               ; 1 = in use
PSG2HAS     EQU     #D1D6               ; 1 = there is a second PSG
PSG2ON      EQU     #D1D7               ; 1 = the sound effects go to it
GOD         EQU     #D1D8               ; invincibility: 0 no, 1 invisible, 2 unlimited lives
PANAFAST    EQU     #D1D9               ; Panasonic: what port 41h gets for the main loop (0 = 5.37 MHz)
FADE        EQU     #D1EC               ; 4 bytes: the fade before the end credits (fadehooks.asm, fade_isr in swap.asm)
STAYQ       EQU     #490A               ; fadehooks.asm (a place of the original in page 1): Z = this stream change stays as it is
KEEPALC     EQU     #D1F0               ; word, a ROM address: high byte not 0 = this round change is ours, the ALC is kept
STARTLV     EQU     #D1EB               ; debug screen: the round a new game starts in, 0 = not chosen (round 1)
MCUR        EQU     #D1DA               ; debug screen: the line of the arrow
MPREV       EQU     #D1DB               ; debug screen: the keys of the frame before
ESCST       EQU     #D1DC               ; title screen: the state of ESC (title_key)
OWEDS       EQU     #D1DD               ; 1 = this frame's sound call has not been made yet
OWEDH       EQU     #D1DE               ; 1 = this frame's status bar update has not been made yet
MHOOK       EQU     #D1DF               ; word, debug screen: what FD9Bh held
MREGS       EQU     #D1E1               ; word, debug screen: registers the next interrupt sets, 0 = none
WIPEBLANK   EQU     #D1E3               ; 1 = the rows drawn into the ring are black (ring mode made before a screen is wiped in)
LATERMUSIC  EQU     #D1E4               ; 1 = the stage music of the new round still has to start
LSTATE      EQU     #D1E5               ; the logo page of the ending: 0 slowing down, 1 at rest, 2 speeding up
CELOGO      EQU     #D1E6               ; 1 = the logo page cells are in the ring (draw_row must leave those rows)
CELOGG      EQU     #D1E7               ; ring row of screen row 0 when they were drawn
LCNT        EQU     #D1E8               ; ticks until the next step of the slowing down
CEACT       EQU     #D4F0               ; the credits pages: 1 = the page engine runs (cr_ in bank 2)
CEON        EQU     #D4F1               ; 1 = the cells of the page are in the ring
CEV         EQU     #D4F2               ; 1 = table sets CEPA and CEPA xor 4 hold the page's tiles
CEPA        EQU     #D4F3               ; R#23 mod 8 of the sets that were made
CEREQ       EQU     #D4F4               ; R#23 mod 8 of the last frame, while the sets are not valid
CEBI        EQU     #D4F5               ; tiles of the page made so far
CEN         EQU     #D4F6               ; tiles in the page
CEST        EQU     #D4F7               ; 1 = the page is shown, 2 = the gap after it, 4 = a page we do not know
CETIM       EQU     #D4F8               ; word: ticks shown / gap
CEPTR       EQU     #D4FA               ; word: the page in bank 2
CECEL       EQU     #D4FC               ; word: its table of cells
CEBLD       EQU     #D4FE               ; 1 = the sets are being made
CESPP       EQU     #D1E9               ; word: the sprites of the page in bank 2 (cr_spr)
CEFP        EQU     #D4DF               ; f' of the set being built (0 or 4)
CEFL        EQU     #D4DE               ; flags of the code being built (bit 0: ground above, bit 1: ground below)
ROWLEN      EQU     20                  ; a row of the cells table: first column, cells, mixed cells left, right, type, composite no., 14 codes
EBLK        EQU     #D4DC               ; 1 = the display stays blank at the start of the ending until the credits run
EBCT        EQU     #D4DD               ; frames of it
ETC         EQU     #D4EF               ; ENDTEST build: frames in round 8
CES         EQU     #D4FF               ; scratch: the table set being written
MBUF        EQU     #D700               ; debug screen: one tile
MENU        EQU     #B000               ; menu.asm in mapper bank 3
PCHAIN      EQU     #9A7D               ; the player test of obj.asm
TIMERV      EQU     #D0A0               ; the countdown in the status bar as last written (BCD), FFh = write it as news
TIMERN      EQU     #D0A1               ; writes of that value that still count as news
CSHAD       EQU     #D200               ; 4 x 32: colour of every slot in the four sprite colour tables (4C00h + 400h * table)
CURSOR      EQU     #D02E               ; pool index tried last for a new tile
POOLN       EQU     #D00A
POOLPTR     EQU     #D00B               ; word: list of pool codes
ROUND       EQU     #D00D
ANIMN       EQU     #D00E               ; queued tile animation writes
ROWNR       EQU     #D00F
ROWDST      EQU     #D010               ; word
ROWSRC      EQU     #D012               ; word
GADDR       EQU     #D014               ; word
QNR         EQU     #D016
SEGSW       EQU     #D017               ; screen row at which the map ring wraps to E800h
ANIMQ       EQU     #D018               ; 4 x (address word, length byte)
LATPTR      EQU     #D024               ; word: map ring pointer of the last scroll write
LATSPOS     EQU     #D026               ; ring row of screen row 0 at that write
SAFEROW     EQU     #D027               ; next row of the slow safety refresh
GDELTA1     EQU     #D029               ; 1 = the status bar moved by exactly one ring row
DRAWNR      EQU     #D02A               ; row that draw_row is drawing
HSAME       EQU     #D0C0               ; 25: pair row equals the row above (need not be rewritten after a move by one)
TOUCH       EQU     #D380               ; 24: the game wrote into this playfield row since the last scroll write
PMASK       EQU     #D3C0               ; 24: the row was masked in the last scroll write
REDO        EQU     #D3A0               ; 24: rows to draw in this scroll write
HROW        EQU     #D3E0               ; 24: status bar rows written by the game
STEPCNT     EQU     #D02C               ; map steps counted since start (modulo 256)
SATSTEP     EQU     #D02D               ; STEPCNT when the entities of the current sprite table were processed
SATF        EQU     #D0E0               ; 32: FFh = this sprite table entry moves with the ground
FLAGS       EQU     #D040               ; 32: entity slot moves with the ground (set every tick)
PCDIRTY     EQU     #D060               ; 25
B16         EQU     #D080               ; 16
HUDC        EQU     #D100               ; 192: status bar codes as drawn
HUDN        EQU     #D1C0               ; 8: a status bar row read from 3800h
PCT         EQU     #D280               ; 25 x 8: pair codes of the status bar ring rows
KEYA        EQU     #D400               ; pair cache: upper cell code per pool index
KEYC        EQU     #D500               ; pair cache: own cell code per pool index
HTAB        EQU     #D600               ; hash table: pool index + 1
BUF         EQU     #D700               ; 256
CNT         EQU     #DE00               ; POOLMAX: status bar cells (shown or being built) that use the pool index
USED        EQU     #DE70               ; POOLMAX: the pool index is in the hash table
TMPROW      EQU     #DEE0               ; 8: the pair row being built
CODEIDX     EQU     #DF00               ; 256: tile code -> pool index, FFh = not a pool code
SAVEV       EQU     #0800               ; VRAM 8800h (R#14 = 2): original pattern + colour of the pool codes, POOLMAX x 16
; ---- the text that stays put
TXR         EQU     #D470               ; its screen row (10 = ROUND n, 12 = GAME OVER), FFh = none
TXQ         EQU     #D471               ; ring row of its upper line of cells, FFh = not on the screen yet
TXV         EQU     #D472               ; bit f: table set f of the borrowed codes is right for TXQ
TXC         EQU     #D473               ; first column
TXW         EQU     #D474               ; width
TXINIT      EQU     #D475               ; bit f: the text parts of table set f are in place
TXDIRTY     EQU     #D476               ; the map under the text may have changed
TXANIM      EQU     #D477               ; animated tiles lie under the text
TXM0        EQU     #D478               ; word: cache of the map tiles of ring row TXQ
TXM1        EQU     #D47A               ; word: ... of TXQ + 1
TXMN        EQU     #D47C               ; word: ... read ahead for the next ring row
TXBUD       EQU     #D47E               ; tiles that txt_load may still read from VRAM
TXCHG       EQU     #D47F               ; txt_load read a tile
TXIDX       EQU     #D480               ; 22: borrowed pool indices (11 upper cells, 11 lower)
TCODE       EQU     #D498               ; 22: their tile codes
TADR        EQU     #D4B0               ; 22 words: VRAM write address of their patterns within a table set
TXSTR       EQU     #D4E0               ; 11: the text
TXAD        EQU     #D4EB               ; an animation step changed tiles that may lie under the text
TXF         EQU     #D4EC               ; table set being written
TXBIT       EQU     #D4ED               ; 1 << TXF
TXPAUSE     EQU     #D4EE               ; the game is paused during a text: leave the text to the game
SCACHE      EQU     #F000               ; 11 x 16: pattern and colour of the text tiles (RAM the game does not use)
MSIZE       EQU     187                 ; a cache of map tiles: 11 x 16 bytes, then the 11 codes they belong to
MCACHE      EQU     #EB00               ; 3 caches, up to ED32h: between the map ring (E800h-EA68h) and the stack (below F000h)
CODE2       EQU     #D800               ; second block of code, up to DE00h
TITLE       EQU     #F140               ; code and text for the title screen, up to F200h (RAM the game does not use)
HUD3        EQU     #9000               ; hud_update in mapper bank 3 (hud3.asm)
HUDMV       EQU     #9003               ; ... and the drawing of a moved status bar
CODE3       EQU     #ED40               ; third block of code, up to EF00h: above the text cache, well below the stack
SPG         EQU     #D09A               ; added to the Y of ground bound sprites in this interrupt
SPEND       EQU     #D09B               ; the Y value that ends the sprite table in this screen mode
; ---- the ending: the credits roll with the ground
SMASK       EQU     #D348               ; 48: first column and end column of each row of the group on the old name table
RSTATE      EQU     #D090               ; 0 = waiting for a group, 1 = its rows go into the map, 2 = in, 3 = the ground rests
RJ          EQU     #D091               ; row of the group that goes into the map next (bottom first)
RAFTER      EQU     #D092               ; map rows scrolled since the group is in
RSPEED      EQU     #D093               ; scroll speed now (the game's E710h)
RTARGET     EQU     #D094               ; ... and where it goes, by one per tick
RLOGO       EQU     #D095               ; 4 = the group with the logo, that comes to rest
RHOLD       EQU     #D096               ; word: ticks the ground still rests
RN          EQU     #D098               ; cells of the row that is copied
ROLLSPEED   EQU     #80                 ; 4 pixels per frame: the speed of the original ending
LOGOROWS    EQU     4                   ; rows the logo goes on after it is in, before it slows down
LOGOHOLD    EQU     900                 ; ticks of rest at the logo page

            ORG     #8000
; ---- entered from the stub at 4004h with bank 2 in page 2
loader:     di
            ld      hl,payload
            ld      de,#C000
            ld      bc,payload_end - payload
            ldir
            ld      hl,payload2
            ld      de,CODE2
            ld      bc,payload2_end - payload2
            ldir
            ld      hl,payload3
            ld      de,TITLE
            ld      bc,payload3_end - payload3
            ldir
            ld      hl,payload4
            ld      de,CODE3
            ld      bc,payload4_end - payload4
            ldir
            jp      start

; shown from the ROM bank (it is still in page 2 then; not part of the code that goes to RAM)
msg_msx2:   db      "ZANAC SMOOTH: MSX2 REQUIRED",0
msg_vram:   db      "ZANAC SMOOTH: 128KB VRAM REQUIRED",0

payload:
            DISP    #C000
; ---- jump table (fixed addresses used by the patches, see build.py)
            jp      start               ; C000
            jp      v_setwrt            ; C003
            jp      v_setrd             ; C006
            jp      v_filvrm            ; C009
            jp      v_wrtvrm            ; C00C
            jp      v_ldirvm            ; C00F
            jp      v_ldirmv            ; C012
            jp      v_anim              ; C015
            jp      v_isr               ; C018
            jp      v_scrollwr          ; C01B
            jp      h_acc               ; C01E
            jp      h_pass              ; C021
            jp      h_ground            ; C024
            jp      h_saty              ; C027
            jp      h_step              ; C02A
            jp      v_load              ; C02D
            jp      h_wipe              ; C030

; ============================================================================ start-up
start:      di
            ld      a,(#002D)           ; MSX version
            or      a
            ld      hl,msg_msx2
            jr      z,.msg
            ld      a,(#FAFC)           ; bits 2-1: VRAM size, 2 = 128 KB
            and     6
            cp      4
            ld      hl,msg_vram
            jr      c,.msg
            ld      a,1
            ld      (#7000),a           ; the original second half back into page 2
            ld      hl,#D000
            ld      de,#D001
            ld      bc,#00FF
            ld      (hl),0
            ldir
            ld      a,8
            ld      (DP),a
            ld      a,#FF
            ld      (TXR),a
            ld      (TXQ),a
            inc     a
            ld      (TXPAUSE),a
            ld      (#E11F),a           ; the game's sprite byte count: not set yet when the first interrupt comes, and a
            ld      (WIPEBLANK),a       ; (RAM is not empty at power on)
            ld      (LATERMUSIC),a
            ld      (FADE),a
            ld      (KEEPALC + 1),a
            ld      (CELOGO),a
            ld      (LSTATE),a
            ld      (CEACT),a
            ld      (EBLK),a
            ld      (CEON),a
            ld      (CESPP),a
            ld      (CESPP + 1),a
            IFDEF   ENDTEST
            ld      (ETC),a
            ENDIF
            call    psg2_init           ; count that is no multiple of 4 would keep sat_up going for ever (turbo R).
            call    cpu_init
            jp      #513F
                                        ; 513Fh is the instruction that the patch replaced (returns to 402Bh, which
                                        ; clears E000h-E7FFh)
.msg:       ld      a,#C9               ; the game's interrupt hook off again
            ld      (#FD9A),a
            push    hl
            call    INITXT
            pop     hl
.m1:        ld      a,(hl)
            or      a
            jr      z,.m2
            call    CHPUT
            inc     hl
            jr      .m1
.m2:        ei
.m3:        halt
            jr      .m3

; ============================================================================ extra hardware (start-up, interrupts off)
; A second PSG at ports 10h-12h gets the sound effects: the routine in bank 3 at A000h (snd.asm, PSG2) instead of the one at
; 8000h.  A turbo R runs the game on its R800.  A Panasonic MSX2+ with 5.37 MHz runs the main loop fast and the interrupt, and
; our fast video memory routines in the main loop, at 3.58 MHz: they are at the limit of what the video chip takes.  On any
; other machine nothing is changed.
psg2_init:  ld      hl,CPUHAS           ; the switches of the debug screen: nothing found, everything normal
            ld      b,11
            xor     a
.z:         ld      (hl),a
            inc     hl
            djnz    .z
            ld      (STARTLV),a
            out     (#A0),a
            ld      a,#33               ; a mark in register 0 of the machine's own PSG
            out     (#A1),a
            ld      a,#55
            call    .try
            jr      nz,.x
            ld      a,#AA
            call    .try
            jr      nz,.x
            xor     a
            out     (#A0),a
            in      a,(#A2)
            cp      #33                 ; changed: the same chip answers at both addresses
            jr      nz,.x
            ld      a,7                 ; silent: tone and noise off, both I/O ports inputs, volumes 0
            out     (#10),a
            ld      a,#3F
            out     (#11),a
            ld      b,8
.v:         ld      a,b
            out     (#10),a
            xor     a
            out     (#11),a
            inc     b
            ld      a,b
            cp      11
            jr      c,.v
            ld      hl,REGS2
            ld      de,REGS2 + 1
            ld      bc,10
            ld      (hl),0
            ldir
            ld      a,1
            ld      (PSG2HAS),a
            ld      (PSG2ON),a
            ld      hl,#A000
            ld      (snd_call.go + 1),hl
            ld      (pana_snd.go + 1),hl
.x:         xor     a
            out     (#A0),a
            out     (#A1),a
            ret
; register 0 of the second PSG := A and read back: Z = it holds it
.try:       ld      b,a
            xor     a
            out     (#10),a
            ld      a,b
            out     (#11),a
            in      a,(#12)
            cp      b
            ret

cpu_init:   xor     a
            ld      (CPUSPD),a
            ld      a,(#002D)           ; MSX version, 3 = turbo R
            cp      3
            jr      c,.pana
            ld      a,1
            ld      (CPUHAS),a
            ld      (TURBOON),a
            ld      hl,#FD9A            ; the BIOS routine switches interrupts on: the game's interrupt hook waits
            ld      a,(hl)
            push    af
            ld      (hl),#C9
            ld      a,#81               ; CHGCPU: R800, ROM mode, lamp on
            call    #0180
            di
            pop     af
            ld      (#FD9A),a
            ret
.pana:      ld      a,8                 ; switched I/O of maker 8 (Panasonic)
            out     (#40),a
            in      a,(#40)
            cpl
            cp      8
            ret     nz
            in      a,(#41)
            bit     2,a                 ; 0 = this machine has the 5.37 MHz mode
            ret     nz
            ld      a,1
            ld      (TURBOON),a
            inc     a
            ld      (CPUHAS),a
            ld      hl,pana_isr         ; the interrupt through our entry and exit at 3.58 MHz
            ld      (#C018 + 1),hl
            ld      a,#C3
            ld      (snd_call),a
            ld      hl,pana_snd
            ld      (snd_call + 1),hl
            ld      hl,pana_exit        ; the main loop's calls into fast video memory routines
            ld      (v_filvrm.re + 1),hl
            ld      (v_load.re + 1),hl
            ld      hl,pana_pause
            ld      (v_ldirmv.tp + 1),hl
            ld      hl,pana_check
            ld      (txt_write.tc + 1),hl
            xor     a
            out     (#41),a             ; fast from here on
            ret
; ---- Panasonic: port 41h bit 0: 1 = 3.58 MHz, 0 = 5.37 MHz.  CPUSPD = what the main loop wants.
pana_isr:   push    af
            ld      a,8
            out     (#40),a
            ld      a,1
            out     (#41),a
            pop     af
            jp      v_isr
pana_snd:   di
            ld      a,3
            ld      (#7000),a
.go:        call    #8000
            ld      a,1
            ld      (#7000),a
            ld      a,(CPUSPD)
            out     (#41),a
            ei
            ret
pana_exit:  call    pana_slow
            call    ring_exit
            jr      pana_fast
pana_pause: call    pana_slow
            call    txt_pause
            jr      pana_fast
pana_check: call    pana_slow
            call    txt_check
pana_fast:  push    af
            ld      a,(PANAFAST)
            jr      pana_set
pana_slow:  push    af
            ld      a,1
pana_set:   ld      (CPUSPD),a
            out     (#41),a
            pop     af
            ret

; ============================================================================ the debug screen (menu.asm, bank 3) and its switches
; 5A4Ah, 5AC2h  CALL 46BCh : the title screen reads the buttons (carry = start the game).  ESC opens the debug screen when it
; is let go: held together with the button it still means what it means in the game, go on from the round reached (424Ch).
; ESCST: 0 = wait until ESC is up (after a game: ESC also leaves the end credits), 1 = up, 2 = pressed
title_key:  call    #46BC
            jr      nc,.stay
            push    af
            xor     a
            ld      (ESCST),a
            pop     af
            ret
.stay:      push    bc
            ld      a,7
            call    #0141               ; SNSMAT: keyboard row 7, bit 2 = ESC (0 = down)
            pop     bc
            and     4
            ld      a,(ESCST)
            jr      nz,.up
            or      a
            ret     z                   ; (down since before the title screen)
            ld      a,2
            ld      (ESCST),a
            or      a
            ret
.up:        cp      2
            call    z,menu_open
            ld      a,1
            ld      (ESCST),a
            or      a                   ; no carry: stay on the title screen
            ret
; all registers kept; interrupts off while the screen is open (page 2 then holds bank 3, the game's interrupt needs bank 1)
menu_open:  push    af
            push    bc
            push    de
            push    hl
            push    ix
            push    iy
            ex      af,af'
            push    af
            ex      af,af'
            exx
            push    bc
            push    de
            push    hl
            exx
            di
            ld      a,(#FD9A)           ; the game's interrupt hook off (an interrupt in a CPU switch ends in the BIOS)
            push    af
            ld      a,#C9
            ld      (#FD9A),a
            ld      a,3
            ld      (#7000),a
            call    MENU
            di
            ld      a,1
            ld      (#7000),a
            pop     af
            ld      (#FD9A),a
            exx
            pop     hl
            pop     de
            pop     bc
            exx
            ex      af,af'
            pop     af
            ex      af,af'
            pop     iy
            pop     ix
            pop     hl
            pop     de
            pop     bc
            pop     af
            ei
            ret
; 4651h  LD A,(E10Ah) : DEC A : the ship is gone, one life less (NZ = play on).  With unlimited lives the count stays.
h_lives:    ld      a,(GOD)
            dec     a
            dec     a
            jr      z,.keep
            ld      a,(#E10A)
            dec     a
            ret
.keep:      ld      a,(#E10A)
            inc     a
            dec     a
            ret
; the player's part of the collision tests of the objects (obj.asm, g_chain): the test itself, or with "invisible" (menu.asm
; writes these 5 bytes) "the player is not there".  Bonus items have their own test and are still picked up.
gp_test:    jp      PCHAIN
            nop
            nop

; ============================================================================ later in the frame
; A frame is skipped when the game does not reach its scroll step in it.  Two things the interrupt did before the game could
; go on are put off: the sound routine (about 1.1 ms) and the status bar update (up to a few ms).  The interrupt notes that
; they are owed; the game does them when its work of the tick is done, just before it waits for the next frame (9396h).  If a
; tick is not done by the next interrupt, that interrupt does them first.  So each is still done exactly once per frame, only
; later in it.  (Build with NOLATERSND=1 or NOLATERHUD=1 to leave one of them in the interrupt.)
; 444Dh  the end of the interrupt, instead of snd_call.  Outside the game (MODE 0: title and other screens) as before.
isr_snd:    ld      a,(MODE)
            or      a
            jr      z,.now
            ld      a,(OWEDS)           ; the last frame's: not done by the game
            or      a
            call    nz,snd_call
            ld      a,1
            ld      (OWEDS),a
            ld      a,(CPUHAS)          ; what the sound call does at its end: Panasonic back to the main loop's speed,
            cp      2
            jr      nz,.on
            ld      a,(CPUSPD)
            out     (#41),a
.on:        ei                          ; and interrupts on
            ret
.now:       ld      a,(OWEDS)
            or      a
            call    nz,snd_call
            xor     a
            ld      (OWEDS),a
            jp      snd_call
; the end of the scroll write in the interrupt, instead of hud_update
isr_hud:    ld      a,(OWEDH)
            or      a
            call    nz,hud_update       ; the last frame's
            ld      a,1
            ld      (OWEDH),a
            ret
; 9396h  CALL 4306h : the work of the tick is done, the game goes to wait for the next frame.  All registers and flags kept.
wait_hook:  call    music_later
            call    later
            jp      #4306

; 413Ah  CALL 4163h : the stage music of the new round.  It starts when the round is on the screen and the scroll begins
; (music_later), not while its tiles are made: the work of ring mode would make it stutter.
h_music:    ld      a,1
            ld      (LATERMUSIC),a
            ret
; the first tick after the round change: the music of the round (4163h).  All registers and flags kept.
music_later:
            push    af
            ld      a,(LATERMUSIC)
            or      a
            jr      z,.no
            ld      a,(#E102)
            and     #A0                 ; bit 5: the round change is not finished; bit 7: back to the title
            jr      z,.go
            bit     7,a
            jr      z,.no               ; (not yet)
            xor     a
            ld      (LATERMUSIC),a      ; (no more music for a game that has ended)
            jr      .no
.go:        ld      a,(MODE)
            or      a
            jr      z,.no               ; (ring mode first)
            ld      a,(EBLK)            ; (the ending: and its tiles loaded, the picture shown)
            or      a
            jr      nz,.no
            ld      (LATERMUSIC),a
            push    bc
            push    de
            push    hl
            push    ix
            push    iy
            ex      af,af'
            push    af
            ex      af,af'
            exx
            push    bc
            push    de
            push    hl
            exx
            ld      a,i
            push    af
            di
            call    #4F33               ; fade_later: the round's music (4163h), or the ending's
            pop     af
            jp      po,.off
            ei
.off:       exx
            pop     hl
            pop     de
            pop     bc
            exx
            ex      af,af'
            pop     af
            ex      af,af'
            pop     iy
            pop     ix
            pop     hl
            pop     de
            pop     bc
.no:        pop     af
            ret
later:      push    af
            push    hl
            ld      hl,(OWEDS)          ; L = sound, H = status bar
            ld      a,h
            or      l
            pop     hl
            jr      z,.none
            push    bc
            push    de
            push    hl
            push    ix
            push    iy
            ex      af,af'
            push    af
            ex      af,af'
            exx
            push    bc
            push    de
            push    hl
            exx
            call    later_work
            exx
            pop     hl
            pop     de
            pop     bc
            exx
            ex      af,af'
            pop     af
            ex      af,af'
            pop     iy
            pop     ix
            pop     hl
            pop     de
            pop     bc
.none:      pop     af
            ret
later_work: ld      a,(CPUHAS)
            cp      2
            call    z,pana_slow         ; the status bar's video memory routines are at their limit at 3.58 MHz
            di
            ld      a,(OWEDS)
            or      a
            jr      z,.nos
            xor     a
            ld      (OWEDS),a
            call    snd_call            ; (ends with interrupts on)
.nos:       di                          ; (an interrupt that came in just now has done what was owed and left it to us again)
            ld      a,(OWEDH)
            or      a
            jr      z,.noh
            xor     a
            ld      (OWEDH),a
            ld      a,(MODE)
            or      a
            call    nz,hud_update
            xor     a                   ; R#14 = 0
            ld      e,14
            call    wreg
.noh:       ei
            ld      a,(CPUHAS)
            cp      2
            ret     nz
            jp      pana_fast

; ============================================================================ low level VDP (interrupts must be off)
; A = value, E = register
wreg:       out     (VDPC),a
            ld      a,e
            or      #80
            out     (VDPC),a
            ret

; set the VRAM address: A = R#14 (A16..A14), HL = low 14 bits
vsetw:      out     (VDPC),a
            ld      a,#8E
            out     (VDPC),a
            ld      a,l
            out     (VDPC),a
            ld      a,h
            and     #3F
            or      #40
            out     (VDPC),a
            ret
vsetr:      out     (VDPC),a
            ld      a,#8E
            out     (VDPC),a
            ld      a,l
            out     (VDPC),a
            ld      a,h
            and     #3F
            out     (VDPC),a
            ret

; B bytes, a multiple of 8 (0 = 256), from (HL) to VRAM / from VRAM to (HL): 18 T states a byte, which the V9938 and V9958
; take in every screen mode (vdpspeed.asm).  wr_any / rd_any take any count.
wr_block:   ld      c,VDPD
.l:         DUP     8
            outi
            EDUP
            jp      nz,.l
            ret
rd_block:   ld      c,VDPD
            push    af                  ; (time for the first read)
            pop     af
.l:         DUP     8
            ini
            EDUP
            jp      nz,.l
            ret

; ring row A (0..31), column C -> HL = address in the ring (R#14 = 1)
ringaddr:   and     31
            ld      l,0
            rra
            rr      l
            rra
            rr      l
            rra
            rr      l
            add     a,RING >> 8
            ld      h,a
            ld      a,l
            add     a,c
            ld      l,a
            ret

; HL = VRAM address of the game -> A = R#14, HL = address to use now.  Name table addresses are redirected in ring mode.
xlate:      ld      a,h
            cp      #38
            jr      c,.raw
            cp      #3B
            jr      nc,.raw
            ld      a,(MODE)
            or      a
            jr      z,.raw
            ld      a,l
            and     31
            cp      24
            jr      nc,.hud
            push    bc
            push    hl
            ld      c,a                 ; column
            ld      a,h
            and     3
            ld      b,a
            ld      a,l                 ; screen row = ((H & 3) << 3) | (L >> 5)
            rlca
            rlca
            rlca
            and     7
            ld      l,a
            ld      a,b
            add     a,a
            add     a,a
            add     a,a
            or      l
            ld      b,a
            call    txt_write           ; NZ: part of a text that we show ourselves, written to the old name table (not shown)
            jr      z,.ring
            pop     hl
            pop     bc
            xor     a
            ret
.ring:      pop     hl
            ld      a,b
            add     a,TOUCH & #FF
            ld      l,a
            ld      h,TOUCH >> 8
            ld      (hl),1
            ld      a,b
            ld      hl,SPOS
            add     a,(hl)
            call    ringaddr
            pop     bc
            ld      a,1
            ret
.hud:       push    hl                  ; status bar: stays in the old name table, picked up by hud_update
            push    bc
            ld      a,h
            and     3
            add     a,a
            add     a,a
            add     a,a
            ld      b,a
            ld      a,l
            rlca
            rlca
            rlca
            and     7
            or      b
            add     a,HROW & #FF
            ld      l,a
            ld      h,HROW >> 8
            ld      (hl),1
            ld      a,1
            ld      (HUDDIRTY),a
            pop     bc
            pop     hl
.raw:       xor     a
            ret

r14zero:    push    af
            di
            xor     a
            out     (VDPC),a
            ld      a,#8E
            out     (VDPC),a
            ei
            pop     af
            ret

; ============================================================================ replacements of the BIOS video calls (main loop)
v_setwrt:   push    hl
            di
            call    xlate
            call    vsetw
            ei
            pop     hl
            ret
v_setrd:    push    hl
            di
            call    xlate
            call    vsetr
            ei
            pop     hl
            ret
v_wrtvrm:   push    hl
            push    af
            di
            call    xlate
            call    vsetw
            pop     af
            out     (VDPD),a
            ei
            pop     hl
            ret

; HL = address, BC = length, A = value.  Filling the whole name table is the game's "clear screen": back to pass mode.
v_filvrm:   push    af
            ld      a,h
            cp      #38
            jr      c,.bios
            cp      #3B
            jr      nc,.bios
            or      #00
            ld      a,b
            cp      3
            jr      nz,.nt
.re:        call    ring_exit
            jr      .bios
.nt:        ld      a,(MODE)
            or      a
            jr      z,.bios
            push    hl
            di
            call    xlate
            call    vsetw
            pop     hl
            pop     af
            push    de                  ; the BIOS routine keeps DE and HL
            ld      e,a
.f:         ld      a,e
            out     (VDPD),a
            dec     bc
            ld      a,b
            or      c
            jp      nz,.f
            pop     de
            ei
            ret
.bios:      pop     af
            call    r14zero
            jp      BIOS_FILVRM

; HL = RAM, DE = VRAM, BC = length
v_ldirvm:   ld      a,(MODE)
            or      a
            jr      z,.bios
            ld      a,d
            cp      #38
            jr      c,.bios
            cp      #3B
            jr      nc,.bios
            ex      de,hl
            di
            call    xlate
            call    vsetw
            ex      de,hl
.l:         ld      a,(hl)
            out     (VDPD),a
            inc     hl
            dec     bc
            ld      a,b
            or      c
            jp      nz,.l
            ei
            ret
.bios:      call    r14zero
            jp      BIOS_LDIRVM

; HL = VRAM, DE = RAM, BC = length
v_ldirmv:   ld      a,(MODE)
            or      a
            jr      z,.bios
            ld      a,h
            cp      #38
            jr      c,.bios
            cp      #3B
            jr      nc,.bios
            di
            ld      a,l
            cp      #6A
            jr      nz,.go
            ld      a,h
            cp      #39
.tp:        call    z,txt_pause
.go:        call    xlate
            call    vsetr
.l:         in      a,(VDPD)
            ld      (de),a
            inc     de
            dec     bc
            ld      a,b
            or      c
            jp      nz,.l
            ei
            ret
.bios:      call    r14zero
            jp      BIOS_LDIRMV

; the graphics decompressor: new tiles invalidate the copies, leave ring mode (the next scroll write enters it again)
v_load:
.re:        call    ring_exit
            call    r14zero
            jp      BIOS_SETWRT

; animated tile colours (HL = address, C = number of tiles): remember what to copy into the other table sets
v_anim:     push    af
            push    hl
            push    de
            ld      a,(MODE)
            or      a
            jr      z,.x
            ld      a,h                 ; bank 0 only: 0000-07FF or 2000-27FF
            and     #D8
            jr      nz,.x
            ld      a,(ANIMN)
            cp      4
            jr      nc,.x
            ld      e,a
            add     a,a
            add     a,e
            ld      e,a
            ld      d,0
            push    hl
            ld      hl,ANIMQ
            add     hl,de
            pop     de
            ld      (hl),e
            inc     hl
            ld      (hl),d
            inc     hl
            ld      a,c
            add     a,a
            add     a,a
            add     a,a
            ld      (hl),a
            ld      hl,ANIMN
            inc     (hl)
.x:         pop     de
            pop     hl
            pop     af
            call    r14zero
            jp      BIOS_SETWRT

; ============================================================================ leaving ring mode
ring_exit:  push    af
            push    bc
            push    de
            push    hl
            di
            call    ring_leave
            ei
            pop     hl
            pop     de
            pop     bc
            pop     af
            ret

ring_leave: ld      a,(MODE)
            or      a
            ret     z
            ld      a,#FF
            ld      (ROUND),a           ; no pool: getpool must not keep pool 10 for what comes next
            xor     a                   ; nothing owed for the status bar any more
            ld      (OWEDH),a
            call    txt_leave
            ; the picture back into the old name table: the game reads it there and goes on drawing in it (new round, ending)
            ld      b,0
.b:         push    bc
            ld      a,(SPOS)
            add     a,b
            ld      c,0
            call    ringaddr
            ld      a,1
            call    vsetr
            ld      hl,BUF
            ld      b,24
            call    rd_block
            pop     bc
            push    bc
            ld      l,b
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ld      de,#3800
            add     hl,de
            xor     a
            call    vsetw
            ld      hl,BUF
            ld      b,24
            call    wr_block
            pop     bc
            inc     b
            ld      a,b
            cp      24
            jr      c,.b
            xor     a
            ld      (MODE),a
            ld      (ANIMN),a
            ld      (OFF),a
            call    .regs               ; SCREEN 2 first: at a wipe the screen shows ring table set 0, which is rewritten now
            ; the pool codes get their own pattern and colour back (table set 0 is the original one)
            ld      a,(POOLN)
            or      a
            jr      z,.r14
            ld      b,a
            ld      hl,(POOLPTR)
            ld      de,SAVEV
.r:         push    bc
            ld      a,(hl)
            inc     hl
            push    hl
            push    af
            ld      h,d
            ld      l,e
            ld      a,2
            call    vsetr
            ld      hl,BUF
            ld      b,16
            call    rd_block
            pop     af
            call    codeaddr            ; HL = code * 8
            push    hl
            xor     a
            call    vsetw
            ld      hl,BUF
            ld      b,8
            call    wr_block
            pop     hl
            set     5,h                 ; + 2000h
            xor     a
            call    vsetw
            ld      hl,BUF + 8
            ld      b,8
            call    wr_block
            ld      hl,16
            add     hl,de
            ex      de,hl
            pop     hl
            pop     bc
            djnz    .r
.r14:       ld      e,14
            xor     a
            jp      wreg
.regs:      ld      hl,#3B80            ; no sprites until the next interrupt has written them
            xor     a
            call    vsetw
            ld      a,#D0
            out     (VDPD),a
            ld      e,0
            ld      a,#02               ; SCREEN 2
            call    wreg
            ld      e,5
            ld      a,#77               ; sprite attributes at 3B80h
            call    wreg
            ld      e,11
            xor     a
            call    wreg
            ld      e,23
            xor     a
            call    wreg
            ld      e,2
            ld      a,#0E
            call    wreg
            ld      e,3
            ld      a,#FF
            call    wreg
            ld      e,4
            ld      a,#03
            call    wreg
            ld      e,10
            xor     a
            call    wreg
            ld      e,14
            xor     a
            jp      wreg

; A = tile code -> HL = code * 8
codeaddr:   ld      l,a
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ret

; ============================================================================ entering ring mode (in the interrupt)
ring_enter: ld      a,1
            ld      (MODE),a
            xor     a
            ld      (RSW),a
            ld      (SPOS),a
            ld      (PEND),a
            ld      (STEPS),a
            ld      (ANIMN),a
            dec     a
            ld      (TXR),a
            ld      (TXQ),a
            ld      hl,TOUCH
            ld      b,24
.ct:        ld      (hl),0
            set     6,l                 ; PMASK
            ld      (hl),0
            res     6,l
            inc     l
            djnz    .ct
            ld      a,#FF
            ld      (GLAST),a
            ; pool of this round
            call    getpool
            ld      (ROUND),a
            cp      11                  ; 0 = the ending, 1..8, 9 and 10 = the last fortress
            jr      c,.rn
            ld      a,1
.rn:        ld      hl,pooltab
            ld      de,POOLMAX + 1
            inc     a
.rm:        dec     a
            jr      z,.rg
            add     hl,de
            jr      .rm
.rg:        ld      a,2                 ; the table is in mapper bank 2: page 2 shows it for a moment (interrupts are off)
            ld      (#7000),a
            ld      de,POOLBUF
            ld      bc,POOLMAX + 1
            ldir
            ld      a,1
            ld      (#7000),a
            ld      hl,POOLBUF
            ld      a,(hl)
            ld      (POOLN),a
            inc     hl
            ld      (POOLPTR),hl
            ld      hl,CODEIDX
            ld      b,0
.ci:        ld      (hl),#FF
            inc     l
            djnz    .ci
            ld      hl,(POOLPTR)
            ld      c,0
.cj:        ld      e,(hl)
            inc     hl
            ld      d,CODEIDX >> 8
            ld      a,c
            ld      (de),a
            inc     c
            ld      a,(POOLN)
            cp      c
            jr      nz,.cj
            ld      hl,(POOLPTR)
            ld      a,(POOLN)
            ; save the originals of the pool codes (in VRAM)
            ld      b,a
            ld      de,SAVEV
.s:         push    bc
            ld      a,(hl)
            inc     hl
            push    hl
            push    de
            ld      de,BUF
            call    tileget
            pop     de
            ld      h,d
            ld      l,e
            ld      a,2
            call    vsetw
            ld      hl,BUF
            ld      b,16
            call    wr_block
            ld      hl,16
            add     hl,de
            ex      de,hl
            pop     hl
            pop     bc
            djnz    .s
            ; table sets 1..7 := set 0 (bank 0 of the patterns and the colours)
            ld      hl,#0000
            ld      c,8
.p:         push    bc
            push    hl
            ld      b,0
            call    repl
            pop     hl
            push    hl
            set     5,h
            ld      b,0
            call    repl
            pop     hl
            inc     h
            pop     bc
            dec     c
            jr      nz,.p
            ; empty ring, then the screen as it is now (rows 0..23, row 24 = row 23)
            ld      hl,RING
            ld      a,1
            call    vsetw
            ld      bc,#0400
.c:         ld      a,BLANK
            out     (VDPD),a
            dec     bc
            ld      a,b
            or      c
            jp      nz,.c
            xor     a
.cr:        ld      (ROWNR),a
            cp      24
            jr      c,.src
            ld      a,23
.src:       ld      l,a
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ld      de,#3800
            add     hl,de
            xor     a
            call    vsetr
            ld      hl,BUF
            ld      b,24
            call    rd_block
            ld      a,(ROWNR)
            ld      c,0
            call    ringaddr
            ld      a,1
            call    vsetw
            ld      hl,BUF
            ld      b,24
            call    wr_block
            ld      a,(ROWNR)
            inc     a
            cp      25
            jr      c,.cr
            ; sprite tables: both empty, every colour to be written
            ld      hl,CSHAD
            ld      b,128
.cs:        ld      (hl),#FF
            inc     hl
            djnz    .cs
            xor     a
            ld      (SBUF),a
            ld      hl,#0E00            ; the attribute tables of all four: end marker in the first entry
            ld      b,4
.sa:        push    bc
            ld      a,1
            call    vsetw
            ld      a,#D8
            out     (VDPD),a
            ld      bc,#0400
            add     hl,bc
            pop     bc
            djnz    .sa
            call    txt_orig            ; the status bar reads its tiles from a copy: all its codes are free for the pool
            ; status bar
            call    hud_reset
            ret

; copy B bytes (0 = 256) at HL of table set 0 into the sets 1..7 (R#14 = set number)
repl:       push    hl
            push    bc
            xor     a
            call    vsetr
            ld      hl,BUF
            call    rd_block
            pop     bc
            pop     hl
            ld      e,1
.w:         push    hl
            push    bc
            ld      a,e
            call    vsetw
            ld      hl,BUF
            call    wr_block
            pop     bc
            pop     hl
            inc     e
            ld      a,e
            cp      8
            jr      c,.w
            ret

; ============================================================================ interrupt: replaces 43EAh..4449h
; BC = VDP port (the game's), AF' = VDP status.  The exchange of AF below mirrors the original code exactly.
v_isr:      push    bc
            call    video_frame
            ld      a,(EBLK)
            or      a
            call    nz,blank_step
            ld      a,(FADE)            ; into or out of the black before the end credits (fadehooks.asm)
            or      a
            call    nz,#442F            ; fade_call
            pop     bc
            ; ground bound sprites follow the picture: as far behind as the map (8 - DP), plus 8 for every map step drawn since the
            ; entities were processed (in a tick they run before the scroll controller)
            ld      a,(MODE)
            or      a
            jr      z,.gz
            ld      hl,STEPCNT
            ld      a,(PEND)
            ld      e,a                 ; (C holds the VDP port for the OUTIs below)
            ld      a,(hl)
            sub     e
            inc     hl                  ; SATSTEP
            sub     (hl)
            add     a,a
            add     a,a
            add     a,a
            sub     8
            ld      hl,DP
            add     a,(hl)
.gz:        ld      (SPG),a
            ld      a,(MODE)            ; the Y value that ends the table: D0h in sprite mode 1, D8h in mode 2
            or      a
            ld      a,#D0
            jr      z,.m
            ld      a,#D8
.m:         ld      (SPEND),a
            ld      (.tm + 1),a
            xor     a
            ld      (REV),a
            ld      a,(#E11F)
            sub     0
            jr      z,.od
            ex      af,af'
            bit     6,a                 ; too many sprites on a line (5th, in mode 2 9th): reverse the order every other frame
            jr      z,.od
            ld      hl,#E127
            inc     (hl)
            bit     0,(hl)
            jr      nz,.od
            ld      a,1
            ld      (REV),a
.od:        ld      a,(MODE)
            or      a
            jr      z,.pass
            push    bc
            call    pick_table
            call    col_update          ; the colours of the sprite table that is not on the screen
            pop     bc
            ld      a,(TGT)             ; its attributes: 4E00h + 400h * table
            add     a,a
            add     a,a
            add     a,#0E
            ld      h,a
            ld      l,0
            ld      a,1
            call    vsetw
            jr      .sat
.pass:      ld      hl,#3B80
            xor     a
            call    vsetw
.sat:       ld      a,(#E11F)
            sub     0
            jr      z,.term
            ld      b,a
            call    sat_up
.term:      ld      a,(ix+0)
.tm:        ld      a,#D0
            out     (VDPD),a
            ld      a,(MODE)
            or      a
            jp      z,#444A
            ld      a,(TGT)             ; the table just written goes on the screen
            ld      (SBUF),a
            call    show_sprites
            ld      a,(CEACT)           ; the credits: the cells of the page move with the ring (after the registers and the sprites)
            or      a
            call    nz,ce_hook
            jp      #444A

; the table to write: one of the two of this order, never the one on the screen.  A table that always gets the same order keeps
; its colours when the sprites do not change; the game reverses the order every other frame when a line has too many.
pick_table: ld      a,(REV)
            add     a,TNEXT & #FF
            ld      l,a
            ld      h,TNEXT >> 8
            ld      a,(hl)
            xor     1
            ld      (hl),a
            ld      c,a
            ld      a,(REV)
            add     a,a
            add     a,c
            ld      hl,SBUF
            cp      (hl)
            jr      nz,.ok
            xor     1
.ok:        ld      (TGT),a
            ret

; R#5 for the sprite table SBUF
show_sprites:
            ld      a,(SBUF)
            add     a,a
            add     a,a
            add     a,a
            add     a,#9F               ; attributes at 4E00h + 400h * table (colours 200h below)
            ld      e,5
            jp      wreg

; sprite mode 2 takes the colour from a table of 16 lines per sprite: give every slot of the hidden table the colour (and early
; clock bit) of the sprite that is uploaded into it, writing only the slots that change
col_update: ld      a,#FF
            ld      (col_update.exp + 1),a      ; no slot written yet
            ld      a,(#E11F)
            rrca
            rrca
            and     #3F
            ret     z
            ld      b,a                 ; sprites
            ld      a,1                 ; R#14 = 1 for all sprite tables
            out     (VDPC),a
            ld      a,#8E
            out     (VDPC),a
            ld      a,(TGT)
            ld      c,a
            add     a,a
            add     a,a
            add     a,#4C               ; colour table at 4C00h + 400h * table: high address byte, with the write bit
            ld      (col_update.th + 1),a
            ld      a,c
            add     a,a
            add     a,a
            add     a,a
            add     a,a
            add     a,a
            add     a,CSHAD & #FF
            ld      l,a
            ld      h,CSHAD >> 8        ; shadow of that table (L and 31 = slot)
            ld      de,#E003            ; colour bytes of the game's table, in the order of the upload
            ld      c,4
            ld      a,(REV)
            or      a
            jr      z,.b1
            ld      a,b
            add     a,a
            add     a,a
            dec     a
            ld      e,a
            ld      c,-4 & #FF
.b1:        ld      a,c
            ld      (.st + 1),a
.l:         ld      a,(de)
            and     #8F
            cp      (hl)
            jp      nz,.write
.back:      inc     l
            ld      a,e
.st:        add     a,4
            ld      e,a
            djnz    .l
            ret
; A = colour, HL = shadow byte of the slot: store it and fill the 16 lines of the slot
.write:     ld      (hl),a
            ld      c,a
            ld      a,l
.exp:       cp      #FF                 ; the slot after the last one written: the address is there already
            jr      z,.fill
            add     a,a                 ; slot * 16 (the table number drops out of the low byte)
            add     a,a
            add     a,a
            add     a,a
            out     (VDPC),a
            ld      a,l
            and     16
            rrca
            rrca
            rrca
            rrca
.th:        or      #4C
            out     (VDPC),a
.fill:      ld      a,l
            inc     a
            ld      (.exp + 1),a
            ld      a,c
            DUP     16
            out     (VDPD),a
            nop
            EDUP
            jp      .back

; scroll position and table set of this frame
video_frame:
            ld      a,(MODE)
            or      a
            jr      nz,.ring
            ld      (OFF),a
            ret
.ring:      xor     a
            ld      (HUDBAR),a
            ld      (STEPS),a
            ld      a,(#E700)
            bit     0,a                 ; the scroll write of this interrupt draws the pending steps
            jr      z,video_regs
            call    getpool
            ld      hl,ROUND
            cp      (hl)
            jr      nz,video_regs       ; (another pool: the scroll write sets everything up again; SPOS stays that of the picture,
                                        ; which ring_leave copies back into the old name table)
            ld      a,(PEND)
            ld      (STEPS),a
            ld      b,a
            or      a
            jr      z,.nw
            ld      a,(DPWAIT)
            or      a
            jr      z,.nw
            ld      a,(DPN)
            ld      (DP),a
            xor     a
            ld      (DPWAIT),a
.nw:        xor     a
            ld      (PEND),a
            ld      a,(SPOS)
            sub     b
            and     31
            ld      (SPOS),a
            ; the new rows at once: with a short vertical blank the top of the picture is shown soon after this
            ld      a,b
            or      a
            jr      z,video_regs
            call    lroll
            ld      e,0
.new:       push    de
            ld      d,0
            call    draw_row
            pop     de
            inc     e
            ld      hl,STEPS
            ld      a,e
            cp      (hl)
            jr      c,.new
video_regs: call    mask_any
            jr      nz,.t
            ld      a,(TXR)
            inc     a
            jr      z,.fine             ; nothing masked and no text of ours: the usual case
.t:         call    txt_check
            call    mask_other          ; another text on the playfield (it stays put while the map moves under it): no fine
            jr      z,.fine             ; scroll, so that it does not move with the map and jump back at every step
            ld      a,8
            ld      (DP),a
            ld      a,1
            ld      (HOLD),a
.fine:      ld      a,(DP)
            ld      b,a
            ld      a,(SPOS)
            add     a,a
            add     a,a
            add     a,a
            add     a,8
            sub     b
            ld      (OFF),a
            ld      e,23
            call    wreg
            IFDEF   ENDTEST
            call    etest
            ENDIF
            ld      a,(OFF)
            and     7
            ld      d,a                 ; fine scroll = table set
            add     a,a
            add     a,a
            add     a,a
            ld      e,4
            call    wreg
            ld      a,d
            ld      e,10
            call    wreg
            ld      a,#9F
            ld      e,3
            call    wreg
            ld      a,#12               ; name table at 4800h
            ld      e,2
            call    wreg
            ld      a,#04               ; SCREEN 4
            ld      e,0
            call    wreg
            call    show_sprites
            xor     a
            ld      e,11
            call    wreg
            call    hud_move
            jp      txt_frame

; draw the status bar at the ring rows of this frame, if they changed
hud_move:   ld      a,(OFF)
            rrca
            rrca
            rrca
            and     31
            ld      hl,GLAST
            cp      (hl)
            ret     z
            ld      b,(hl)
            ld      (hl),a
            ld      c,a
            ld      a,b                 ; moved up by one ring row?
            sub     c
            and     31
            ld      c,a
            ld      a,b
            inc     a
            jr      nz,.d1
            ld      c,a                 ; (0: it was not drawn at all)
.d1:        ld      a,c
            ld      (GDELTA1),a
            ld      a,1
            ld      (HUDBAR),a
            ld      a,3                 ; drawn from mapper bank 3 (hud3.asm); interrupts are off here, bank 1 comes back
            ld      (#7000),a
            call    HUDMV
            ld      a,1
            ld      (#7000),a
            ret

; ============================================================================ scroll write: replaces 9A79h (called by the interrupt)
v_scrollwr: ld      ix,#E700
            bit     0,(ix+0)
            jp      z,.after
            res     0,(ix+0)
            ld      a,(MODE)
            or      a
            jr      z,.enter
            call    getpool
            ld      hl,ROUND
            cp      (hl)
            jr      z,.rows
            call    ring_leave          ; another pool
.enter:     call    ring_enter
            ld      ix,#E700
            call    .rows
            call    hud_update
            jp      video_regs

; The map of 24 x 24 tiles (ring at E800h), like the original: E180h/E198h mask a part of a row (texts that stay put).
; After a scroll step the ring rows already show the right tiles (the map moved by exactly that row), so only these are drawn: the new
; rows at the top, rows with a mask, and the rows that now hold something the game wrote into the old picture (or a masked text).
.rows:      call    latch
.nsw:       ld      a,(STEPS)
            or      a
            jp      z,.scan
            ld      hl,TOUCH
            xor     a
            DUP     24
            or      (hl)
            inc     l
            EDUP
            ld      l,PMASK & #FF
            DUP     24
            or      (hl)
            inc     l
            EDUP
            or      a
            jr      nz,.scan
            call    mask_other
            jp      z,.anim
.scan:      ld      a,(STEPS)
            ld      c,a
            or      a                   ; no step: a redraw, every row
            ld      a,1
            jr      z,.fill
            xor     a
.fill:      ld      hl,REDO
            ld      b,24
.f1:        ld      (hl),a
            inc     l
            djnz    .f1
            ld      b,0                 ; row
.sc:        ld      hl,#E180            ; (the rows above C, the new ones, were drawn at the start of the interrupt)
            ld      e,b
            ld      d,0
            add     hl,de
            ld      d,(hl)              ; D = mask of this row
            ld      a,(TXR)
            cp      b
            jr      nz,.s1
            ld      d,0                 ; (our text: the row is plain map, the text cells are placed by txt_frame and draw_row)
.s1:        ld      a,b
            add     a,PMASK & #FF
            ld      l,a
            ld      h,PMASK >> 8
            ld      e,(hl)              ; E = it had a mask
            ld      a,d
            or      a
            jr      z,.s2
            ld      (hl),1
            ld      a,b
            call    mark_redo
            jr      .s3
.s2:        ld      (hl),0
.s3:        ld      a,b
            add     a,TOUCH & #FF
            ld      l,a
            ld      h,TOUCH >> 8
            ld      a,(hl)
            ld      (hl),0
            or      e
            jr      z,.s4
            ld      a,b
            add     a,c                 ; what was there is now further down
            cp      24
            call    c,mark_redo
.s4:        inc     b
            ld      a,b
            cp      24
            jr      c,.sc
            xor     a
.n:         ld      (ROWNR),a
            ld      e,a
            ld      d,0
            ld      hl,REDO
            add     hl,de
            bit     0,(hl)
            call    nz,draw_row
            ld      a,(ROWNR)
            inc     a
            cp      24
            jr      c,.n
            ld      a,(MODE)
            or      a
            ret     z
            jr      .anim
.after:     ld      a,(MODE)
            or      a
            ret     z
            ; ---- safety refresh, one row every 4th frame: a change of the map that no write announced still shows up
            ld      hl,SAFECNT
            dec     (hl)
            jp      p,.anim
            ld      (hl),3
            ld      a,(PEND)
            or      a
            jr      nz,.anim            ; (the map ring has moved on already)
            ld      a,(SAFEROW)
            ld      e,a
            inc     a
            cp      24
            jr      c,.sr
            xor     a
.sr:        ld      (SAFEROW),a
            ld      d,0
            ld      a,e
            add     a,TOUCH & #FF
            ld      l,a
            ld      h,TOUCH >> 8
            ld      a,(hl)
            set     6,l                 ; PMASK
            or      (hl)
            ld      hl,#E180
            add     hl,de
            or      (hl)
            jr      nz,.anim
            ld      (STEPS),a
            call    draw_row
            ; ---- queued tile animation, status bar changes
.anim:      ld      a,(ANIMN)
            or      a
            jr      z,.noanim
            ld      b,a
            ld      ix,ANIMQ
.an:        push    bc
            ld      l,(ix+0)
            ld      h,(ix+1)
            ld      b,(ix+2)
            call    repl
            ld      de,3
            add     ix,de
            pop     bc
            djnz    .an
            xor     a
            ld      (ANIMN),a
            ld      a,(TXANIM)
            or      a
            jr      z,.noanim
            ld      a,1
            ld      (TXAD),a
            ld      (TXDIRTY),a
.noanim:    call    txt_prefetch
            IFDEF   NOLATERHUD
            jp      hud_update
            ELSE
            jp      isr_hud
            ENDIF

; where the map is now, and which ring rows it goes to
latch:      ld      a,(#E714)
            cpl
            add     a,25
            ld      (SEGSW),a           ; rows taken from the map pointer before it wraps
            ld      hl,(#E715)
            ld      (LATPTR),hl
            ld      a,(SPOS)
            ld      (LATSPOS),a
            ret

; REDO[A] = 1 (changes AF HL)
mark_redo:  add     a,REDO & #FF
            ld      l,a
            ld      h,REDO >> 8
            ld      (hl),1
            ret

; write screen row A (0..23) of the latched scroll write into the ring (interrupts off).  Changes AF BC DE HL IY.
draw_row:   ld      a,(CELOGO)          ; the logo page of the ending is in the ring: leave its rows alone
            or      a
            jr      z,.go
            ld      a,(LATSPOS)
            add     a,e
            ld      hl,CELOGG
            sub     (hl)
            and     31
            cp      3
            jr      c,.go
            cp      23
            ret     c
.go:        ld      a,e                 ; E = row
            ld      (DRAWNR),a
            call    rowptr
            ld      (ROWSRC),hl
            ld      d,0
            ld      iy,#E180
            add     iy,de
            ld      a,(LATSPOS)
            add     a,e
            ld      c,0
            call    ringaddr
            ld      (ROWDST),hl
            ld      a,1
            call    vsetw
            ld      a,(WIPEBLANK)       ; ring mode made before a wipe-in: the screen starts black
            or      a
            jr      z,.nw
            ld      b,24
            ld      a,BLANK
.bk:        out     (VDPD),a
            djnz    .bk
            ret
.nw:        ld      a,(TXQ)             ; a ring row with cells of our text?
            cp      #FF
            jr      z,.norm
            ld      b,a
            ld      a,(LATSPOS)
            add     a,e
            sub     b
            and     31
            cp      2
            jp      c,txt_row           ; A = 0 upper line of cells, 1 lower
.norm:      ld      de,(ROWSRC)
            ld      a,(DRAWNR)
            ld      hl,TXR              ; the row of our text is plain map (the text cells are elsewhere in the ring)
            cp      (hl)
            jr      z,.full
            ld      a,(iy+0)
            or      a
            jr      nz,.mask
.full:      ex      de,hl
            ld      b,24
            jp      wr_block
.mask:      ld      b,a
.m1:        ld      a,(de)
            out     (VDPD),a
            inc     de
            djnz    .m1
            ; columns A..C-1 keep what the screen showed: that text is now in the ring row STEPS further down
            ld      a,(iy+24)
            sub     (iy+0)
            jr      z,.m3
            jr      c,.m3
            ld      b,a
            ld      a,(STEPS)
            or      a
            jr      z,.m3
            ld      hl,DRAWNR
            add     a,(hl)
            ld      hl,LATSPOS
            add     a,(hl)
            ld      c,(iy+0)
            call    ringaddr
            push    bc
            ld      a,1
            call    vsetr
            ld      hl,BUF
            call    rd_any
            pop     bc
            push    bc
            ld      hl,(ROWDST)
            ld      a,(iy+0)
            add     a,l
            ld      l,a
            ld      a,1
            call    vsetw
            pop     bc
            ld      hl,BUF
            call    wr_any
.m3:        ld      a,(iy+24)
            cp      24
            ret     nc
            ld      hl,(ROWDST)
            add     a,l
            ld      l,a
            ld      a,1
            call    vsetw
            ld      hl,(ROWSRC)
            ld      e,(iy+24)
            ld      d,0
            add     hl,de
            ex      de,hl
            ld      a,24
            sub     (iy+24)
            ld      b,a
.m4:        ld      a,(de)
            out     (VDPD),a
            inc     de
            djnz    .m4
            ret

; ============================================================================ status bar
hud_reset:  xor     a
            ld      (OWEDH),a
            ld      a,#FF
            ld      (GENLEFT),a         ; the whole status bar at once (no picture to keep up with yet)
            ld      (TIMERV),a
            call    cache_clear
            ld      hl,HUDC
            ld      de,HUDC + 1
            ld      bc,191
            ld      (hl),#FF
            ldir
            ld      hl,PCT
            ld      de,PCT + 1
            ld      bc,199
            ld      (hl),BLANK
            ldir
            ld      a,1
            ld      (HUDDIRTY),a
            ld      hl,HROW
            ld      b,24
.l:         ld      (hl),a
            inc     l
            djnz    .l
            ret

cache_clear:
            ld      hl,HTAB
            ld      de,HTAB + 1
            ld      bc,255
            ld      (hl),0
            ldir
            ld      hl,CNT              ; CNT and USED
            ld      de,CNT + 1
            ld      bc,2 * POOLMAX - 1
            ld      (hl),0
            ldir
            xor     a
            ld      (CURSOR),a
            ld      (NPAIR),a
            ret

; The status bar update is in mapper bank 3 (hud3.asm), in page 2 only while it runs; interrupts are off here, and bank 1 is
; the one to put back (see snd_call).  Most calls have nothing to do.
hud_update:
            ld      a,(HUDDIRTY)
            or      a
            ret     z
            ld      a,3
            ld      (#7000),a
            call    HUD3
            ld      a,1
            ld      (#7000),a
            ret

; HL = hash table slot of the pair D, E
hash:       ld      a,d
            add     a,a
            add     a,a
            add     a,d
            add     a,e
            ld      l,a
            ld      h,HTAB >> 8
            ret

; remove pool index C (with its old pair) from the hash table and put the entries behind it in the same run back (keeps C DE)
unhash:     push    de
            ld      l,c
            ld      h,KEYA >> 8
            ld      d,(hl)
            inc     h
            ld      e,(hl)
            call    hash
            ld      a,c
            inc     a
.f:         cp      (hl)
            jr      z,.del
            inc     l
            jr      .f
.del:       ld      (hl),0
.m:         inc     l
            ld      a,(hl)
            or      a
            jr      z,.done
            ld      (hl),0
            push    hl
            ld      b,a                 ; entry
            dec     a
            ld      l,a
            ld      h,KEYA >> 8
            ld      d,(hl)
            inc     h
            ld      e,(hl)
            call    hash
.p:         ld      a,(hl)
            or      a
            jr      z,.q
            inc     l
            jr      .p
.q:         ld      (hl),b
            pop     hl
            jr      .m
.done:      pop     de
            ret

poolcode:   push    de
            ld      e,a
            ld      d,0
            ld      hl,(POOLPTR)
            add     hl,de
            ld      a,(hl)
            pop     de
            ret

; ============================================================================ hooks in the game code
; Every hook must leave registers AND FLAGS as the instruction it replaces would (checked after every change by comparing both).
; 94B8h  LD (IX+17),A : the new scroll accumulator.  Display phase of this tick; a stopped scroll is drawn out 2 lines per tick
h_acc:      push    af
            ld      (ix+17),a
            push    bc
            ld      b,a
            ld      a,(HOLD)
            or      a
            jr      nz,.eight
            bit     2,(ix+0)            ; map transition without scroll steps: aligned
            jr      nz,.eight
            ld      a,(ix+16)
            or      a
            jr      nz,.move
            ld      a,(DP)
            add     a,2
            cp      8
            jr      c,.st
            ld      (ix+17),#FF         ; the next movement is a scroll step at once, so the picture does not jump back
.eight:     ld      a,8
            jr      .st
.move:      ld      a,b
            rlca
            rlca
            rlca
            and     7
.st:        ld      (DPN),a
            pop     bc
            pop     af                  ; carry of the addition: a map step follows in this tick (not during a map transition)
            push    af
            jr      nc,.now
            bit     2,(ix+0)
            jr      nz,.now
            ld      a,1                 ; the new phase counts together with the step: an interrupt that comes in the middle
            jr      .w                  ; of the step must not show the new phase with the old map position (8 lines back)
.now:       ld      a,(DPN)
            ld      (DP),a
            xor     a
.w:         ld      (DPWAIT),a
            xor     a
            ld      (TXPAUSE),a         ; the game is running
            pop     af
            ret

; 445Fh  LD HL,E000h : the entity pass starts: forget which entities and sprites are ground bound
h_pass:     call    vdp_ei              ; the one write per pass that does not look at the copy (see ent_loop)
            push    af
            ld      a,(GANY)            ; nothing ground bound in the last pass: the flags are clear already
            or      a
            jr      z,.clean
            ld      hl,0
.o          =       0
            DUP     16
            ld      (FLAGS + .o),hl
            ld      (SATF + .o),hl
.o          =       .o + 2
            EDUP
            xor     a
            ld      (GANY),a
            ld      a,#C9               ; RET: h_saty has nothing to remember
            ld      (h_saty.gate),a
.clean:     ld      a,(STEPCNT)
            ld      (SATSTEP),a
            pop     af
            ld      hl,#E000
            ret

; HL -> flag of the entity at IX
slotaddr:   push    ix
            pop     hl
            ld      a,h
            sub     #E3
            add     a,a
            add     a,a
            add     a,a
            ld      h,a
            ld      a,l
            rlca
            rlca
            rlca
            and     7
            or      h
            and     31
            add     a,FLAGS & #FF
            ld      l,a
            ld      h,FLAGS >> 8
            ret

; 8A61h, 8F2Ch, 8F46h  LD A,(E700h) : this entity moves with the map
h_ground:   push    af
            push    hl
            ld      a,1
            ld      (GANY),a
            xor     a                   ; NOP: h_saty goes on past its first return
            ld      (h_saty.gate),a
            call    slotaddr
            ld      (hl),1
            pop     hl
            pop     af
            ld      a,(#E700)
            ret

; 48C0h  SUB 11h / LD (HL),A : sprite Y.  Remember for this sprite table entry whether the entity is ground bound.
; Nothing ground bound in this pass (the usual case, once per sprite): the entry's flag is clear already.  That is the RET at
; .gate, which h_ground turns into a NOP and h_pass back into a RET, together with GANY.
h_saty:     sub     #11
            ld      (hl),a
.gate:      ret
            push    af                  ; the flags of the subtraction go back to the caller
            push    hl
            push    bc
            ld      a,l                 ; entry = (HL - E000h) / 4
            rrca
            rrca
            and     31
            or      SATF & #FF
            ld      c,a
            call    slotaddr
            ld      a,(hl)
            neg                         ; 1 -> FFh
            ld      h,SATF >> 8
            ld      l,c
            ld      (hl),a
            pop     bc
            pop     hl
            pop     af
            ret

; 97FCh  LD (IX+20),C : the map moved one tile row
h_step:     ld      (ix+20),c
            push    af
            ld      a,(STEPCNT)
            inc     a
            ld      (STEPCNT),a
            ld      a,(PEND)
            inc     a
            ld      (PEND),a
            ld      a,(HOLD)            ; first step after a wipe or a text: the picture moves on from the aligned position
            or      a
            jr      z,.n
            push    hl
            push    bc
            push    de
            call    mask_other
            pop     de
            pop     bc
            pop     hl
            jr      nz,.n
            xor     a
            ld      (HOLD),a
            ld      a,(ix+17)
            rlca
            rlca
            rlca
            and     7
            ld      (DPN),a             ; counts when the step is drawn
            ld      a,1
            ld      (DPWAIT),a
.n:         pop     af
            ret

; NZ = a part of a playfield row is masked (E180h: width of the part left of a text).  Changes AF HL.
mask_any:   ld      hl,#E180
            xor     a
            DUP     24
            or      (hl)
            inc     l
            EDUP
            or      a
            ret

; 4177h  LD HL,E700h : the screen is wiped / built up cell by cell (round change): show the screen rows exactly, hold until a step
h_wipe:     push    af
            call    wipe_prep
            xor     a
            ld      (DPWAIT),a
            ld      a,8
            ld      (DP),a
            ld      a,1
            ld      (HOLD),a
            pop     af
            ld      hl,#E700
            ret

; The new round's screen is about to be wiped in; until now the screen was black.  Ring mode for the new round (its pool, the table
; sets: 300 ms or more) is made now, where nobody sees it, and not at the first scroll step, where the picture would stand still.  The
; interrupt does it as it does at the first scroll step (a scroll write is made to be due); this waits for it.  All registers, the
; interrupt state and the video interrupt enable bit as they were.
wipe_prep:  ld      a,(MODE)
            or      a
            jr      z,.need
            call    getpool
            ld      hl,ROUND
            cp      (hl)
            ret     z                   ; ring mode, and the pool of this round: nothing to do
.need:      push    bc
            push    de
            push    hl
            ld      a,i
            push    af                  ; P/V = interrupts were on
            ld      a,(#F3E0)
            push    af                  ; the video interrupt enable as it was
            di
            call    ring_leave
            ld      a,1
            ld      (WIPEBLANK),a
            ld      hl,#E700
            set     0,(hl)              ; a scroll write is due
            ld      a,(#F3E0)
            or      #20
            ld      (#F3E0),a
            ld      e,1
            call    wreg                ; (the interrupt switches it off again itself)
            ld      bc,300              ; frames: never wait for ever
.w:         ei
            halt
            di
            ld      a,(MODE)
            or      a
            jr      nz,.done
            ld      a,(#F3E0)
            or      #20
            ld      (#F3E0),a
            ld      e,1
            call    wreg
            dec     bc
            ld      a,b
            or      c
            jr      nz,.w
.done:      xor     a
            ld      (WIPEBLANK),a
            ld      hl,TOUCH            ; nothing is announced: the wipe-in writes its cells itself
            ld      b,24
.ct:        ld      (hl),a
            set     6,l                 ; PMASK
            ld      (hl),a
            res     6,l
            inc     l
            djnz    .ct
            ld      a,(#E701)
            or      a
            jr      nz,.nb
            ld      a,(#E102)
            and     #28
            jr      z,.nb
            ld      a,1                 ; the ending: its tiles are still being loaded, the display stays blank (see video_regs)
            ld      (EBLK),a
            xor     a
            ld      (EBCT),a
.nb:        pop     af
            ld      (#F3E0),a
            ld      e,1
            call    wreg
            pop     af
            jp      po,.off
            ei
.off:       pop     hl
            pop     de
            pop     bc
            ret

POOLBUF:    DS      POOLMAX + 1         ; the pool of the round being played

code_end:
            ASSERT  code_end <= #D000
            ENT
payload_end:
payload2:
            DISP    CODE2
; ============================================================================ the text that stays put
; Screen line r*8 + k shows ring line (g + r)*8 + f + k (g = R#23 / 8, f = R#23 and 7).  So screen row r covers the lines f..7 of
; ring row g+r ("upper cells") and the lines 0..f-1 of ring row g+r+1 ("lower cells").  In table set f:
;     upper code, line y:  y < f ? map tile of that ring cell, line y  :  text tile, line y - f
;     lower code, line y:  y < f ? text tile, line y + 8 - f           :  map tile of that ring cell, line y

; NZ = a playfield row is masked that does not hold our text.  Changes AF BC DE HL.
mask_other: call    mask_any
            ret     z
            ld      a,(TXR)
            inc     a
            jr      z,.yes
            add     a,#7F               ; low byte of the address of our row
            ld      c,a
            ld      hl,#E180
            ld      d,0
            ld      b,24
.l:         ld      a,l
            cp      c
            jr      z,.skip
            ld      a,d
            or      (hl)
            ld      d,a
.skip:      inc     l
            djnz    .l
            ld      a,d
            or      a
            ret
.yes:       or      1
            ret

; A = row of the text that we can keep still, FFh = none (rounds 1..8; the only masked row, with the expected columns)
txt_want:   ld      a,(TXPAUSE)
            or      a
            jr      nz,.no
            ld      a,(ROUND)
            dec     a
            cp      8
            jr      nc,.no
            ld      hl,(#E18A)          ; L = first masked column of row 10
            ld      a,l
            cp      8
            jr      nz,.r12
            ld      a,(#E1A2)
            cp      17
            ld      c,10
            jr      z,.only
.r12:       ld      a,(#E18C)
            cp      7
            jr      nz,.no
            ld      a,(#E1A4)
            cp      18
            jr      nz,.no
            ld      c,12
.only:      ld      a,c                 ; no other row may be masked
            add     a,#80
            ld      e,a
            ld      hl,#E180
            ld      b,24
.o:         ld      a,l
            cp      e
            jr      z,.o1
            ld      a,(hl)
            or      a
            jr      nz,.no
.o1:        inc     l
            djnz    .o
            ld      a,c
            ret
.no:        ld      a,#FF
            ret

; start or end the text, following the masks of the game (interrupts off; changes AF BC DE HL)
txt_check:  call    txt_want
            ld      hl,TXR
            cp      (hl)
            ret     z
            push    af
            call    txt_off
            pop     af
            cp      #FF
            ret     z
; A = row: borrow codes and read the text tiles.  Without enough free codes the game's own text stays (and the scroll holds).
txt_on:     push    af
            cp      10
            ld      hl,s_round
            ld      bc,#0908            ; B = width, C = column
            jr      z,.s
            ld      hl,s_over
            ld      bc,#0B07
.s:         ld      a,c
            ld      (TXC),a
            ld      a,b
            ld      (TXW),a
            ld      de,TXSTR
            ld      c,b
            ld      b,0
            ldir
            pop     af
            push    af
            cp      10
            jr      nz,.d
            ld      a,(ROUND)
            add     a,#30
            ld      (TXSTR + 7),a
.d:         call    txt_alloc
            jr      nc,.got
            ld      hl,TXC              ; short of codes: without the blank cells left and right (the map shows there)
            inc     (hl)
            ld      hl,TXW
            dec     (hl)
            dec     (hl)
            ld      c,(hl)
            ld      b,0
            ld      hl,TXSTR + 1
            ld      de,TXSTR
            ldir
            call    txt_alloc
            jr      c,.fail
.got:
            ld      hl,TXSTR
            ld      de,SCACHE
            ld      a,(TXW)
            ld      b,a
.t:         push    bc
            ld      a,(hl)
            inc     hl
            push    hl
            call    tileget
            pop     hl
            pop     bc
            djnz    .t
            ld      hl,MCACHE
            ld      (TXM0),hl
            ld      hl,MCACHE + MSIZE
            ld      (TXM1),hl
            ld      hl,MCACHE + 2 * MSIZE
            ld      (TXMN),hl
            ld      hl,MCACHE
            ld      de,MCACHE + 1
            ld      bc,3 * MSIZE - 1
            ld      (hl),#FF            ; (code FFh is never in the map: everything is read)
            ldir
            xor     a
            ld      (TXANIM),a
            ld      (TXAD),a
            ld      (TXINIT),a
            dec     a
            ld      (TXQ),a
            pop     af
            ld      (TXR),a
            ret
.fail:      pop     af
            ret
s_round:    db      " ROUND 0 "
s_over:     db      " GAME OVER "

; 2 x TXW pool codes that no status bar cell shows; carry = there are not that many.  (CNT = 80h: not for the status bar now)
txt_alloc:  ld      a,(TXW)
            add     a,a
            ld      d,a
            ld      a,(POOLN)
            ld      b,a
            ld      hl,CNT
            ld      e,0
.n:         ld      a,(hl)
            or      a
            jr      nz,.n1
            inc     e
.n1:        inc     l
            djnz    .n
            ld      a,e
            cp      d
            ret     c
            ld      c,#FF               ; C = pool index
            ld      e,0                 ; E = slot
.slot:      inc     c
            ld      l,c
            ld      h,CNT >> 8
            ld      a,(hl)
            or      a
            jr      nz,.slot
            ld      (hl),#80
            ld      a,c
            add     a,USED & #FF
            ld      l,a
            ld      a,(hl)
            ld      (hl),0
            or      a
            call    nz,unhash           ; it showed a status bar pair: out of the hash table (keeps C DE)
            ld      a,e
            add     a,TXIDX & #FF
            ld      l,a
            ld      h,TXIDX >> 8
            ld      (hl),c
            ld      a,c
            call    poolcode
            ld      b,a
            ld      a,e
            add     a,TCODE & #FF
            ld      l,a
            ld      h,TCODE >> 8
            ld      (hl),b
            ld      a,b
            call    codeaddr
            set     6,h                 ; write address
            ld      a,e
            add     a,a
            add     a,TADR & #FF
            push    de
            ld      e,a
            ld      d,TADR >> 8
            ex      de,hl
            ld      (hl),e
            inc     l
            ld      (hl),d
            pop     de
            inc     e
            ld      a,(TXW)
            cp      e
            jr      nz,.c
            ld      e,11
.c:         add     a,11
            cp      e
            jr      nz,.slot
            or      a
            ret

; end of the text: codes back to the pool, the map back into its cells
txt_off:    ld      a,(TXR)
            cp      #FF
            ret     z
            ld      a,#FF
            ld      (TXR),a
            ld      hl,TXIDX
            call    .rel
            ld      hl,TXIDX + 11
            call    .rel
            ld      a,(TXQ)
            cp      #FF
            ret     z
            push    af
            call    txt_maprow
            pop     af
            inc     a
            call    txt_maprow
            ld      a,#FF
            ld      (TXQ),a
            ret
.rel:       ld      a,(TXW)
            ld      b,a
.r:         ld      e,(hl)
            inc     hl
            ld      d,CNT >> 8
            xor     a
            ld      (de),a
            djnz    .r
            ret

; leaving ring mode: the text goes into the picture, where the game believes it is
txt_leave:  ld      a,(TXR)
            cp      #FF
            ret     z
            push    af
            call    txt_off
            pop     af
            ld      hl,SPOS
            add     a,(hl)
            ld      de,TXSTR
            jr      txt_cells

; ring row A: the map under the text columns back
txt_maprow: and     31
            ld      e,a
            ld      hl,LATSPOS
            sub     (hl)
            and     31
            cp      24
            ret     nc
            call    rowptr
            ld      a,(TXC)
            ld      c,a
            ld      b,0
            add     hl,bc
            ld      a,e
            ex      de,hl
; ring row A: TXW cells at column TXC := the codes at DE
txt_cells:  push    de
            ld      e,a
            ld      a,(TXC)
            ld      c,a
            ld      a,e
            call    ringaddr
            ld      a,1
            call    vsetw
            pop     hl
            ld      a,(TXW)
            ld      b,a
            jp      wr_any

; our cells at their ring rows
txt_place:  ld      a,(TXQ)
            ld      de,TCODE
            call    txt_cells
            ld      a,(TXQ)
            inc     a
            ld      de,TCODE + 11
            jr      txt_cells

; draw_row, for a ring row with text cells (A = 0 upper, 1 lower; the write address is set, interrupts off)
txt_row:    ld      hl,TCODE
            or      a
            jr      z,.u
            ld      hl,TCODE + 11
.u:         ld      de,(ROWSRC)
            ld      a,(TXC)
            ld      b,a
.a:         ld      a,(de)
            out     (VDPD),a
            inc     de
            djnz    .a
            ld      a,(TXW)
            ld      b,a
.b:         ld      a,(hl)
            out     (VDPD),a
            inc     hl
            inc     de
            djnz    .b
            ld      a,(TXC)
            ld      hl,TXW
            add     a,(hl)
            neg
            add     a,24
            ld      b,a
.c:         ld      a,(de)
            out     (VDPD),a
            inc     de
            djnz    .c
            ret

; A = tile code, DE -> 16 bytes: its pattern and colour (table set 0); DE moves on.  Changes AF BC HL.
tileget:    call    codeaddr
            push    hl
            xor     a
            call    vsetr
            ex      de,hl
            ld      b,8
            call    rd_block
            ex      de,hl
            pop     hl
            set     5,h
            xor     a
            call    vsetr
            ex      de,hl
            ld      b,8
            call    rd_block
            ex      de,hl
            ret

; the map tiles under the text in ring row A, into the cache at DE: the columns whose code differs, TXBUD of them at most
txt_load:   and     31
            ld      hl,LATSPOS
            sub     (hl)
            and     31
            call    rowptr
            ld      a,(TXC)
            ld      c,a
            ld      b,0
            add     hl,bc
            push    hl
            ld      hl,11 * 16
            add     hl,de
            push    hl
            pop     iy                  ; the codes in the cache
            pop     hl
            ld      a,(TXW)
            ld      b,a
.t:         ld      a,(hl)
            inc     hl
            cp      (iy+0)
            jr      z,.have
            ld      c,a
            ld      a,(TXBUD)
            or      a
            ret     z
            dec     a
            ld      (TXBUD),a
            ld      a,1
            ld      (TXCHG),a
            ld      (iy+0),c
            ld      a,c
            call    isanim
            jr      nc,.no
            ld      a,1
            ld      (TXANIM),a
.no:        ld      a,c
            push    bc
            push    hl
            call    tileget
            pop     hl
            pop     bc
            jr      .n
.have:      ld      a,e
            add     a,16
            ld      e,a
            jr      nc,.n
            inc     d
.n:         inc     iy
            djnz    .t
            ret

; carry = tile A is animated (3Ah-3Fh, A7h-AAh).  Changes AF.
isanim:     sub     #3A
            cp      6
            ret     c
            sub     #A7 - #3A
            cp      4
            ret

; an animation step: forget the animated tiles in the caches
txt_inval:  ld      hl,(TXM0)
            call    .one
            ld      hl,(TXM1)
            call    .one
            ld      hl,(TXMN)
.one:       ld      de,11 * 16
            add     hl,de
            ld      b,11
.i:         ld      a,(hl)
            call    isanim
            jr      nc,.n
            ld      (hl),#FF
.n:         inc     hl
            djnz    .i
            ret

txt_loadboth:
            ld      a,#FF
            ld      (TXBUD),a
            ld      a,(TXQ)
            ld      de,(TXM0)
            call    txt_load
            ld      a,(TXQ)
            inc     a
            ld      de,(TXM1)
            jp      txt_load

; read ahead the ring row that comes under the text next, a few tiles per interrupt (not in one that has moved the text)
txt_prefetch:
            ld      a,(TXR)
            cp      #FF
            ret     z
            ld      a,(TXQ)
            cp      #FF
            ret     z
            ld      a,(HUDBAR)
            or      a
            ret     nz
            ld      a,4
            ld      (TXBUD),a
            ld      a,(TXQ)
            dec     a
            ld      de,(TXMN)
            jp      txt_load

; in the interrupt, after R#23 has been set: move the cells with the picture and make table set f right
txt_frame:  ld      a,(TXR)
            cp      #FF
            ret     z
            ld      b,a
            ld      a,(OFF)
            rrca
            rrca
            rrca
            and     31
            add     a,b
            and     31
            ld      c,a                 ; C = ring row of the upper cells now
            ld      a,(TXINIT)
            inc     a
            jp      nz,txt_stage        ; not every table set has the text yet: no cells on the screen
            ld      a,(TXQ)
            cp      c
            jr      z,.same
            ld      b,a                 ; B = where they were
            ld      a,c
            ld      (TXQ),a
            ld      a,b
            cp      #FF
            jr      z,.load
            dec     a
            and     31
            cp      c
            jr      nz,.load
            ld      hl,(TXM0)           ; one ring row up: lower := upper, upper := the row read ahead
            ld      de,(TXM1)
            ld      (TXM1),hl
            ld      hl,(TXMN)
            ld      (TXM0),hl
            ld      (TXMN),de
.load:      push    bc
            call    txt_loadboth        ; (reads what is not there yet)
            pop     bc
            xor     a
            ld      (TXV),a
            ld      (TXDIRTY),a
            push    bc
            call    .gen                ; patterns first, then the cells
            pop     bc
            ld      a,b
            cp      #FF
            jp      z,txt_place
            call    .old
            ld      a,b
            inc     a
            call    .old
            jp      txt_place
.old:       and     31                  ; a ring row that the text left: map
            ld      e,a
            ld      hl,TXQ
            sub     (hl)
            and     31
            cp      2
            ret     c
            ld      a,e
            push    bc
            call    txt_maprow
            pop     bc
            ret
.same:      ld      hl,TXDIRTY
            ld      a,(hl)
            or      a
            jr      z,.gen
            ld      (hl),0
            ld      hl,TXAD
            ld      a,(hl)
            ld      (hl),0
            or      a
            call    nz,txt_inval
            xor     a
            ld      (TXCHG),a
            call    txt_loadboth
            ld      a,(TXCHG)
            or      a
            jr      z,.k
            xor     a
            ld      (TXV),a
.k:         call    .gen
            jp      txt_place
.gen:       ld      a,(OFF)
            and     7
            ld      b,a
            inc     b
            ld      a,#80
.sh:        rlca
            djnz    .sh                 ; A = 1 << f
            ld      (TXBIT),a
            ld      hl,TXV
            ld      c,a
            and     (hl)
            ret     nz
            ld      a,c
            or      (hl)
            ld      (hl),a
            ld      a,(OFF)
            and     7
            jp      txt_set
; a new text: one table set per interrupt before its cells go on the screen, so that no set can ever show an old tile (also not
; in an interrupt that comes late).  C = ring row of the upper cells now.
txt_stage:  ld      a,#FF
            ld      (TXBUD),a
            push    bc
            ld      a,c
            ld      de,(TXM0)
            call    txt_load
            pop     bc
            ld      a,c
            inc     a
            ld      de,(TXM1)
            call    txt_load
            ld      a,(TXINIT)
            ld      c,a
            ld      e,0                 ; E = first set without the text, D = its bit
            ld      a,1
.f:         ld      d,a
            and     c
            jr      z,.got
            ld      a,d
            add     a,a
            inc     e
            jr      .f
.got:       ld      a,d
            ld      (TXBIT),a
            ld      a,e
; table set A of all the borrowed codes: the map parts, and the text parts if this set has not had them yet
txt_set:    ld      (TXF),a
            out     (VDPC),a
            ld      a,#8E
            out     (VDPC),a
            ld      a,(TXF)             ; upper: lines 0..f-1 from the map
            ld      b,a
            ld      c,0
            ld      hl,(TXM0)
            ld      de,TADR
            call    txt_pass
            ld      a,(TXF)             ; lower: lines f..7 from the map
            ld      c,a
            ld      a,8
            sub     c
            ld      b,a
            ld      hl,(TXM1)
            ld      e,c
            ld      d,0
            add     hl,de
            ld      de,TADR + 22
            call    txt_pass
            ld      a,(TXBIT)
            ld      hl,TXINIT
            ld      c,a
            and     (hl)
            ret     nz
            ld      a,c
            or      (hl)
            ld      (hl),a
            ld      a,(TXF)             ; upper: lines f..7 from the text, from its line 0
            ld      c,a
            ld      a,8
            sub     c
            ld      b,a
            ld      hl,SCACHE
            ld      de,TADR
            call    txt_pass
            ld      a,(TXF)             ; lower: lines 0..f-1 from the text, from its line 8 - f
            ld      b,a
            ld      a,8
            sub     b
            ld      l,a
            ld      h,SCACHE >> 8
            ld      c,0
            ld      de,TADR + 22
; lines C .. C+B-1 of all columns: DE -> the pattern addresses of the codes, HL = source of line C (16 bytes per column:
; pattern, colour)
txt_pass:   ld      a,b
            or      a
            ret     z
            ld      a,c
            ld      (.o1 + 1),a
            ld      (.o2 + 1),a
            ld      a,8
            sub     b
            ld      (.s1 + 1),a
            ld      (.s2 + 1),a
            add     a,a                 ; 2 * (8 - B): entry into the chain
            push    hl
            ld      c,a
            ld      b,0
            ld      hl,tchain
            add     hl,bc
            ld      (.c1 + 1),hl
            ld      (.c2 + 1),hl
            pop     hl
            ld      a,(TXW)
            add     a,a
            add     a,e
            ld      (.end + 1),a
            ld      c,VDPD
.col:       ld      a,(de)
.o1:        add     a,0                 ; (the lines of a code never cross a page)
            out     (VDPC),a
            inc     e
            ld      a,(de)
            out     (VDPC),a
.c1:        call    0
            ld      a,l
.s1:        add     a,0
            ld      l,a
            adc     a,h
            sub     l
            ld      h,a
            dec     e
            ld      a,(de)
.o2:        add     a,0
            out     (VDPC),a
            inc     e
            ld      a,(de)
            add     a,#20               ; colours
            out     (VDPC),a
.c2:        call    0
            ld      a,l
.s2:        add     a,0
            ld      l,a
            adc     a,h
            sub     l
            ld      h,a
            inc     e
            ld      a,e
.end:       cp      0
            jr      nz,.col
            ret

tchain:     DUP     8
            outi
            EDUP
            ret

; the tiles of table set 0 once more at C800h (patterns) and D000h (colours), before the pool takes codes
txt_orig:   ld      hl,#0000
            ld      de,#0800
            call    .half
            ld      hl,#2000
            ld      de,#1000
.half:      ld      b,8
.c:         push    bc
            push    hl
            push    de
            xor     a
            call    vsetr
            ld      hl,BUF
            ld      b,0
            call    rd_block
            pop     hl
            push    hl
            ld      a,3
            call    vsetw
            ld      hl,BUF
            ld      b,0
            call    wr_block
            pop     de
            pop     hl
            inc     d
            inc     h
            pop     bc
            djnz    .c
            ret

; the game saves the picture under its PAUSE text (row 11): during a text of ours the game gets the picture as it knows it
txt_pause:  ld      a,(TXR)
            cp      #FF
            ret     z
            ld      a,1
            ld      (TXPAUSE),a         ; until the next game tick
            push    bc
            push    de
            push    hl
            call    txt_leave
            pop     hl
            pop     de
            pop     bc
            ret

; B = screen row, C = column of a write of the game to the playfield (interrupts off).  NZ = it belongs to our text.
; Changes AF HL.
txt_write:  ld      a,b
            sub     10
            and     #FD
            jr      nz,.other
            ld      a,b
            add     a,#80
            ld      l,a
            ld      h,#E1
            ld      a,(hl)
            or      a
            jr      z,.other
            push    bc
            push    de
.tc:        call    txt_check
            pop     de
            pop     bc
.other:     ld      a,(TXR)
            cp      #FF
            jr      z,.no
            ld      l,a
            ld      a,b
            sub     l
            cp      3
            jr      nc,.no
            ld      h,a                 ; H = rows below the row of the text
            ld      a,c
            add     a,8
            ld      l,a
            ld      a,(TXC)
            cp      l
            jr      nc,.d               ; ends left of it
            ld      l,a
            ld      a,(TXW)
            add     a,l
            ld      l,a
            ld      a,c
            cp      l
            jr      nc,.d               ; starts right of it
            ld      a,1
            ld      (TXDIRTY),a         ; map tiles and cells again
.d:         ld      a,h
            or      a
            jr      nz,.no
            ld      a,b
            add     a,#80
            ld      l,a
            ld      h,#E1
            ld      a,(hl)              ; the masked columns of our row: the text of the game, not shown
            or      a
            ret     z
            ld      a,c
            cp      (hl)
            jr      c,.no
            ld      a,l
            add     a,24
            ld      l,a
            ld      a,c
            cp      (hl)
            jr      nc,.no
            or      #FF
            ret
.no:        xor     a
            ret

; A = screen row (0..23) of the latched scroll write -> HL = its 24 tiles in the map ring.  Changes AF BC HL.
rowptr:     ld      hl,SEGSW
            cp      (hl)
            jr      c,.s1
            sub     (hl)
            ld      hl,#E800
            jr      .s2
.s1:        ld      hl,(LATPTR)
.s2:        ld      c,a                 ; HL += 24 * row
            add     a,a
            add     a,c
            ld      c,a
            ld      b,0
            DUP     8
            add     hl,bc
            EDUP
            ret

; latch, and in the ending the next row of the rolling credits into the new map rows
lroll:      call    latch
            ret

; 46DDh  CALL 4ACEh : the credits start: their code (only needed in the ending, where the text caches are free) into RAM
roll_init:  push    af
            push    bc
            push    de
            push    hl
            di
            ld      a,2
            ld      (#7000),a
            ld      hl,roll_rom
            ld      de,#F000
            ld      bc,roll_end - #F000
            ldir
            ld      hl,logo_rom
            ld      de,#EB00
            ld      bc,logo_end - #EB00
            ldir
            ld      a,1
            ld      (#7000),a
            call    roll_start
            ld      de,ce_backup        ; the logo tiles, which the pages borrow, once more in the video memory
            call    ce_call
            ei
            pop     hl
            pop     de
            pop     bc
            pop     af
            jp      #4ACE

; swap.asm (mapper bank 3, page 2 only while it runs; interrupts are off): A = 0 the change (carry = not possible), 1 the work that is
; due, 2 all of it.  Bank 1 comes back.  Keeps the flags of the call.
swapcall:   scf                         ; (the in-place round change of swap.asm is not used)
            ret
code2_end:
            ASSERT  code2_end <= #DE00
            ENT
payload2_end:
; ============================================================================ the extra line on the title screen
payload3:
            DISP    TITLE
; 5B47h  CALL 5C28h (the upper row of the PONY CANYON logo, one row lower than in the original): our line first.  The title font has
; no dash, so tile 2Dh of the lower third gets one (a new game loads the tiles again).
title_line: push    af
            push    bc
            push    de
            push    hl
            ld      hl,t_dash
            ld      de,#1000 + 8 * #2D
            ld      bc,8
            call    v_ldirvm
            ld      hl,t_colour
            ld      de,#3000 + 8 * #2D
            ld      bc,8
            call    v_ldirvm
            ld      hl,t_text
            ld      de,#3A60            ; row 19, under COPYRIGHT; all five lines start in column 0
            ld      bc,32
            call    v_ldirvm
            pop     hl
            pop     de
            pop     bc
            pop     af
            jp      #5C28
; 425Ah (patched in build.py, instead of ld a,8 : sub (ix+1)): a new game starts in the round chosen on the debug screen.  Z (from
; before) = go on from the round reached (ESC and fire): as it is.
start_level: jr     z,.k
            ld      a,(STARTLV)
            or      a
            jr      z,.k
            ld      (ix+1),a
.k:         ld      a,8
            sub     (ix+1)
            ret
; the map stream's round change (command 96DEh, patched in build.py): the game loads the new map without a pause and goes on.  Here the
; round changes as it does after a boss: the new map pointer in E722h and bit 5 of E102h, so that the game wipes the screen and
; changes round at the wipe.
; Nor does the change at the end of the short stretch of round 2 that a warp circle leads to (map AD4Bh, 50 rows, then the start of
; round 2): the circle has just changed with a wipe, and the tiles stay the same.  (STAYQ, in fadehooks.asm, tells.)
; Round 7 does not change round here: its map stream loops back to its own start (B785h) until the last boss is beaten, and the game
; then goes to round 8 by its own route (with its own fade).  Nor does the ending (bit 3 of E102h): its map stream uses the same
; command, and a wipe there stops the credits.  In both the command is left as it is.
round_hook: ld      a,(#E102)
            and     8
            jp      nz,#9433
            ld      a,(#E701)
            call    STAYQ
            jp      z,#9433
            ld      (#E722),hl
            ld      (KEEPALC),hl        ; the ALC stays as at the original's change (alc_zero, alc_add in fadehooks.asm)
            push    hl
            ld      hl,#E102
            set     5,(hl)
            pop     hl
            jp      #9433
; The pool of tile codes: the round.  In the last fortress of round 8: 8 for part 1 (kind 10h in E157h), 9 for parts 2 and 3 (11h, 12h:
; another map with other tiles), and 10 for all three once swap.asm has changed the pool to it during part 1 (ROUND = 10; not after
; the time of part 1 is over).  Changes AF.
getpool:    ld      a,(#E701)
            cp      8
            ret     nz
            ld      a,(#E157)
            and     #1F
            cp      #10
            jr      c,.eight
            cp      #11
            jr      nc,.later
            ld      a,(#E150)
            cp      #0E
            jr      z,.eight
            ld      a,(ROUND)
            cp      10
            ret     z
.eight:     ld      a,8
            ret
.later:     ld      a,(ROUND)
            cp      10
            ret     z
            ld      a,9
            ret
t_dash:     db      0,0,0,#3E,0,0,0,0
t_colour:   db      #70,#70,#70,#70,#70,#70,#70,#70
t_text:     db      "MSX2 ENHANCED BY THE FILE-HUNTER"
title_end:
            ASSERT  title_end <= #F200
            ENT
payload3_end:

; ============================================================================ third code block: the fast sprite upload
payload4:
            DISP    CODE3
wr_any:     ld      c,VDPD
.l:         outi
            jp      nz,.l
            ret
; 444Dh  CALL 4E7Bh, the sound routine, the last thing the interrupt does before it takes all registers back: ours is in
; mapper bank 3 (snd.asm), in page 2 for this call only, with interrupts off.  Every other bank switch is made with
; interrupts off and ends with bank 1, so bank 1 is the one to put back.
snd_call:   di
            ld      a,3
            ld      (#7000),a
.go:        call    #8000
            ld      a,1
            ld      (#7000),a
            ei
            ret
; 42F8h  "switch the vertical blank interrupt on", which the game does before many things, once per entity per tick among them,
; through the BIOS.  The same here without the BIOS: the register is written every time, as the game relies on that (a write that
; went wrong is repaired by the next), its copy at F3E0h is kept, and interrupts are enabled at the end.  Keeps all registers.
vdp_ei:     push    af
            ld      a,(#F3E0)
            or      #20
            ld      (#F3E0),a
            di
            out     (VDPC),a
            ld      a,#81
            out     (VDPC),a
            pop     af
            ei
            ret
; 446Bh  the loop over the 26 entities (IX = E300h + 32 * n, B = count).  The original switches the interrupt on (42F8h) before
; every entity: the interrupt routine switches it off, and this arms it again, so that the next frame's interrupt can come in the
; middle of a long pass.  The same before every entity that has something to do, when the copy at F3E0h says it is off (h_pass
; writes the register once per pass without looking), and once more after empty ones at the end.  Empty entities are walked
; over in a loop of their own.  Registers and flags for the entity routines, and after the loop, are the original ones.
ent_loop:   ld      a,(#F3E0)           ; (an interrupt right after this read: armed again before the next one, as when it
            and     #20                 ;  comes right after the original's write)
            call    z,#42F8
            ei
            ld      a,(ix+0)
            or      a
            jr      z,.empty
            push    bc
            jp      #4476               ; the original dispatch; the routine returns to 4487h, whose DJNZ comes back here
.empty:     push    de
            ld      de,#0020
.e:         add     ix,de
            djnz    .next
            pop     de
            push    af                  ; the flags of the pass stay
            ld      a,(#F3E0)
            and     #20
            call    z,#42F8
            pop     af
            jp      #448F
.next:      ld      a,(ix+0)
            or      a
            jr      z,.e
            pop     de
            jr      ent_loop
; 907Dh  CALL SETWRT (3ABDh) with D = the high byte of the countdown: while the scroll stands still the game writes these two
; digits every tick, nearly always the ones that are there already.  Marking the status bar row for that costs reading it back
; and comparing, every frame.  The address is set either way (the game then writes the digits); the row is only marked for a new
; value (twice, to be sure the digits are there), or after hud_rowrd saw the row change.
timer_setwrt:
            ld      a,(MODE)
            or      a
            jr      z,.w
            ld      a,(TIMERV)
            cp      d
            jr      z,.same
            ld      a,d
            ld      (TIMERV),a
            ld      a,2
            ld      (TIMERN),a
.same:      ld      a,(TIMERN)
            or      a
            jr      z,.quiet
            dec     a
            ld      (TIMERN),a
.w:         jp      v_setwrt
.quiet:     di
            call    vsetw               ; A = 0 = R#14: the status bar is written in the game's own name table
            ei
            ret
rd_any:     ld      c,VDPD
            push    af
            pop     af
.l:         ini
            jp      nz,.l
            ret

; The sprite attribute table: B bytes (4 per sprite) from E000h to the VRAM address set, Y moved by R#23 (OFF) and, for ground
; bound sprites (SATF), by SPG; a Y that would equal the end marker is one higher.  REV = 1: the last sprite first.  Four loops,
; so that the usual case (nothing ground bound) does not pay for the others.
sat_up:     ld      a,(OFF)
            ld      d,a
            ld      a,(SPEND)
            ld      e,a
            ld      a,(REV)
            or      a
            jr      nz,.rev
            ld      hl,#E000
            ld      a,(GANY)
            or      a
            jr      z,.f
            ld      a,(SPG)
            or      a
            jr      z,.f
            ld      (.g1 + 1),a
            ld      a,d
            ld      (.g2 + 1),a
            ld      a,e
            ld      (.g3 + 1),a
            ld      de,SATF
.g:         ld      a,(de)
.g1:        and     0
            add     a,(hl)
.g2:        add     a,0
.g3:        cp      0
            jr      z,.gx
.gy:        out     (VDPD),a
            inc     l
            inc     e
            dec     b
            outi
            outi
            outi
            jp      nz,.g
            ret
.gx:        inc     a
            jp      .gy
.f:         ld      a,(hl)
            add     a,d
            cp      e
            jr      z,.fx
.fy:        out     (VDPD),a
            inc     l
            dec     b
            outi
            outi
            outi
            jp      nz,.f
            ret
.fx:        inc     a
            jp      .fy
.rev:       ld      a,b
            sub     4
            ld      l,a
            ld      h,#E0
            ld      a,(GANY)
            or      a
            jr      z,.r
            ld      a,(SPG)
            or      a
            jr      z,.r
            ld      (.h1 + 1),a
            ld      a,d
            ld      (.h2 + 1),a
            ld      a,e
            ld      (.h3 + 1),a
            ld      a,l
            rrca
            rrca
            or      SATF & #FF
            ld      e,a
            ld      d,SATF >> 8
.h:         ld      a,(de)
.h1:        and     0
            add     a,(hl)
.h2:        add     a,0
.h3:        cp      0
            jr      z,.hx
.hy:        out     (VDPD),a
            inc     l
            dec     e
            dec     b
            outi
            outi
            outi
            ret     z
            ld      a,l
            sub     8
            ld      l,a
            jp      .h
.hx:        inc     a
            jp      .hy
.r:         ld      a,(hl)
            add     a,d
            cp      e
            jr      z,.rx
.ry:        out     (VDPD),a
            inc     l
            dec     b
            outi
            outi
            outi
            ret     z
            ld      a,l
            sub     8
            ld      l,a
            jp      .r
.rx:        inc     a
            jp      .ry
blank_step:
            ld      hl,EBCT
            inc     (hl)
            ld      a,(hl)
            cp      250
            jr      nc,.rel
            cp      60                  ; (the tiles of the ending are loaded by then)
            jr      c,.keep
            ld      a,(CEACT)
            or      a
            jr      nz,.rel
.keep:
            ld      a,(#F3E0)           ; (the game's own interrupt tail writes R#1 from this copy)
            and     #BF
            ld      (#F3E0),a
            ld      e,1
            jp      wreg
.rel:       xor     a
            ld      (EBLK),a
            ld      a,(#F3E0)
            or      #40
            ld      (#F3E0),a
            ld      e,1
            jp      wreg
            IFDEF   ENDTEST
etest:
            ld      a,(#E701)
            cp      8
            jr      nz,.noend
            ld      hl,ETC
            inc     (hl)
            ld      a,(hl)
            cp      200
            jr      nz,.noend
            ld      hl,#A6F4
            ld      (#E722),hl
            ld      a,(#E102)
            or      #28
            ld      (#E102),a
            xor     a
            ld      (#E700),a
            ld      a,#80
            ld      (#E712),a
.noend:
            ret
            ENDIF
; The end of a fortress fight (bonus shown; patched in build.py at 91ECh, where the game goes on for the kinds below 0Fh).  When the map stream's
; next command is the round change (command 9, followed by the new map pointer: it comes about 5 seconds later), the round changes now, as the game
; does it after the fortress of round 7 (91F1h): the new map in E722h and bit 5 of E102h, so that the game wipes the screen and starts the round.
; The other fortresses of a round go on as before.
boss_next:  call    next_change
            jp      nz,#4163
            jr      round_now
; The same when the fortress' time runs out (patched at 9087h, instead of jp z,9325h): the game's own time-over routine, then the round change
; at once, without bonus.  The fortress object is switched off (E150h = 0).  Round 7 is left as it is: its map loops until the fortress is beaten.
time_next:  ld      a,(#E701)
            cp      7
            jp      z,#9325
            call    next_change
            jp      nz,#9325
            call    #9325
            xor     a
            ld      (#E150),a
            call    next_change
round_now:  ld      (KEEPALC),hl        ; (as in round_hook)
            inc     hl
            ld      e,(hl)
            inc     hl
            ld      d,(hl)
            ld      (#E722),de
            ld      hl,#E102
            set     5,(hl)
            ret
next_change: ld     hl,(#E704)          ; Z: the map stream's next command is the round change
            ld      a,(hl)
            and     #0F
            cp      9
            ret
code3_end:
            ASSERT  code3_end <= #EF00
            ENT
payload4_end:

; ---- per round (0 = ending, 1..8): number of codes, then the codes that the status bar may redefine
pooltab:    INCLUDE "pools.inc"

; ============================================================================ the ending: the credits roll with the ground
; The game draws a group of names (screen rows 5..20) and waits.  The group goes to a hidden name table at VRAM 10800h and its
; masks to SMASK, so nothing stays put on the screen.  From there it goes row by row, the bottom one first, into the new rows at
; the top of the map ring: it is part of the ground from then on.
roll_rom:
            DISP    #F000
roll_start: ld      hl,SMASK
            ld      b,48
            xor     a
.c:         ld      (hl),a
            inc     hl
            djnz    .c
            ld      (RSTATE),a
            ret

; 4727h  CALL SETWRT : a line of a group (HL = 3800h..) goes to the hidden table, 10800h.. (R#14 stays 4 for the bytes that follow)
roll_setwrt:
            push    hl
            di
            ld      a,h
            sub     #30
            ld      h,a
            ld      a,4
            call    vsetw
            ei
            pop     hl
            ret

; 475Ch  CALL 46A8h : the wait after a group (BC = 400 ticks, 1200 for the logo; carry = wait again).  A page of text is made of
; cells that stay on the screen while the ground scrolls under them (the page engine in bank 2, credits.inc); the logo page
; slows the ground down to a standstill.
roll_wait:  call    r14zero             ; (after the lines of a group)
            push    bc
            ld      a,(RSTATE)
            cp      4
            jp      z,logo_wait         ; the logo page
            cp      5
            jr      z,page_wait
            ld      a,(#E710)           ; a new group: the speed the game scrolls at now
            ld      (RSPEED),a
            ld      a,b
            ld      (RLOGO),a
            cp      4
            jp      z,logo_start        ; (1200 ticks: the logo page)
            ld      a,ROLLSPEED
            ld      (RTARGET),a
            ld      a,5
            ld      (RSTATE),a
            ld      de,ce_start
            call    ce_call
page_wait:  ld      hl,RSPEED
            ld      a,(RTARGET)
            cp      (hl)
            jr      z,.v
            jr      c,.down
            inc     (hl)
            jr      .v
.down:      dec     (hl)
.v:         ld      a,(hl)
            ld      (#E710),a
            ld      (#E712),a
            ld      bc,1
            call    #46A8               ; one tick of the game
            pop     bc
            ret     c
            push    bc
            ld      de,ce_tick
            call    ce_call
            or      a
            jr      z,.over
            pop     bc
            scf
            ret
.over:      ld      (RSTATE),a          ; (A = 0) the page and its gap are over: no carry, the next group
            pop     bc
            ret

; the bank 2 routine DE, with interrupts off, and back (A is returned)
ce_call:    di
            ld      a,2
            ld      (#7000),a
            ld      hl,ce_back
            push    hl
            push    de
            ret
ce_back:    push    af
            ld      a,1
            ld      (#7000),a
            call    r14zero
            pop     af
            ei
            ret

; in the interrupt (after R#23 is set): the page engine
ce_hook:    ld      a,2
            ld      (#7000),a
            call    ce_isr
            ld      a,1
            ld      (#7000),a
            ret

roll_end:
            ASSERT  roll_end <= TITLE
            ENT
; ---- the logo page of the ending (a second block of RAM: the text caches, which this round does not use)
; The ground slows down, stands still, the page (logo, DIRECTOR, MOO, COMPILE and our line) is put into the ring cells where the
; game meant it to be, stays for a while, and the map comes back.  Nothing of the map is changed.
logo_rom:
            DISP    #EB00
; the first call of the logo group (BC is on the stack, RSPEED is set): our line first
logo_start: ld      de,ce_off           ; (a page that was skipped may still be on the screen)
            call    ce_call
            ld      a,4
            ld      (RSTATE),a
            xor     a
            ld      (LSTATE),a
            ld      (RTARGET),a
            ld      (LCNT),a
            di
            ld      hl,#0800 + 32 * 21 + 3      ; row 21 of the hidden table, columns 3..20
            ld      a,4
            call    vsetw
            ld      hl,l_text
            ld      b,18
.t:         ld      a,(hl)
            out     (VDPD),a
            inc     hl
            djnz    .t
            ld      hl,#0800 + 32 * 22 + 9      ; row 22, columns 9..14
            ld      a,4
            call    vsetw
            ld      hl,l_text + 18
            ld      b,6
.t2:        ld      a,(hl)
            out     (VDPD),a
            inc     hl
            djnz    .t2
            xor     a
            ld      e,14
            call    wreg
            ei
            ld      a,3
            ld      (SMASK + 21),a
            ld      a,21
            ld      (SMASK + 24 + 21),a
            ld      a,9
            ld      (SMASK + 22),a
            ld      a,15
            ld      (SMASK + 24 + 22),a
            jr      logo_tick
l_text:     db      " SMOOTH SCROLL BY "
            db      " FONY "

; one tick of the logo page (BC is on the stack)
logo_wait:
logo_tick:  ld      hl,RSPEED
            ld      a,(RTARGET)
            cp      (hl)
            jr      z,.v
            jr      c,.down
            inc     (hl)                ; speeding up: every tick
            jr      .v
.down:      ld      a,(LCNT)            ; slowing down: every second tick
            inc     a
            cp      2
            jr      c,.keep
            xor     a
            dec     (hl)
.keep:      ld      (LCNT),a
.v:         ld      a,(hl)
            ld      (#E710),a
            ld      (#E712),a
            ld      bc,1
            call    #46A8               ; one tick of the game
            pop     bc
            ret     c
            push    bc
            ld      a,(LSTATE)
            or      a
            jr      nz,.s1
            ld      a,(RSPEED)          ; 0: still slowing down
            or      a
            jr      nz,.more
            ld      a,(OFF)
            and     7
            jr      nz,.more            ; (the last lines of the stop)
            ld      de,ce_restore       ; the logo tiles, which the pages borrowed
            call    ce_call
            call    logo_draw
            ld      a,1
            ld      (LSTATE),a
            ld      hl,LOGOHOLD
            ld      (RHOLD),hl
            jr      .more
.s1:        dec     a
            jr      nz,.s2
            ld      hl,(RHOLD)          ; 1: at rest
            dec     hl
            ld      (RHOLD),hl
            ld      a,h
            or      l
            jr      nz,.more
            call    logo_clear
            ld      a,2
            ld      (LSTATE),a
            ld      a,ROLLSPEED
            ld      (RTARGET),a
            jr      .more
.s2:        ld      a,(RSPEED)          ; 2: speeding up
            cp      ROLLSPEED
            jr      nz,.more
            xor     a                   ; the page is over (no carry)
            ld      (RSTATE),a
            ld      hl,SMASK
            ld      b,48
.z:         ld      (hl),a
            inc     hl
            djnz    .z
            pop     bc
            ret
.more:      pop     bc
            scf
            ret

; the rows of the page, from the hidden table into the ring rows where the picture shows them (the ground is still)
logo_draw:  di
            ld      a,(OFF)
            rrca
            rrca
            rrca
            and     31
            ld      (CELOGG),a
            ld      a,1
            ld      (CELOGO),a
            ld      a,5
.r:         ld      (RJ),a
            call    logo_cells
            ld      a,(RJ)
            inc     a
            cp      23
            jr      c,.r
            xor     a
            ld      e,14
            call    wreg
            ei
            ret
; screen row RJ: its cells (columns SMASK .. SMASK+24) from the hidden table into the ring
logo_cells: ld      a,(RJ)
            ld      e,a
            ld      d,0
            ld      hl,SMASK
            add     hl,de
            ld      a,(hl)              ; first column, 0 = nothing on this row
            or      a
            ret     z
            ld      c,a
            ld      de,24
            add     hl,de
            ld      a,(hl)
            sub     c                   ; cells
            ret     z
            ret     c
            ld      (RN),a
            push    bc
            ld      a,(RJ)              ; hidden table: 0800h + 32 * row + column
            ld      l,a
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ld      a,h
            add     a,8
            ld      h,a
            ld      a,l
            add     a,c
            ld      l,a
            ld      a,4
            call    vsetr
            ld      a,(RN)
            ld      b,a
            ld      hl,BUF
            call    rd_any
            pop     bc
            call    logo_dest
            call    ringaddr            ; ring row (CELOGG + row, two higher above the SMOOTH lines), column C
            ld      a,1
            call    vsetw
            ld      a,(RN)
            ld      b,a
            ld      hl,BUF
            jp      wr_any

; A = the ring row of the page's screen row RJ: CELOGG + RJ, but the rows above the two SMOOTH lines (21, 22) two higher, so that a
; row of ground is between COMPILE and them
logo_dest:  ld      a,(RJ)
            cp      21
            jr      nc,.n
            sub     2
.n:         ld      hl,CELOGG
            add     a,(hl)
            ret

; the map back into those ring rows
logo_clear: di
            ld      a,5
.r:         ld      (RJ),a
            call    logo_back
            ld      a,(RJ)
            inc     a
            cp      23
            jr      c,.r
            xor     a
            ld      (CELOGO),a
            ld      e,14
            call    wreg
            ei
            ret
logo_back:  ld      a,(RJ)
            ld      e,a
            ld      d,0
            ld      hl,SMASK
            add     hl,de
            ld      a,(hl)
            or      a
            ret     z
            ld      (RAFTER),a          ; first column
            ld      c,a
            ld      de,24
            add     hl,de
            ld      a,(hl)
            sub     c
            ret     z
            ret     c
            ld      (RN),a
            call    logo_dest
            and     31
            ld      e,a                 ; ring row
            ld      hl,LATSPOS
            sub     (hl)
            and     31
            cp      24
            ret     nc                  ; (not a row of the map on the screen)
            push    de
            call    rowptr              ; HL = the map row
            pop     de
            ld      a,(RAFTER)
            ld      c,a
            ld      b,0
            add     hl,bc
            push    hl
            ld      a,e
            call    ringaddr
            ld      a,1
            call    vsetw
            pop     hl
            ld      a,(RN)
            ld      b,a
            jp      wr_any
logo_end:
            ASSERT  logo_end <= #ED32
            ENT
            INCLUDE "credits.asm"
            DS      #C000 - $, #FF

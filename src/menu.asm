; ============================================================================
; The debug screen (ESC on the title screen), in mapper bank 3 at B000h: page 2 only while it is open (menu_open in mx2.asm).
; It draws in VRAM page 5 (14000h-17FFFh), which the title screen does not use, and shows it by moving the SCREEN 2 tables; the
; title screen in page 0 stays as it is.  Font and logo are the game's own tiles, taken from the title screen.
; The music goes on: the vertical blank interrupt calls the sound routine (this same bank) through our own routine "tick" in the
; BIOS's interrupt hook, as the game's needs bank 1 in page 2.  Interrupts are open only in "frame" and "music", never between
; the two bytes of a write to port 99h.  (Never wait for status register 0 by reading it over and over: a real video chip loses
; the flag when it is read just as it is set, and the music then runs slow and uneven; openMSX before 11-2026 does not show it.)
; ============================================================================
            DEVICE  NOSLOT64K
            INCLUDE "../build/menusyms.inc"
VDPD        EQU     #98
VDPC        EQU     #99
; tile codes of the screen (the same in all three thirds)
C_ARROW     EQU     #01
C_PLUS      EQU     #02
C_SMALLV    EQU     #03                 ; a small v for the version number
C_GREY      EQU     #05                 ; 05h..1Eh = A..Z grey, 1Fh = a grey dash
C_BLANK     EQU     #20
WHITEOFS    EQU     #40                 ; 60h..9Ah = 20h..5Ah white
LOGO1       EQU     #B0                 ; the tiles of the logo, as on the title screen
LOGON       EQU     #E7 - #B0
; text colours
T_PLAIN     EQU     0
T_WHITE     EQU     1
T_GREY      EQU     2
; rows
R_TURBO     EQU     15
R_PSG       EQU     16
R_GOD       EQU     17
R_LEVEL     EQU     18
VALCOL      EQU     17

            ORG     #B000
menu:       ld      a,(CPUHAS)
            cp      2
            jr      nz,.n
            ld      a,8                 ; Panasonic: normal speed while the screen is open
            out     (#40),a
            ld      a,1
            out     (#41),a
.n:         call    hook
            call    maketiles
            call    drawfixed
            ; the cursor on the first line that can be changed
            ld      a,0
            ld      (MCUR),a
            call    usable
            jr      nz,.c
            call    down
.c:         call    drawvalues
            ld      hl,SHOWREGS         ; show it, in the vertical blank
            call    framereg
            call    keys
            ld      (MPREV),a
.loop:      call    frame
            call    keys                ; bits: 0 ESC, 1 space, 2 up, 3 down (1 = pressed)
            ld      b,a
            ld      a,(MPREV)
            cpl
            and     b                   ; newly pressed
            ld      c,a
            ld      a,b
            ld      (MPREV),a
            bit     0,c
            jr      nz,.leave
            bit     2,c
            jr      z,.nu
            call    up
            call    drawvalues
            jr      .loop
.nu:        bit     3,c
            jr      z,.nd
            call    down
            call    drawvalues
            jr      .loop
.nd:        bit     1,c
            jr      z,.loop
            call    change
            call    drawvalues
            jr      .loop
.leave:     call    frame
            call    keys
            or      a                   ; wait until every key is up: the title screen must not start a game on them
            jr      nz,.leave
            ld      hl,TITLEREGS
            call    framereg
            call    unhook
            ld      a,(CPUHAS)
            cp      2
            ret     nz
            ld      a,(PANAFAST)
            ld      (CPUSPD),a
            out     (#41),a
            ret

; one frame: wait for the interrupt, which plays the music.  One that is already waiting counts: every frame is played once.
frame:      ei
            halt
            di
            ret
; the same, with the registers at HL set by that interrupt, while the beam is off the screen
framereg:   ld      (MREGS),hl
.w:         call    frame
            ld      hl,(MREGS)          ; (not yet: an interrupt of something else ended the wait)
            ld      a,h
            or      l
            jr      nz,.w
            ret
; while the screen is drawn: an interrupt that is waiting gets its turn here.  Keeps all registers, flags and the video
; memory address.
music:      ei
            nop
            di
            ret
; the interrupt routine: our own in the BIOS's hook from "hook" to "unhook" (interrupts off in both)
hook:       ld      hl,(#FD9B)
            ld      (MHOOK),hl
            ld      hl,tick
            ld      (#FD9B),hl
            ld      hl,0
            ld      (MREGS),hl
            ld      a,#C3
            ld      (#FD9A),a
            ld      a,(#F3E0)           ; the vertical blank interrupt on (R#1)
            or      #20
            ld      (#F3E0),a
            out     (VDPC),a
            ld      a,#81
            out     (VDPC),a
            ret
unhook:     ld      a,#C9
            ld      (#FD9A),a
            ld      hl,(MHOOK)
            ld      (#FD9B),hl
            ret
; the BIOS has saved every register.  Reading status register 0 ends the interrupt; the BIOS reads it again, finds nothing and
; takes the registers back.
tick:       in      a,(VDPC)
            rlca
            ret     nc                  ; not the vertical blank
            ld      hl,(MREGS)
            ld      a,h
            or      l
            jr      z,.play
            call    setregs
            ld      hl,0
            ld      (MREGS),hl
.play:      ld      hl,(snd_call_go + 1) ; the sound routine for this machine's sound chips
            jp      (hl)

; A = bits 0 ESC, 1 space, 2 cursor up, 3 cursor down, from the keyboard matrix (interrupts are off: no BIOS)
keys:       ld      a,7
            call    row
            ld      b,0
            bit     2,a                 ; ESC
            jr      z,.s
            inc     b
.s:
            ld      a,8
            call    row
            ld      c,a
            bit     0,c                 ; space
            jr      z,.a
            set     1,b
.a:         bit     5,c
            jr      z,.b
            set     2,b
.b:         bit     6,c
            jr      z,.c
            set     3,b
.c:         ld      a,b
            ret
; keyboard row A: A = bits set for the keys that are down
row:        ld      c,a
            in      a,(#AA)
            and     #F0
            or      c
            out     (#AA),a
            in      a,(#A9)
            cpl
            ret

; NZ = the line of the cursor (MCUR 0 turbo, 1 second PSG, 2 invincibility, 3 start level) can be changed
usable:     ld      a,(MCUR)
            or      a
            ret     nz                  ; the second PSG (found or not) and invincibility: always
            ld      a,(CPUHAS)
            or      a
            ret
up:         ld      a,(MCUR)
            ld      b,a
.l:         ld      a,(MCUR)
            or      a
            jr      z,.stay
            dec     a
            ld      (MCUR),a
            push    bc
            call    usable
            pop     bc
            jr      z,.l
            ret
.stay:      ld      a,b
            ld      (MCUR),a
            ret
down:       ld      a,(MCUR)
            ld      b,a
.l:         ld      a,(MCUR)
            cp      3
            jr      z,.stay
            inc     a
            ld      (MCUR),a
            push    bc
            call    usable
            pop     bc
            jr      z,.l
            ret
.stay:      ld      a,b
            ld      (MCUR),a
            ret

; space on the line of the cursor
change:     ld      a,(MCUR)
            or      a
            jr      z,turbo
            dec     a
            jr      z,second
            dec     a
            jr      nz,level
            ; ---- invincibility: no, invisible (nothing of the enemy touches the ship), unlimited lives
            ld      a,(GOD)
            inc     a
            cp      3
            jr      c,.s
            xor     a
.s:         ld      (GOD),a
            ld      hl,T_NORMAL
            cp      1
            jr      nz,.w
            ld      hl,T_UNSEEN
.w:         ld      de,gp_test
            ld      bc,5
            ldir
            ret
; ---- the round a new game starts in: 1..8
level:      ld      a,(STARTLV)
            or      a
            jr      nz,.n
            inc     a
.n:         inc     a
            cp      9
            jr      c,.s
            ld      a,1
.s:         ld      (STARTLV),a
            ret
turbo:      ld      a,(TURBOON)
            xor     1
            ld      (TURBOON),a
            ld      b,a
            ld      a,(CPUHAS)
            cp      2
            jr      z,.pana
            ld      a,#C9               ; CHGCPU switches interrupts on: none of ours in the middle of it
            ld      (#FD9A),a
            ld      a,b
            or      #80                 ; 80h Z80, 81h R800 (the lamp follows)
            call    #0180
            di
            ld      a,#C3
            ld      (#FD9A),a
            ret
.pana:      ld      a,b
            xor     1                   ; port 41h: 0 = 5.37 MHz
            ld      (PANAFAST),a
            ret
second:     ld      a,(PSG2ON)
            xor     1
            ld      (PSG2ON),a
            ld      hl,#8000
            jr      z,.set
            ld      hl,#A000
.set:       ld      (snd_call_go + 1),hl
            ld      (pana_snd_go + 1),hl
            ld      hl,REGS2            ; both ways: the second chip silent and its register copy empty
            ld      b,11
.c:         ld      (hl),0
            inc     hl
            djnz    .c
            ld      a,7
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
            ret
; the 5 bytes at gp_test (mx2.asm): the player's part of the collision tests, or "the player is not there"
T_NORMAL:   jp      PCHAIN
            nop
            nop
T_UNSEEN:   ld      a,(#E300)
            or      a
            ret

; ---------------------------------------------------------------- drawing
; HL = pairs (register, value), FFh ends
setregs:    ld      a,(hl)
            cp      #FF
            ret     z
            ld      b,a
            inc     hl
            ld      a,(hl)
            inc     hl
            out     (VDPC),a
            ld      a,b
            or      #80
            out     (VDPC),a
            jr      setregs
; name table 17800h, patterns 14000h, colours 16000h, sprites off at 17B00h
SHOWREGS:   db      2,#5E, 3,#FF, 4,#2B, 10,5, 5,#F6, 11,2, #FF
TITLEREGS:  db      2,#0E, 3,#FF, 4,#03, 10,0, 5,#77, 11,0, 14,0, #FF

; A = R#14, HL = address in that 16 KB, for writing / reading
setw:       out     (VDPC),a
            ld      a,#8E
            out     (VDPC),a
            ld      a,l
            out     (VDPC),a
            ld      a,h
            or      #40
            out     (VDPC),a
            ret
setr:       out     (VDPC),a
            ld      a,#8E
            out     (VDPC),a
            ld      a,l
            out     (VDPC),a
            ld      a,h
            out     (VDPC),a
            nop
            nop
            ret

; the 8 pattern and 8 colour bytes of title tile E of third D -> MBUF
fetch:      ld      l,e
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ld      a,d
            add     a,a
            add     a,a
            add     a,a
            add     a,h
            ld      h,a
            push    hl
            xor     a
            call    setr
            ld      hl,MBUF
            call    .eight
            pop     hl
            set     5,h
            xor     a
            call    setr
            ld      hl,MBUF + 8
.eight:     ld      b,8
.r:         in      a,(VDPD)
            ld      (hl),a
            inc     hl
            nop
            nop
            djnz    .r
            ret

; MBUF -> tile A in all three thirds of page 5
store:      ld      l,a
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ld      c,3
.t:         push    hl
            ld      a,5
            call    setw
            ld      de,MBUF
            call    .eight
            pop     hl
            push    hl
            set     5,h
            ld      a,5
            call    setw
            call    .eight              ; DE goes on: the colours
            pop     hl
            ld      a,h
            add     a,8
            ld      h,a
            dec     c
            jr      nz,.t
            jp      music
.eight:     ld      b,8
.w:         ld      a,(de)
            out     (VDPD),a
            inc     de
            nop
            nop
            djnz    .w
            ret

; the colours in MBUF: whatever is not black becomes colour C (some digits of the font are drawn with the colour behind)
paint:      ld      hl,MBUF + 8
            ld      b,8
.l:         ld      a,(hl)
            and     #0F
            cp      2
            jr      c,.lo
            ld      a,c
.lo:        ld      e,a
            ld      a,(hl)
            rrca
            rrca
            rrca
            rrca
            and     #0F
            cp      2
            jr      c,.hi
            ld      a,c
.hi:        rlca
            rlca
            rlca
            rlca
            or      e
            ld      (hl),a
            inc     hl
            djnz    .l
            ret

maketiles:  ; the font as it is, 20h..5Ah (the dash is only in the lower third, where mx2.asm put it)
            ld      e,#20
.f:         call    getchar
            ld      a,e
            push    de
            call    store
            pop     de
            call    getchar             ; the same, white
            ld      c,15
            push    de
            call    paint
            pop     de
            ld      a,e
            add     a,WHITEOFS
            push    de
            call    store
            pop     de
            inc     e
            ld      a,e
            cp      #5B
            jr      c,.f
            ; A..Z in grey
            ld      e,#41
.g:         push    de
            call    getchar
            ld      c,14
            call    paint
            pop     de
            ld      a,e
            sub     "A" - C_GREY
            push    de
            call    store
            pop     de
            inc     e
            ld      a,e
            cp      #5B
            jr      c,.g
            ; the tiles of the logo
            ld      e,LOGO1
.l:         ld      d,0
            push    de
            call    fetch
            pop     de
            ld      a,e
            push    de
            call    store
            pop     de
            inc     e
            ld      a,e
            cp      LOGO1 + LOGON
            jr      c,.l
            ret
; title tile of character E -> MBUF (keeps DE)
getchar:    push    de
            ld      d,0
            ld      a,e
            cp      #2D
            jr      nz,.n
            ld      d,2
.n:         call    fetch
            pop     de
            ret

; A = row, C = column -> VRAM write address in the name table
at:         ld      l,a
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ld      b,0
            add     hl,bc
            ld      bc,#3800
            add     hl,bc
            ld      a,5
            jp      setw

; HL = text (0 ends), E = colour: written from the address set; HL ends behind the 0
text:       ld      a,(hl)
            inc     hl
            or      a
            ret     z
            call    code
            out     (VDPD),a
            jr      text
; A = character, E = colour -> A = tile code
code:       cp      ">"
            jr      nz,.a
            ld      a,C_ARROW
            ret
.a:         cp      "+"
            jr      nz,.b
            ld      a,C_PLUS
            ret
.b:         cp      " "
            ret     z
            ld      d,a
            ld      a,e
            or      a
            ld      a,d
            ret     z                   ; plain
            dec     e
            jr      z,.w
            inc     e
            cp      "-"
            jr      nz,.l
            ld      a,C_GREY + 26
            ret
.l:         sub     "A" - C_GREY
            ret
.w:         inc     e
            add     a,WHITEOFS
            ret

drawfixed:  ; empty screen, no sprites
            ld      hl,#3800
            ld      a,5
            call    setw
            ld      bc,#0300
.c:         ld      a,C_BLANK
            out     (VDPD),a
            dec     bc
            ld      a,c
            and     #3F
            call    z,music             ; every 64 bytes
            ld      a,b
            or      c
            jp      nz,.c
            ld      hl,#3B00
            ld      a,5
            call    setw
            ld      a,#D0
            out     (VDPD),a
            ; the arrow and the plus
            ld      hl,GLYPHS
            ld      de,MBUF
            ld      bc,16
            ldir
            ld      a,C_ARROW
            call    store
            ld      hl,GLYPHS + 16
            ld      de,MBUF
            ld      bc,16
            ldir
            ld      a,C_PLUS
            call    store
            ; the small v: the V of the title font, two rows lower
            ld      e,"V"
            call    getchar
            ld      a,(MBUF)
            ld      (MBUF + 2),a
            ld      a,(MBUF + 8)
            ld      (MBUF + 10),a
            xor     a
            ld      (MBUF),a
            ld      (MBUF + 1),a
            ld      a,C_SMALLV
            call    store
            ; the grey dash (maketiles made A..Z)
            ld      e,#2D
            call    getchar
            ld      c,14
            call    paint
            ld      a,C_GREY + 26
            call    store
            ; the logo
            ld      hl,LOGOMAP
            ld      a,2
.lr:        push    af
            push    hl
            ld      c,0
            call    at
            pop     hl
            call    music
            ld      b,32
.lc:        ld      a,(hl)
            out     (VDPD),a
            inc     hl
            nop
            djnz    .lc
            pop     af
            inc     a
            cp      7
            jr      c,.lr
            ; the fixed texts
            ld      hl,FIXED
.t:         ld      a,(hl)              ; row, FFh ends
            cp      #FF
            ret     z
            inc     hl
            ld      c,(hl)              ; column
            inc     hl
            ld      e,(hl)              ; colour
            inc     hl
            push    hl
            push    de
            call    at
            pop     de
            pop     hl
            call    text
            call    music
            jr      .t

; the lines that depend on the machine and on the choices, and the arrow
drawvalues: ld      a,(#002D)           ; 1 MSX2, 2 MSX2+, 3 turbo R
            ld      hl,S_MSX2
            cp      2
            jr      c,.gen
            ld      hl,S_MSX2P
            jr      z,.gen
            ld      hl,S_TURBOR
.gen:       ld      a,12
            ld      e,T_WHITE
            call    value
            ld      hl,S_Z80
            ld      a,(TURBOON)
            or      a
            jr      z,.cpu
            ld      hl,S_Z80T
            ld      a,(CPUHAS)
            cp      2
            jr      z,.cpu
            ld      hl,S_R800
.cpu:       ld      a,13
            ld      e,T_WHITE
            call    value
            ld      a,(CPUHAS)
            or      a
            ld      hl,S_NOTFOUND
            ld      e,T_GREY
            jr      z,.tu
            ld      e,T_WHITE
            ld      a,(TURBOON)
            or      a
            ld      hl,S_OFF
            jr      z,.tu
            ld      hl,S_ON
.tu:        ld      a,R_TURBO
            call    value
            ; the second PSG.  Found: YES / NO.  Not found: NOT FOUND / FORCED (use it all the same: a chip that cannot be
            ; read back is not found; without a chip the sound effects are silent)
            ld      a,(PSG2ON)
            or      a
            ld      a,(PSG2HAS)         ; (the flags stay: PSG2ON)
            jr      z,.poff
            or      a
            ld      hl,S_YES
            jr      nz,.ps
            ld      hl,S_FORCED
            jr      .ps
.poff:      or      a
            ld      hl,S_NO
            jr      nz,.ps
            ld      hl,S_NOTFOUND
.ps:        ld      e,T_WHITE
            ld      a,R_PSG
            call    value
            ld      a,(GOD)
            ld      hl,S_NO
            or      a
            jr      z,.go
            ld      hl,S_INVIS
            dec     a
            jr      z,.go
            ld      hl,S_LIVES
.go:        ld      a,R_GOD
            ld      e,T_WHITE
            call    value
            ld      a,(STARTLV)
            or      a
            jr      nz,.lv
            inc     a
.lv:        add     a,a                 ; 2 bytes per number in S_LEVELS
            ld      e,a
            ld      d,0
            ld      hl,S_LEVELS - 2
            add     hl,de
            ld      a,R_LEVEL
            ld      e,T_WHITE
            call    value
            ; the arrow in column 0
            ld      b,0
.ar:        push    bc
            ld      a,b
            add     a,R_TURBO
            ld      c,0
            call    at
            pop     bc
            ld      a,(MCUR)
            cp      b
            ld      a,C_ARROW
            jr      z,.a1
            ld      a,C_BLANK
.a1:        out     (VDPD),a
            inc     b
            ld      a,b
            cp      4
            jr      c,.ar
            ret
; row A, from column VALCOL: HL = text, E = colour, blanks to the end of the line
value:      call    music               ; (keeps all registers)
            push    hl
            push    de
            ld      c,VALCOL
            call    at
            pop     de
            pop     hl
            ld      b,32 - VALCOL
.v:         ld      a,(hl)
            or      a
            jr      z,.pad
            inc     hl
            push    de
            call    code
            pop     de
            out     (VDPD),a
            djnz    .v
            ret
.pad:       ld      a,C_BLANK
            out     (VDPD),a
            nop
            djnz    .pad
            ret

GLYPHS:     db      #60,#70,#78,#7C,#78,#70,#60,#00, #90,#90,#90,#90,#90,#90,#90,#90      ; arrow
            db      #00,#00,#18,#7E,#18,#00,#00,#00, #F0,#F0,#F0,#F0,#F0,#F0,#F0,#F0      ; plus
; rows 5..9 of the title screen
LOGOMAP:    INCBIN  "../build/title_logo.bin"
; row, column, colour, text
FIXED:      db      1,28,T_PLAIN,C_SMALLV,"1.0",0
            db      8,5,T_PLAIN,"ENHANCED MSX2 VERSION",0
            db      9,7,T_PLAIN,"BY THE FILE-HUNTER",0
            db      12,2,T_PLAIN,"MSX GENERATION",0
            db      13,2,T_PLAIN,"CPU",0
            db      R_TURBO,2,T_PLAIN,"TURBO",0
            db      R_PSG,2,T_PLAIN,"2ND PSG",0
            db      R_GOD,2,T_PLAIN,"INVINCIBILITY",0
            db      R_LEVEL,2,T_PLAIN,"START ROUND",0
            db      20,5,T_GREY,"CURSOR UP-DOWN  SELECT",0
            db      21,5,T_GREY,"SPACE           CHANGE",0
            db      22,5,T_GREY,"ESC             RETURN",0
            db      6,25,T_PLAIN,"A.I.",0   ; right of the foot of the logo
            db      #FF
S_LEVELS:   db      "1",0,"2",0,"3",0,"4",0,"5",0,"6",0,"7",0,"8",0
S_MSX2:     db      "MSX2",0
S_MSX2P:    db      "MSX2+",0
S_TURBOR:   db      "TURBO-R",0
S_Z80:      db      "Z80 3.58 MHZ",0
S_Z80T:     db      "Z80 5.37 MHZ",0
S_R800:     db      "R800 7.16 MHZ",0
S_NOTFOUND: db      "NOT FOUND",0
S_ON:       db      "ON",0
S_OFF:      db      "OFF",0
S_YES:      db      "YES",0
S_NO:       db      "NO",0
S_FORCED:   db      "FORCED",0
S_INVIS:    db      "INVISIBLE",0
S_LIVES:    db      "UNLIMITED LIVES",0
menu_end:
            ASSERT  menu_end <= #C000
            SAVEBIN "../build/menu.bin", #B000, menu_end - #B000

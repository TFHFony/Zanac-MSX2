; ============================================================================
; The status bar update, in mapper bank 3 at 9000h (page 2 only while it runs: hud_update in mx2.asm switches the bank, with
; interrupts off).  Everything it calls is in RAM; ROM and RAM run at the same speed on an MSX, and here the code has room to be
; unrolled.  Same video memory and variables as the version in RAM before (hudtest.py, against snapshot speed5-objecten):
;  * a new pair tile is written one table set at a time, with the VRAM address set directly (about half the time);
;  * the check which cells of a row need another tile, the compare of a row that was read and of two pair rows are unrolled.
; The symbols of mx2.asm come from build/hudsyms.inc (build.py).
; ============================================================================
            DEVICE  NOSLOT64K
            INCLUDE "../build/hudsyms.inc"
            ORG     #9000
            jp      hud_step            ; 9000h
            jp      hud_draw            ; 9003h

; the status bar update, then the step of the pool change of the last fortress (swap.asm, in this page)
hud_step:   call    hud_update
            jp      #B800

hud_update:
            ld      a,(GENLEFT)         ; FFh: entering ring mode, everything at once
            cp      #FF
            ld      a,#FF
            jr      z,.budget
            ld      a,(HUDBAR)          ; the interrupt that redraws the status bar has enough to do
            or      a
            ret     nz
            IFDEF   HUDROWS
            ld      a,HUDROWS           ; (option: 2 = as up to speed6)
            ELSE
            ld      a,1                 ; one status bar row a frame
            ENDIF
.budget:    ld      (ROWLEFT),a
            xor     a
            ld      (HUDDIRTY),a
            ; rows the game wrote: read columns 24..31 of the old name table, a changed row dirties its own pair row and the next.
            ; (24 + 25 flags are looked at every time something changed: as cheaply as it goes, eight at a time first)
            ld      hl,HROW
            ld      c,3
.g:         ld      a,(hl)
            DUP     7
            inc     l
            or      (hl)
            EDUP
            jr      z,.gn
            ld      a,l
            sub     7
            ld      l,a
            ld      b,8
.gr:        ld      a,(hl)
            or      a
            call    nz,hud_rowrd
            inc     l
            djnz    .gr
            dec     l
.gn:        inc     l
            dec     c
            jr      nz,.g
            ld      hl,PCDIRTY
            ld      c,25
.q:         ld      a,(hl)
            or      a
            jr      nz,.dirty
.nq:        inc     l
            dec     c
            jr      nz,.q
            jr      .end
.dirty:     ld      a,(ROWLEFT)
            or      a
            jr      z,.later
            dec     a
            ld      (ROWLEFT),a
            ld      (hl),0
            ld      a,l
            sub     PCDIRTY & #FF
            ld      (QNR),a
            push    bc
            push    hl
            call    pair_row
            pop     hl
            ld      a,(POSTPONE)
            or      a
            jr      z,.built
            ld      (hl),1              ; this row and the others: in a later interrupt
            pop     bc
.later:     ld      a,1
            ld      (HUDDIRTY),a
            jr      .end
.built:     push    hl
            call    same_flags
            ld      a,(GLAST)
            inc     a
            ld      a,(QNR)
            call    nz,hud_row_out
            pop     hl
            pop     bc
            jr      .nq
.end:       ld      a,1                 ; one new tile per interrupt from now on
            ld      (GENLEFT),a
            ret

; HL -> flag of status bar row (L - HROW): the game wrote it.  Keeps BC HL.
hud_rowrd:  ld      (hl),0
            push    hl
            push    bc
            ld      a,l
            sub     HROW & #FF
            ld      b,a                 ; row
            ld      l,a
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ld      de,#3818
            add     hl,de
            xor     a
            call    vsetr
            ld      hl,HUDN
            push    bc
            ld      b,8
            call    rd_block
            pop     bc
            ld      l,b
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ld      de,HUDC
            add     hl,de
            ld      c,0                 ; C = changed
            MACRO   CMPCELL N
            ld      a,(HUDN + N)
            cp      (hl)
            jr      z,.same
            ld      (hl),a
            ld      c,1
.same:
            ENDM
            CMPCELL 0
            inc     l
            CMPCELL 1
            inc     l
            CMPCELL 2
            inc     l
            CMPCELL 3
            inc     l
            CMPCELL 4
            inc     l
            CMPCELL 5
            inc     l
            CMPCELL 6
            inc     l
            CMPCELL 7
            ld      a,c
            or      a
            jr      z,.x
            ld      a,b
            cp      21                  ; the row of the countdown
            jr      nz,.nt
            ld      a,#FF
            ld      (TIMERV),a
            ld      a,b
.nt:        add     a,PCDIRTY & #FF
            ld      l,a
            ld      h,PCDIRTY >> 8
            ld      (hl),1
            inc     l
            ld      (hl),1
.x:         pop     bc
            pop     hl
            ret

; HSAME for row QNR and the row below it
same_flags: ld      a,(QNR)
            call    .one
            ld      a,(QNR)
            inc     a
.one:       cp      25
            ret     nc
            ld      e,a
            ld      d,0
            ld      hl,HSAME
            add     hl,de
            ld      (hl),0
            or      a
            ret     z
            push    hl
            ld      l,a
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ld      de,PCT
            add     hl,de
            ld      d,h
            ld      e,l                 ; DE = the row
            ld      bc,-8
            add     hl,bc               ; HL = the row above
            DUP     7
            ld      a,(de)
            cp      (hl)
            jr      nz,.no
            inc     l                   ; PCT: 25 x 8 bytes from a page boundary + 80h, a row never crosses a page
            inc     e
            EDUP
            ld      a,(de)
            cp      (hl)
            jr      nz,.no
            pop     hl
            ld      (hl),1
            ret
.no:        pop     hl
            ret

; pair codes of status bar row QNR: upper cell = status bar row QNR-1, own cell = row QNR (blank outside).  A cell whose pair
; is the one its tile shows already keeps that tile: when the game writes a row, usually only one or two cells are really new.
            ; 8 cells of status bar row A (any other number: blanks) to DE
            MACRO   CELLS8
            cp      24
            jr      nc,.blank
            add     a,a
            add     a,a
            add     a,a
            ld      l,a                 ; HUDC is page aligned, 24 rows of 8
            ld      h,HUDC >> 8
            DUP     8
            ldi
            EDUP
            jp      .done
.blank:     ld      a,BLANK
            DUP     7
            ld      (de),a
            inc     e
            EDUP
            ld      (de),a
            inc     e
.done:
            ENDM
            ; cell N of the row: C collects, from bit 7 down, "needs a tile"
            MACRO   CHECK N
            ld      a,(TMPROW + N)
            ld      l,a
            ld      h,CODEIDX >> 8
            ld      a,(hl)
            cp      #FF
            jr      z,.new
            ld      l,a                 ; pool index
            ld      h,KEYA >> 8
            ld      a,(CELLS + N)
            cp      (hl)
            jr      nz,.old
            inc     h                   ; KEYC
            ld      a,(CELLS + 8 + N)
            cp      (hl)
            jr      nz,.old
            or      a                   ; the same pair: the cell keeps its tile (and its count)
            jp      .bit
.old:       ld      h,CNT >> 8          ; another pair: give the tile up now, a new one may use it
            dec     (hl)
.new:       scf
.bit:       rl      c
            ENDM
            ; cell N gets its tile, when bit 7 of A says so
            MACRO   BUILD N
            add     a,a
            jr      nc,.nb
            push    af
            ld      a,(CELLS + N)
            ld      d,a
            ld      a,(CELLS + 8 + N)
            ld      e,a
            call    get_pair
            ld      (TMPROW + N),a
            ld      a,(POSTPONE)
            or      a
            ld      hl,TMPROW + N + 1
            ld      b,7 - N
            jp      nz,pair_row.undo
            pop     af
.nb:
            ENDM

pair_row:   xor     a
            ld      (POSTPONE),a
            ld      (KEEPING),a
            ld      de,CELLS            ; (16-aligned) the upper cells, then the own cells
            ld      a,(QNR)
            dec     a
            CELLS8
            ld      a,(QNR)
            CELLS8
            call    pct_row             ; HL -> the codes shown
            ld      de,TMPROW           ; the new row starts as the old one
            DUP     8
            ldi
            EDUP
            CHECK   0
            CHECK   1
            CHECK   2
            CHECK   3
            CHECK   4
            CHECK   5
            CHECK   6
            CHECK   7
            ld      a,c
            ld      (CHG),a             ; bit 7 = cell 0, set = needs a tile
            or      a
            ret     z
            ld      a,1
            ld      (KEEPING),a         ; some cells keep their tiles
            ld      a,c
.go:        BUILD   0
            BUILD   1
            BUILD   2
            BUILD   3
            BUILD   4
            BUILD   5
            BUILD   6
            BUILD   7
            call    pct_row
            ex      de,hl
            ld      hl,TMPROW
            DUP     8
            ldi
            EDUP
            ret
            ; no new tile allowed any more: the new row is not used (yet).  This cell got a blank code (not in the pool), the
            ; changed cells after it get one too: then the whole new row is given back and the shown row takes its tiles again.
            ; HL -> the next cell in TMPROW, B = cells after this one
.undo:      pop     af                  ; the bits of the cells after this one, from bit 7 down
            inc     b
            jr      .ue
.u:         add     a,a
            jr      nc,.un
            ld      (hl),BLANK
.un:        inc     hl
.ue:        djnz    .u
            ld      hl,TMPROW
            call    release
            call    pct_row
            call    acquire
            ld      a,(POSTPONE)
            cp      2
            ret     nz
            ; no free tile while some cells keep theirs (the pool is nearly full at times): the whole row again, the way that
            ; frees all of its tiles first
            call    pct_row
            call    release
            xor     a
            ld      (POSTPONE),a
            ld      (KEEPING),a
            dec     a                   ; every cell needs its tile again
            jp      .go

; HL = pair codes of status bar row QNR
pct_row:    ld      a,(QNR)
            ld      l,a
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ld      de,PCT
            add     hl,de
            ret

; the 8 tile codes at HL are used once more
acquire:    ld      b,8
.r:         ld      e,(hl)
            inc     hl
            ld      d,CODEIDX >> 8
            ld      a,(de)
            cp      #FF
            jr      z,.n
            ld      e,a
            ld      d,CNT >> 8
            ld      a,(de)
            inc     a
            ld      (de),a
.n:         djnz    .r
            ret

; the 8 tile codes at HL are used one time less
release:    ld      b,8
.r:         ld      e,(hl)
            inc     hl
            ld      d,CODEIDX >> 8
            ld      a,(de)
            cp      #FF
            jr      z,.n
            ld      e,a
            ld      d,CNT >> 8
            ld      a,(de)
            dec     a
            ld      (de),a
.n:         djnz    .r
            ret

; D = upper cell, E = own cell -> A = pool code showing that pair (made on first use; counted in CNT).  When it would have to
; be made and no new tile is allowed in this interrupt: POSTPONE is set and A = blank.
get_pair:   call    hash
.probe:     ld      a,(hl)
            or      a
            jr      z,.miss
            dec     a
            push    hl
            ld      l,a
            ld      h,KEYA >> 8
            ld      a,(hl)
            cp      d
            jr      nz,.next
            inc     h
            ld      a,(hl)
            cp      e
            jr      nz,.next
            ld      a,l
            pop     hl
            jp      take
.next:      pop     hl
            inc     l
            jr      .probe
.miss:      ld      a,(GENLEFT)
            or      a
            jr      nz,.may
            inc     a
            ld      (POSTPONE),a
            ld      a,BLANK
            ret
.may:       cp      #FF
            jr      z,.go
            dec     a
            ld      (GENLEFT),a
.go:        ; a pool index that no status bar cell uses, looking on from the last one
            ld      a,(POOLN)
            ld      b,a
            ld      c,a
            ld      a,(CURSOR)
.s:         inc     a
            cp      c
            jr      c,.s1
            xor     a
.s1:        ld      l,a
            ld      h,CNT >> 8
            bit     7,(hl)
            inc     (hl)
            dec     (hl)
            jr      z,.found
            djnz    .s
            call    nofree              ; (does not come back when the row being built can free more tiles itself)
            ld      b,a                 ; none free.  While a text has borrowed codes: it gives them back (the game's own text
            ld      a,(TXR)             ; goes into the ring and the scroll holds)
            inc     a
            ld      a,b
            jr      z,.full
            push    de
            call    txt_leave
            pop     de
            jr      .go
.full:      ld      b,a
            ld      a,(#D03A)           ; RSW: a round change is working on the pool: wait for slots instead of taking one
            or      a
            ld      a,b
            jr      z,.steal
            ld      a,1
            ld      (POSTPONE),a
            ld      a,BLANK
            ret
.steal:     inc     a                   ; all in use (more pairs on the screen than the pool holds, not seen): take the next
            cp      c
            jr      c,.f2
            xor     a
.f2:        ld      l,a
            bit     7,(hl)              ; (but never one that the text has borrowed)
            jr      nz,.steal
.found:     ld      (CURSOR),a
            ld      c,a
            add     a,USED & #FF
            ld      l,a
            ld      h,USED >> 8
            ld      a,(hl)
            ld      (hl),1
            or      a
            call    nz,unhash           ; it showed another pair: out of the hash table
            call    hash
.f:         ld      a,(hl)
            or      a
            jr      z,.put
            inc     l
            jr      .f
.put:       ld      a,c
            inc     a
            ld      (hl),a              ; hash entry = index + 1
            ld      l,c
            ld      h,KEYA >> 8
            ld      (hl),d
            inc     h
            ld      (hl),e
            ld      a,c
            call    poolcode
            push    bc
            call    generate
            pop     bc
            ld      a,c
; A = pool index: one more use -> A = its tile code
take:       ld      l,a
            ld      h,CNT >> 8
            inc     (hl)
            jp      poolcode

; get_pair found no free tile.  Keeps A.  While pair_row keeps tiles for unchanged cells: back to pair_row instead, with
; POSTPONE = 2 (and the new tile that was allowed is allowed again).
nofree:     push    af
            ld      a,(KEEPING)
            or      a
            jr      z,.on
            pop     af
            pop     hl                  ; the return into get_pair
            ld      a,(GENLEFT)
            cp      #FF
            jr      z,.p
            inc     a
            ld      (GENLEFT),a
.p:         ld      a,2
            ld      (POSTPONE),a
            ld      a,BLANK
            ret
.on:        pop     af
            ret

; A = pool code, D = upper cell, E = own cell: the pattern and colour of the pair in all 8 table sets.  The two tiles come from
; the copy of the original tiles (patterns C800h, colours D000h); their patterns are read to BUF, the colours to B16 (upper
; tile, own tile).  Table set f shows the lines 8-f .. 15-f of the two.  Keeps DE.  Changes AF BC HL.
generate:   push    de
            ld      l,a
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ld      (GADDR),hl
            ld      c,VDPD
            ld      a,3                 ; R#14 = 3 for all four reads
            out     (VDPC),a
            ld      a,#8E
            out     (VDPC),a
            ; tile code in R, to HL: 16 bytes of it from its pattern and its colour
            MACRO   SRC R, TO, HIGH
            ld      l,R
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ld      a,l
            out     (VDPC),a
            ld      a,h
            add     a,HIGH
            out     (VDPC),a
            ld      hl,TO               ; (time for the first read)
            push    af
            pop     af
            DUP     8
            ini
            EDUP
            ENDM
            SRC     d, BUF, #08
            SRC     e, BUF + 8, #08
            SRC     d, B16, #10
            SRC     e, B16 + 8, #10
            ld      a,(GADDR)
            ld      e,a                 ; low address byte, the same in patterns and colours of every set
            ld      a,(GADDR + 1)
            or      #40
            ld      d,a                 ; high byte of the pattern address (with the write bit)
            ; table set F: R#14 = F, 8 pattern bytes, 8 colour bytes
            MACRO   SET8 F
            ld      a,F
            out     (VDPC),a
            ld      a,#8E
            out     (VDPC),a
            ld      a,e
            out     (VDPC),a
            ld      a,d
            out     (VDPC),a
            ld      hl,BUF + 8 - F
            nop
            DUP     8
            outi
            EDUP
            ld      a,e
            out     (VDPC),a
            ld      a,d
            or      #20
            out     (VDPC),a
            ld      hl,B16 + 8 - F
            nop
            DUP     8
            outi
            EDUP
            ENDM
            SET8    0
            SET8    1
            SET8    2
            SET8    3
            SET8    4
            SET8    5
            SET8    6
            SET8    7
            pop     de
            ret

; write the pair codes of status bar row A (0..24) at ring row GLAST + A
hud_row_out:
            push    af
            ld      l,a
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ld      de,PCT
            add     hl,de
            ex      de,hl
            pop     af
            ld      hl,GLAST
            add     a,(hl)
            ld      c,24
            call    ringaddr
            ld      a,1
            call    vsetw
            ex      de,hl
            ld      b,8
            jp      wr_block

; ---------------------------------------------------------------- the status bar at its new ring rows (from hud_move, mx2.asm):
; 25 rows of 8 name table bytes, each from PCT.  After a move by one row (the usual case) a row equal to the row above it is
; already there (HSAME) and is passed over; that case is unrolled.  Registers on return as the loop before it left them.
            ; DE = ring address of the row: its 8 bytes from HL
            MACRO   HMWRITE
            ld      a,e
            out     (VDPC),a
            ld      a,d
            or      #40
            out     (VDPC),a
            nop                         ; (time for the address)
            nop
            DUP     8
            outi
            EDUP
            ENDM
            ; DE = the row below, within the ring
            MACRO   HMNEXT
            ld      a,e
            add     a,32
            ld      e,a
            jr      nc,.nn
            inc     d
            ld      a,d
            cp      (RING >> 8) + 4
            jr      nz,.nn
            ld      d,RING >> 8
.nn:
            ENDM
            MACRO   HMROW N
            ld      a,(HSAME + N)
            or      a
            jr      z,.wr
            ld      hl,PCT + 8 * (N + 1)
            jp      .nx
.wr:        HMWRITE
.nx:        HMNEXT
            ENDM
hud_draw:   ld      a,(GLAST)
            ld      c,24
            call    ringaddr
            ld      a,1
            call    vsetw               ; R#14 = 1 stays for all rows
            ex      de,hl               ; DE = ring address
            ld      hl,PCT
            ld      c,VDPD
            ld      a,(GDELTA1)
            dec     a
            jp      z,.one
            ld      ixl,25              ; any other move: every row (AF' holds the video status of the interrupt)
.all:       HMWRITE
            HMNEXT
            dec     ixl
            jp      nz,.all
            jp      hud_drawn
.one:
_hm         =       0
            DUP     25
            HMROW   _hm
_hm         =       _hm + 1
            EDUP
hud_drawn:  ld      ix,HSAME + 25
            ld      bc,24
            ret
hud3_end:
            ASSERT  hud3_end <= #C000
            SAVEBIN "../build/hud3.bin", #9000, hud3_end - #9000

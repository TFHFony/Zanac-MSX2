; ============================================================================ the credits pages: the engine (bank 2, at 8000h-BFFFh)
; Included at the end of mx2.asm.  It runs with bank 2 in page 2 and interrupts off: from the interrupt (ce_isr) and from the
; game's wait routine (ce_start, ce_tick, ce_off, ce_backup, ce_restore, through ce_call in RAM).
; A page is a block of black cells with the text on it that stays where it is on the screen while the ground scrolls.  With
; R#23 = 8 * g + f the screen row j shows the lower 8 - f lines of the ring row g + j and the upper f lines of the ring row
; g + j + 1; so the ring cell of the text line j holds a PAIR: in table set f the last f lines of the text line j-1, then the
; first 8 - f lines of the text line j.  At 4 pixels a frame f takes two values, x and x xor 4: only those two table sets are
; made (ce_build) when a page starts, from the 16 bytes of every pair (credits.inc).  The ring cells move one ring row every
; 8 pixels (ce_isr), the ground comes back behind them.  The margin of 4 pixels above and below the block shows the real ground
; tiles; the black of the margin is drawn by sprites that stand still on the screen (ce_spr), and the cells under the block hold
; the real ground tile at f' = 0 and their own cells at f' = 4 (ce_pads).
CODE0       EQU     #B0                 ; the first tile code of the pairs: the logo tiles (the logo page restores them)
CEGAP       EQU     80                  ; ticks between two pages
CESHOW      EQU     400                 ; ticks of a page

; the first call of a page group: find the page from the rows of the group (SMASK)
ce_start:   call    ce_hide
            xor     a
            ld      (CES),a             ; signature = sum of row * width
            ld      hl,SMASK
            ld      e,0                 ; row
.r:         ld      a,(hl)
            or      a
            jr      z,.n
            ld      a,e
            or      a
            jr      z,.n                ; (row 0 weighs 0)
            push    hl
            ld      bc,24
            add     hl,bc
            ld      a,(hl)              ; end column
            pop     hl
            sub     (hl)                ; width
            ld      d,a
            ld      b,e
.m:         ld      a,(CES)
            add     a,d
            ld      (CES),a
            djnz    .m
.n:         inc     hl
            inc     e
            ld      a,e
            cp      24
            jr      nz,.r
            ld      a,(CES)
            ld      hl,cr_tab
            ld      b,(cr_tab_end - cr_tab) / 3
.f:         cp      (hl)
            jr      z,.found
            inc     hl
            inc     hl
            inc     hl
            djnz    .f
            ld      a,4                 ; a page that we do not know: only wait
            ld      hl,0
            ld      (CESPP),hl
            jr      .set
.found:     inc     hl
            ld      e,(hl)
            inc     hl
            ld      d,(hl)
            ld      (CEPTR),de
            ex      de,hl
            ld      a,(hl)
            ld      (CEN),a
            inc     hl
            ld      e,(hl)
            inc     hl
            ld      d,(hl)
            ld      (CECEL),de
            inc     hl
            ld      e,(hl)
            inc     hl
            ld      d,(hl)
            ld      (CESPP),de
            call    ce_sprpat
            ld      a,1
.set:       ld      (CEST),a
            ld      hl,SMASK            ; the group is not shown by the game: its rows are not needed any more
            ld      b,48
            xor     a
.z:         ld      (hl),a
            inc     hl
            djnz    .z
            ld      (CEV),a
            ld      (CEON),a
            ld      (CEBLD),a
            ld      (CEBI),a
            ld      h,a
            ld      l,a
            ld      (CETIM),hl
            inc     a
            ld      (CEACT),a
            ret

; every tick of the game while the page is there: make the tiles, count the time.  A = 0 when the page and its gap are over.
ce_tick:    ld      a,(CEST)
            cp      1
            jr      z,.show
            ld      hl,(CETIM)
            inc     hl
            ld      (CETIM),hl
            cp      4
            jr      z,.dummy
            ld      de,CEGAP
            jr      .cmp
.dummy:     ld      de,CESHOW + CEGAP
.cmp:       or      a
            sbc     hl,de
            jr      c,.more
            call    ce_off
            xor     a
            ret
.more:      ld      a,1
            ret
.show:      ld      a,(CEV)
            or      a
            jr      nz,.vis
            ld      a,(RSPEED)          ; the tiles are made when the ground has its speed (the phase is known then)
            ld      hl,RTARGET
            cp      (hl)
            jr      nz,.more
            ld      a,(CEBLD)
            or      a
            jr      nz,.chunk
            ld      a,(CEREQ)
            ld      (CEPA),a
            xor     a
            ld      (CEBI),a
            inc     a
            ld      (CEBLD),a
.chunk:     call    ce_build
            jr      .more
.vis:       ld      a,(CEON)
            or      a
            jr      z,.more             ; (the interrupt puts the cells in)
            ld      hl,(CETIM)
            inc     hl
            ld      (CETIM),hl
            ld      de,CESHOW
            or      a
            sbc     hl,de
            jr      c,.more
            call    ce_hide
            xor     a
            ld      (CEV),a
            ld      h,a
            ld      l,a
            ld      (CETIM),hl
            ld      a,2
            ld      (CEST),a
            jr      .more

; no page: cells away, the engine off
ce_off:     call    ce_hide
            xor     a
            ld      (CEACT),a
            ld      (CEST),a
            ld      (CEV),a
            ld      (CEBLD),a
            ret

; in the interrupt, R#23 is set.  OFF = 8 * g + f.
ce_isr:     ld      a,(OFF)
            and     7
            ld      d,a                 ; D = f
            ld      a,(CEV)
            or      a
            jr      nz,.valid
            ld      a,d
            ld      (CEREQ),a
            ret
.valid:     ld      a,(CEPA)
            cp      d
            jr      z,.ok
            xor     4
            cp      d
            jr      z,.ok
            call    ce_hide             ; the phase changed (a frame was late): new tiles for the new phase
            xor     a
            ld      (CEV),a
            ld      (CEBLD),a
            ld      a,d
            ld      (CEREQ),a
            ret
.ok:        ld      a,(OFF)
            rrca
            rrca
            rrca
            and     31
            ld      e,a                 ; E = g
            ld      a,(CEON)
            or      a
            jr      z,.place
            push    de
            call    ce_spr              ; (the cells are in the ring: the sprites of the margins)
            pop     de
            ld      a,(CELOGG)
            cp      e
            jp      z,ce_pads
            sub     e
            and     31
            cp      1
            jr      nz,.far
            push    de
            call    ce_trim             ; one ring row on: the old cells where the new ones do not come
            pop     de
            ld      a,e
            jr      ce_place
.far:       push    de
            call    ce_hide
            pop     de
.place:     ld      a,e

; all rows of the page at the ring rows of g = A
ce_place:   ld      (CELOGG),a
            ld      a,1
            ld      (CELOGO),a
            ld      (CEON),a
            ld      hl,(CECEL)
            ld      a,(CELOGG)
            add     a,(hl)              ; + the first screen row of the cells
            inc     hl
            ld      d,a                 ; D = ring row
            ld      e,(hl)              ; E = rows
            inc     hl
            push    hl
            pop     ix
.r:         ld      a,d
            ld      c,(ix+0)
            call    ringaddr
            ld      a,1
            call    vsetw
            ld      b,(ix+1)
            push    ix
            pop     hl
            ld      bc,6
            ld      a,(ix+1)            ; (B = the cells again after the sum)
            add     hl,bc
            ld      b,a
            ld      c,VDPD
.o:         outi
            jp      nz,.o
            ld      bc,ROWLEN
            add     ix,bc
            inc     d
            dec     e
            jr      nz,.r
            jp      ce_pads

; the old cells that the new ones (one ring row on) do not cover: the ground back
ce_trim:    ld      hl,(CECEL)
            ld      a,(CELOGG)
            add     a,(hl)
            inc     hl
            ld      d,a
            ld      e,(hl)
            inc     hl
            push    hl
            pop     ix
.t:         ld      a,e
            cp      1
            jr      z,.restore          ; the last row: no new cells at its ring row
            ld      a,(ix+ROWLEN)       ; the cells that come to this ring row: first column
            cp      (ix+0)
            jr      c,.c1
            jr      z,.c1
            jr      .restore            ; (they start right of the old ones)
.c1:        ld      a,(ix+ROWLEN)
            add     a,(ix+ROWLEN+1)
            ld      b,a                 ; their end column
            ld      a,(ix+0)
            add     a,(ix+1)
            cp      b
            jr      c,.next
            jr      z,.next
.restore:   ld      c,(ix+0)
            ld      b,(ix+1)
            call    ce_ground
.next:      ld      bc,ROWLEN
            add     ix,bc
            inc     d
            dec     e
            jr      nz,.t
            ret

; cells away, the ground back (they are in the ring at CELOGG)
ce_hide:    ld      a,(CEON)
            or      a
            ret     z
            xor     a
            ld      (CEON),a
            ld      (CELOGO),a
            ld      hl,(CECEL)
            ld      a,(CELOGG)
            add     a,(hl)
            inc     hl
            ld      d,a
            ld      e,(hl)
            inc     hl
            push    hl
            pop     ix
.r:         ld      c,(ix+0)
            ld      b,(ix+1)
            call    ce_ground
            ld      bc,ROWLEN
            add     ix,bc
            inc     d
            dec     e
            jr      nz,.r
            ret

; D = ring row, C = first column, B = cells: the map tiles back into the ring
ce_ground:  push    de
            push    bc
            ld      a,d
            and     31
            ld      e,a                 ; E = ring row
            ld      hl,LATSPOS
            sub     (hl)
            and     31
            cp      24
            jr      nc,.x               ; (not a row of the map on the screen)
            call    rowptr              ; HL = the map row
            pop     bc
            push    bc
            ld      a,c
            add     a,l
            ld      l,a
            jr      nc,.n
            inc     h
.n:         push    hl
            ld      a,e
            call    ringaddr            ; (C = column)
            ld      a,1
            call    vsetw
            pop     hl
            pop     bc
            ld      c,VDPD
.o:         outi
            jp      nz,.o
            pop     de
            ret
.x:         pop     bc
            pop     de
            ret

; 8 of the tiles of the page into the two table sets, from CEBI on; the sets are valid when all are done
ce_build:   ld      b,8
.l:         push    bc
            ld      a,(CEBI)
            ld      hl,CEN
            cp      (hl)
            jr      nc,.done
            ld      l,a
            ld      h,0
            ld      e,a
            ld      d,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,de               ; 17 bytes a code: 16 and the flags (bit 0: ground above, bit 1: ground below)
            ld      de,(CEPTR)
            add     hl,de
            ld      de,5
            add     hl,de               ; HL = its 16 bytes (after the page's header: codes, cells, sprites)
            push    hl
            ld      de,16
            add     hl,de
            ld      a,(hl)
            ld      (CEFL),a
            pop     hl
            ld      a,(CEBI)
            add     a,CODE0
            ld      e,a
            ld      d,0
            sla     e
            rl      d
            sla     e
            rl      d
            sla     e
            rl      d                   ; DE = code * 8
            push    hl
            push    de
            ld      a,(CEPA)
            call    ce_one
            pop     de
            pop     hl
            ld      a,(CEPA)
            xor     4
            call    ce_one
            ld      hl,CEBI
            inc     (hl)
            pop     bc
            djnz    .l
            jr      .chk
.done:      pop     bc
.chk:       ld      a,(CEBI)
            ld      hl,CEN
            cp      (hl)
            ret     c
            ld      a,1
            ld      (CEV),a
            xor     a
            ld      (CEBLD),a
            ret

; table set A: the tile of DE = code * 8 (pattern and colour) from the 16 bytes at HL
ce_one:     ld      (CES),a
            and     4
            ld      (CEFP),a            ; f' = 0 or 4: the lines of the text that this set shows (see above)
            push    hl
            push    de
            ex      de,hl
            ld      a,(CES)
            call    vsetw
            pop     de
            pop     hl
            push    de
            ld      a,(CEFP)
            ld      b,a
            or      a
            jr      nz,.a
            ld      de,8
            add     hl,de
            jr      .b
.a:         ld      a,8
            sub     b
            ld      e,a
            ld      d,0
            add     hl,de               ; the last f' lines of the line above
            ld      c,VDPD
            otir
.b:         ld      a,(CEFP)
            ld      b,a
            ld      a,8
            sub     b
            ld      b,a                 ; the first 8 - f' lines of its own
            ld      c,VDPD
            otir
            pop     hl
            ld      de,#2000
            add     hl,de
            ld      a,(CES)
            call    vsetw
            ld      a,(CEFL)            ; flags: a bit per half of the 16 lines (1 = ground), above lo, above hi, own lo, own hi
            ld      c,a
            ld      a,(CEFP)
            or      a
            ld      a,c
            jr      z,.z
            rrca                        ; f' = 4: halves above hi, own lo
            jr      .s
.z:         rrca                        ; f' = 0: halves own lo, own hi
            rrca
.s:         ld      c,#70
            rrca
            jr      nc,.u
            ld      c,#C2
.u:         ld      d,#70
            rrca
            jr      nc,.l
            ld      d,#C2
.l:         ld      a,c
            ld      b,4
.cu:        out     (VDPD),a
            djnz    .cu
            ld      a,d
            ld      b,4
.cl:        out     (VDPD),a
            djnz    .cl
            ret

; The cells of the foot of the block (the row under the last line, and the notches between a wide and a narrow line): row = c0,
; cells, cells at the left, at the right that change with f' (ml, mr), 1 if there are such cells, -, 14 codes.  At f' = 0 they hold the
; real ground tile (the black half is a sprite), at f' = 4 their own cell (black: both halves that they show are black).
ce_pads:    ld      hl,(CECEL)
            ld      a,(CELOGG)
            add     a,(hl)
            inc     hl
            ld      d,a
            ld      e,(hl)
            inc     hl
            push    hl
            pop     ix
.r:         ld      a,(ix+4)
            or      a
            jr      z,.next
            ld      a,(OFF)
            and     4
            jr      nz,.own
            ld      a,(ix+2)            ; f' = 0: the ground tiles back
            or      a
            jr      z,.gr
            ld      b,a
            ld      c,(ix+0)
            call    ce_ground
.gr:        ld      a,(ix+3)
            or      a
            jr      z,.next
            ld      b,a
            ld      a,(ix+1)
            sub     b
            add     a,(ix+0)
            ld      c,a
            call    ce_ground
            jr      .next
.own:       ld      a,(ix+2)            ; f' = 4: their own cells
            or      a
            jr      z,.or
            ld      b,a
            ld      c,(ix+0)
            ld      a,6
            call    ce_padseg
.or:        ld      a,(ix+3)
            or      a
            jr      z,.next
            ld      b,a
            ld      a,(ix+1)
            sub     b
            ld      l,a
            add     a,(ix+0)
            ld      c,a
            ld      a,l
            add     a,6
            call    ce_padseg
.next:      ld      bc,ROWLEN
            add     ix,bc
            inc     d
            dec     e
            jr      nz,.r
            ret

; D = ring row, C = first column, B = cells, IX + A = their own codes
ce_padseg:  push    ix
            pop     hl
            add     a,l
            ld      l,a
            jr      nc,.n
            inc     h
.n:         push    de
            push    hl
            push    bc
            ld      a,d
            and     31
            call    ringaddr
            ld      a,1
            call    vsetw
            pop     bc
            pop     hl
            ld      c,VDPD
.o:         outi
            jp      nz,.o
            pop     de
            ret

; the sprites of the margins of the page: after the sprites of the game in the table that is going on the screen, 16 x 16, black.
; A sprite is (the half it starts at, x, pattern); its line on the screen is 4 * half - x, with x = the lines that the text is
; off the cell grid (R#23 mod 4); the Y in the table is that line - 1 + R#23, as for the game's own sprites (sat_up).
; A table slot of ours gets the colour 1 (black) in all 16 lines once (the shadow of the game's colours knows it).
ce_spr:     ld      hl,(CESPP)
            ld      a,h
            or      l
            ret     z
            ld      b,(hl)
            inc     hl
            ld      a,b
            or      a
            ret     z
            ld      a,(CEPA)
            and     3
            cpl
            ld      c,a                 ; C = -x - 1
            ld      a,(OFF)
            add     a,c
            ld      c,a                 ; C = OFF - x - 1: Y = 4 * half + C
            push    hl
            ld      a,(#E11F)
            ld      e,a                 ; 4 * the sprites of the game: our first slot
            ld      a,(SBUF)
            add     a,a
            add     a,a
            add     a,#0E
            ld      d,a                 ; DE = the table in page 1 of the video memory
            ex      de,hl
            ld      a,1
            call    vsetw
            pop     hl
.l:         ld      a,(hl)              ; the half it starts at
            inc     hl
            add     a,a
            add     a,a
            add     a,c
            out     (VDPD),a
            ld      a,(hl)
            inc     hl
            out     (VDPD),a
            ld      a,(hl)
            inc     hl
            out     (VDPD),a
            xor     a
            out     (VDPD),a
            djnz    .l
            ld      a,#D8               ; the end of the table
            out     (VDPD),a
            ld      hl,(CESPP)
            ld      b,(hl)
            ld      a,(#E11F)
            rrca
            rrca
            and     #3F
            ld      e,a                 ; E = the first slot of ours
            ld      a,(SBUF)
            add     a,a
            add     a,a
            add     a,a
            add     a,a
            add     a,a
            add     a,CSHAD & #FF
            add     a,e
            ld      l,a
            ld      h,CSHAD >> 8        ; HL = the shadow of that slot's colour
.c:         ld      a,(hl)
            cp      1
            jr      z,.k
            ld      (hl),1
            push    hl
            push    bc
            ld      a,(SBUF)
            add     a,a
            add     a,a
            add     a,#0C
            ld      h,a                 ; colours at 0C00h + 400h * table + 16 * slot (page 1)
            ld      a,e
            add     a,a
            add     a,a
            add     a,a
            add     a,a
            ld      l,a
            ld      a,e
            rrca
            rrca
            rrca
            rrca
            and     15
            add     a,h
            ld      h,a
            ld      a,1
            call    vsetw
            ld      b,16
            ld      a,1
.f:         out     (VDPD),a
            djnz    .f
            pop     bc
            pop     hl
.k:         inc     hl
            inc     e
            djnz    .c
            ret

; the sprite patterns of the page (after its sprites in the data: how many, then 32 bytes each) into the last slots of the pattern
; table (the game does not use them in the credits: ce_backup keeps them)
ce_sprpat:  ld      hl,(CESPP)
            ld      a,h
            or      l
            ret     z
            ld      a,(hl)
            ld      c,a
            add     a,a
            add     a,c                 ; 3 bytes a sprite
            ld      e,a
            ld      d,0
            inc     hl
            add     hl,de
            ld      a,(hl)              ; patterns
            inc     hl
            or      a
            ret     z
            ld      b,a
            push    hl
            ld      l,a                 ; their video memory address: 2000h - 32 * patterns
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ex      de,hl
            ld      hl,#2000
            or      a
            sbc     hl,de
            xor     a
            call    vsetw
            pop     hl
.p:         push    bc
            ld      b,32
            ld      c,VDPD
            otir
            pop     bc
            djnz    .p
            ret

; the 55 logo tiles (patterns, colours of table set 0) to and from a safe place in page 4 of the video memory
ce_backup:  ld      hl,cr_save
            jr      ce_run
ce_restore: ld      hl,cr_load
ce_run:     push    hl
            pop     ix
            ld      e,6
.l:         push    de
            ld      a,(ix+0)
            ld      l,(ix+1)
            ld      h,(ix+2)
            call    vsetr
            ld      b,(ix+6)
            ld      hl,BUF
            call    rd_any
            ld      a,(ix+3)
            ld      l,(ix+4)
            ld      h,(ix+5)
            call    vsetw
            ld      b,(ix+6)
            ld      hl,BUF
            call    wr_any
            ld      de,7
            add     ix,de
            pop     de
            dec     e
            jr      nz,.l
            ret
; source page, source, destination page, destination, bytes (0 = 256): 440 bytes of patterns and 440 of colours
cr_save:    db      0
            dw      #0580
            db      4
            dw      #0C00
            db      0
            db      0
            dw      #0680
            db      4
            dw      #0D00
            db      184
            db      0
            dw      #2580
            db      4
            dw      #0E00
            db      0
            db      0
            dw      #2680
            db      4
            dw      #0F00
            db      184
            db      0                   ; the sprite patterns of the last 12 slots (the margins of the pages use them)
            dw      #1E80
            db      4
            dw      #1000
            db      0
            db      0
            dw      #1F80
            db      4
            dw      #1100
            db      128
cr_load:    db      4
            dw      #0C00
            db      0
            dw      #0580
            db      0
            db      4
            dw      #0D00
            db      0
            dw      #0680
            db      184
            db      4
            dw      #0E00
            db      0
            dw      #2580
            db      0
            db      4
            dw      #0F00
            db      0
            dw      #2680
            db      184
            db      4
            dw      #1000
            db      0
            dw      #1E80
            db      0
            db      4
            dw      #1100
            db      0
            dw      #1F80
            db      128

            INCLUDE "credits.inc"

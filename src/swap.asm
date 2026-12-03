; ============================================================================
; The pool of tile codes of the last fortress of round 8, changed step by step while part 1 is fought.  Mapper bank 3 at B800h,
; called after every status bar update (hud3.asm, same page; interrupts are off).
; Parts 2 and 3 of the fortress draw another map, with tiles that the pool of round 8 borrows.  Changing the pool at once (ring_leave
; and ring_enter) stops picture and sound for half a second.  Instead, while part 1 is on the screen and does not move, the pool is
; turned into pool 10: the codes that neither part 1 nor parts 2 and 3 show (tbits).  A few per frame:
;  * first the codes of pool 10 that are on the map just now are struck off (OKB, a quarter of the map a frame);
;  * slots with other codes die; their status bar pairs move to other slots first (relocate), their tile comes back (restore_slot);
;  * codes of pool 10 that are not in the pool yet get a slot (add_slot), their tile saved at once.
; When that is done, ROUND = 10 and getpool (mx2.asm) keeps pool 10 for parts 2 and 3: nothing happens at the change of parts.  If
; part 1 is beaten before the end, the pool changes at once, as without this file.  If the time runs out, ROUND = FFh: the next
; scroll write sets up the pool of the round again.
; Slot state in CNT: 0 = free, 1..7Fh = status bar cells, 80h = dead (its code is an ordinary tile, original back) or borrowed by a
; text, 81h = dead, original not back yet, 82h = new slot, original not saved yet (never left so).  CODEIDX: pool index, FFh = not a
; pool code, FEh = the code of a dead slot.  A text borrows slots too: while one is there, nothing is done here.
; The work is spread over about two seconds, one kind a frame.
; Changes AF BC DE HL only.
; ============================================================================
            DEVICE  NOSLOT64K
            INCLUDE "../build/swapsyms.inc"
POOLMAX     EQU     112
; one kind of work a frame, little of it: the game has no time to spare in a fight
KMOVE       EQU     6                   ; moves: points a frame (an unused slot that dies 1, a pair that moves 6)
KREST       EQU     2                   ; originals put back in one frame
KTRY        EQU     48                  ; codes tried in one frame for a new slot
QCELLS      EQU     156                 ; map cells looked at in one of the first four frames
T           EQU     10                  ; the pool of the last fortress
RSW         EQU     #D03A               ; 1 = the change is going on
NMOV        EQU     #D03D               ; status bar tiles moved
PHASE       EQU     #D03B               ; 0..3: a quarter of the map; 4, 5, 6: moves, originals, new slots
BUDGET      EQU     #D03C
TRIES       EQU     #D03E               ; codes newslot may still try
OKB         EQU     #D580               ; 32: tbits without the codes on the map
TJ          EQU     #D097               ; slot to look from for a free one
CURI        EQU     #D0A5               ; slot
CURC        EQU     #D0A6               ; its code
JT          EQU     #D0A7               ; target slot
NCUR        EQU     #D0A8               ; next code to try for a new slot, counting down
CURS        EQU     #D0A9               ; table set
CURA        EQU     #D0AA               ; word: code * 8
JC          EQU     #D0AC               ; code of the target
AGAIN       EQU     #D0AD               ; 1 = a pair found no slot: moves goes over the slots once more
CURJ        EQU     #D0AE               ; slot (restore_slot, save_slot)
NDONE       EQU     #D0AF               ; 1 = newslot has tried all codes
MV          EQU     #D0A2               ; slot of the scan in moves
MOVES       EQU     #D570               ; pairs (old code, new code): 4 at most
MAP         EQU     #E800               ; the map in RAM

            ORG     #B800
step:       ld      a,(RSW)
            or      a
            jr      nz,.on
            ; ---- start?  In ring mode with the pool of round 8, part 1 being fought, no text and nothing else going on
            ld      a,(MODE)
            dec     a
            ret     nz
            call    part1
            ret     nz
            ld      a,(#E150)
            cp      #0E                 ; the time is over
            jr      z,.over
            cp      2                   ; the fight: the fortress has arrived and does not move
            ret     nz
            ld      a,(ROUND)
            cp      8
            ret     nz
            call    notext
            ret     nz
            ld      a,255
            ld      (NCUR),a
            xor     a
            ld      (NDONE),a
            ld      (NMOV),a
            ld      (TJ),a
            ld      (MV),a
            ld      (PHASE),a
            ld      (AGAIN),a
            inc     a
            ld      (RSW),a
            ld      hl,tbits
            ld      de,OKB
            ld      bc,32
            ldir
            jp      .keep
.over:      ld      a,(ROUND)           ; time over with pool 10 in place: the map goes on with the tiles of round 8
            cp      T
            ret     nz
            ld      a,#FF
            ld      (ROUND),a
            ret
            ; ---- going on
.on:        ld      a,(MODE)
            dec     a
            jp      nz,.off
            ld      a,(ROUND)
            cp      8
            jr      nz,.off             ; set up again
            call    part1
            jr      nz,.off             ; part 2 already: getpool changes the pool at once
            ld      a,(#E150)
            cp      #0E
            jr      z,.back
            call    notext
            jr      nz,.keep
.run:       ld      a,(PHASE)
            cp      4
            jr      nc,.work
            call    strike
            ld      hl,PHASE
            inc     (hl)
            jr      .keep
.work:      inc     a                   ; the next kind of work next time
            cp      7
            jr      c,.np
            ld      a,4
.np:        ld      (PHASE),a
            dec     a
            cp      4
            jr      nz,.n4
            call    moves
            jr      .keep
.n4:        cp      5
            jr      nz,.n5
            ld      b,KREST
            call    work
            jr      .keep
.n5:        ld      a,KTRY
            ld      (TRIES),a
            call    add_slot
            ld      a,(MV)              ; every slot looked at?
            ld      hl,POOLN
            cp      (hl)
            jr      c,.keep
            ld      a,(AGAIN)
            or      a
            jr      z,.all
            xor     a
            ld      (AGAIN),a
            ld      (MV),a
            jr      .keep
.all:       ld      a,(NDONE)
            or      a
            jr      z,.keep
            ld      hl,CNT
            ld      a,(POOLN)
            ld      c,a
            ld      b,0
            ld      a,#81
            cpir
            jr      z,.keep             ; an original is not back yet
            ld      a,T
            ld      (ROUND),a
.off:       xor     a
            ld      (RSW),a
            jr      .r14
.back:      ld      a,#FF               ; half changed: set the pool up again at the next scroll write
            ld      (ROUND),a
            jr      .off
.keep:      ld      a,1                 ; again after the next status bar update
            ld      (HUDDIRTY),a
.r14:       ld      e,14
            xor     a
            jp      wreg

; Z = round 8, part 1 of the last fortress (kind 10h)
part1:      ld      a,(#E701)
            cp      8
            ret     nz
            ld      a,(#E157)
            and     #1F
            cp      #10
            ret
; Z = no text of ours, no wipe, no logo page
notext:     ld      a,(TXR)
            inc     a
            ret     nz
            ld      a,(TXQ)
            inc     a
            ret     nz
            ld      a,(WIPEBLANK)
            ld      hl,CELOGO
            or      (hl)
            ret

; a new slot for a code of pool 10, its tile saved at once
add_slot:   call    newslot
            ret     c
            push    af
            call    save_slot
            pop     af
            ld      l,a
            ld      h,CNT >> 8
            ld      (hl),0
            ret
; strike off in OKB the codes of a quarter (PHASE) of the map in RAM
strike:     ld      a,(PHASE)
            ld      hl,MAP
            ld      de,QCELLS
            inc     a
.q:         dec     a
            jr      z,.go
            add     hl,de
            jr      .q
.go:        ld      b,QCELLS
.c:         ld      a,(hl)
            inc     hl
            push    hl
            ld      c,a
            rrca
            rrca
            rrca
            and     #1F
            add     a,OKB & #FF
            ld      l,a
            ld      h,OKB >> 8
            ld      a,c
            and     7
            ld      c,a
            ld      a,#80
            jr      z,.m
.s:         rrca
            dec     c
            jr      nz,.s
.m:         cpl
            and     (hl)
            ld      (hl),a
            pop     hl
            djnz    .c
            ret

; A = slot -> A = its code (changes DE HL)
codeof:     ld      hl,(POOLPTR)
            ld      e,a
            ld      d,0
            add     hl,de
            ld      a,(hl)
            ret

; A = code -> carry: the code is in the pool of the whole last fortress (tbits) (changes AF BC DE HL)
isfree:     ld      c,a
            rrca
            rrca
            rrca
            and     #1F
            ld      e,a
            ld      d,0
            ld      hl,OKB
            add     hl,de
            ld      a,c
            and     7
            ld      b,a
            inc     b
            ld      a,(hl)
.r:         rlca
            djnz    .r
            ret

; the slot CURI (code CURC) is dead: its original has to come back
deaden:     ld      a,(CURI)
            ld      c,a
            add     a,USED & #FF
            ld      l,a
            ld      h,USED >> 8
            ld      a,(hl)
            or      a
            jr      z,.nc
            ld      (hl),0
            call    unhash              ; a tile that was kept in the cache: out
.nc:        ld      a,(CURC)
            ld      e,a
            ld      d,CODEIDX >> 8
            ld      a,#FE
            ld      (de),a
            ld      a,(CURI)
            ld      l,a
            ld      h,CNT >> 8
            ld      (hl),#81
            ld      hl,RSW
            set     0,(hl)
            ret

; the slots from MV on that are not of pool 10 die: KMOVE points of them.  The status bar pairs on one move to another slot first.
moves:      ld      a,KMOVE
            ld      (BUDGET),a
.l:         ld      a,(MV)
            ld      hl,POOLN
            cp      (hl)
            jr      nc,.end
            ld      (CURI),a
            ld      l,a
            inc     a
            ld      (MV),a
            ld      h,CNT >> 8
            ld      a,(hl)
            cp      #80
            jr      nc,.l
            ld      a,(CURI)
            call    codeof
            ld      (CURC),a
            call    isfree
            jr      c,.l
            ld      a,(CURI)
            ld      l,a
            ld      h,CNT >> 8
            ld      a,(hl)
            or      a
            jr      nz,.rel
            call    deaden
            ld      hl,BUDGET
            dec     (hl)
            jr      nz,.l
            jr      .end
.rel:       call    relocate            ; (one a frame)
.end:       ld      a,(NMOV)
            or      a
            ret     z
            jp      remap

; a status bar pair of the slot CURI (its code is given up) goes to another slot.  Changes everything.
relocate:   call    get_target
            jp      c,.later
            ld      (JT),a
            ld      c,a
            ld      l,a
            ld      h,CNT >> 8
            push    hl
            ld      a,(CURI)
            ld      l,a
            ld      a,(hl)
            pop     hl
            ld      (hl),a              ; the cells that show it
            ld      a,c
            add     a,USED & #FF
            ld      l,a
            ld      h,USED >> 8
            ld      a,(hl)
            or      a
            jr      z,.nu
            call    unhash              ; the target kept an old tile in the cache: out
.nu:        ld      a,(CURI)
            ld      l,a
            ld      h,KEYA >> 8
            ld      d,(hl)
            inc     h
            ld      e,(hl)              ; D, E = the pair
            ld      c,a
            add     a,USED & #FF
            ld      l,a
            ld      h,USED >> 8
            ld      a,(hl)
            or      a
            jr      z,.nh
            ld      (hl),0
            call    unhash              ; out of the cache under the old slot
.nh:
            ld      a,(JT)
            ld      c,a
            add     a,USED & #FF
            ld      l,a
            ld      h,USED >> 8
            ld      (hl),1
            ld      a,c
            ld      l,a
            ld      h,KEYA >> 8
            ld      (hl),d
            inc     h
            ld      (hl),e
            call    hash
.f:         ld      a,(hl)
            or      a
            jr      z,.put
            inc     l
            jr      .f
.put:       ld      a,c
            inc     a
            ld      (hl),a
            ld      a,c
            push    de
            call    codeof
            pop     de
            ld      (JC),a
            call    generate            ; (keeps DE)
            ld      a,(JC)
            jr      .rec
.later:     ld      a,1                 ; no slot free: this pair on the next round over the slots (the others die first,
            ld      (AGAIN),a           ; which makes room)
            ret
.rec:       ld      c,a
            ld      a,(NMOV)
            cp      4
            jr      nc,.full
            add     a,a
            ld      e,a
            ld      d,0
            ld      hl,MOVES
            add     hl,de
            ld      a,(CURC)
            ld      (hl),a
            inc     hl
            ld      (hl),c
            ld      hl,NMOV
            inc     (hl)
.full:      jp      deaden

; -> A = a slot that a pair can be made in (CNT = its count is set by the caller), carry = none.  A free slot of pool 10, else a
; new one (its original is saved at once).
get_target: xor     a
.l1:        ld      hl,POOLN
            cp      (hl)
            jr      nc,.n1
            ld      (TJ),a
            ld      l,a
            ld      h,CNT >> 8
            ld      a,(hl)
            or      a
            jr      nz,.l1n
            ld      a,(TJ)
            call    codeof
            call    isfree
            jr      nc,.l1n
            ld      a,(TJ)
            ld      c,a
            inc     a
            ld      (TJ),a
            ld      a,c
            or      a
            ret                         ; NC
.l1n:       ld      a,(TJ)
            inc     a
            jr      .l1
.n1:        xor     a
            ld      (TJ),a
            ld      (TRIES),a           ; (256: a slot is needed now)
            call    newslot
            ret     c
            push    af
            call    save_slot           ; (it is going to be borrowed now)
            pop     af
            or      a
            ret

; a new slot for a code that is free and not on the screen -> A = the slot (CNT = 82h), carry = none
newslot:    ld      a,(POOLN)           ; room for it?  (before a code is tried: a code passed over is not tried again)
            cp      POOLMAX
            jr      c,.t
            ld      hl,CNT
            ld      bc,POOLMAX
            ld      a,#80
            cpir
            jr      nz,.no
.t:         ld      a,(NDONE)
            or      a
            jr      nz,.no
            ld      a,(NCUR)
            ld      e,a                 ; E = the code to try
            or      a
            jr      nz,.dec
            ld      a,1
            ld      (NDONE),a
            jr      .try
.dec:       dec     a
            ld      (NCUR),a
.try:       ld      d,CODEIDX >> 8
            ld      a,(de)
            inc     a
            jr      nz,.nxt             ; a pool code or the code of a dead slot
            ld      a,e
            ld      (JC),a
            call    isfree
            jr      nc,.nxt
            ; the slot: a dead one whose original is back is used again for this code, else a new index
            ld      hl,CNT
            ld      a,(POOLN)
            ld      c,a
            ld      b,0
            ld      a,#80
            cpir
            jr      nz,.app
            dec     hl
            ld      c,l
            ld      a,c
            call    codeof
            ld      e,a
            ld      d,CODEIDX >> 8
            ld      a,#FF               ; (its old code is an ordinary code of the ground now)
            ld      (de),a
            jr      .set
.app:       ld      a,(POOLN)
            cp      POOLMAX
            jr      nc,.no
            ld      c,a
            ld      hl,POOLN
            inc     (hl)
.set:       ld      hl,(POOLPTR)
            ld      e,c
            ld      d,0
            add     hl,de
            ld      a,(JC)
            ld      (hl),a
            ld      e,a
            ld      d,CODEIDX >> 8
            ld      a,c
            ld      (de),a
            ld      l,c
            ld      h,CNT >> 8
            ld      (hl),#82
            ld      a,c
            add     a,USED & #FF
            ld      l,a
            ld      h,USED >> 8
            ld      (hl),0
            ld      a,c
            or      a
            ret
.nxt:       ld      hl,TRIES
            dec     (hl)
            jp      nz,.t
.no:        scf
            ret

; the moved tiles: the codes in the status bar's name table bytes, and the rows written again
remap:      ld      hl,BUF
            ld      de,BUF + 1
            ld      bc,255
            ld      (hl),0
            ldir
            ld      hl,MOVES
            ld      a,(NMOV)
            ld      b,a
            ld      d,BUF >> 8
.m:         ld      e,(hl)
            inc     hl
            ld      a,(hl)
            inc     hl
            ld      (de),a
            djnz    .m
            xor     a
            ld      (NMOV),a
            ld      hl,PCT
            ld      c,0                 ; row
.r:         ld      d,BUF >> 8
            ld      b,8
            xor     a
            ld      (CURJ),a
.p:         ld      e,(hl)
            ld      a,(de)
            or      a
            jr      z,.s
            ld      (hl),a
            ld      a,1
            ld      (CURJ),a            ; this row has changed
.s:         inc     hl
            djnz    .p
            ld      a,(CURJ)
            or      a
            jr      z,.nr
            ld      a,(GLAST)
            inc     a
            jr      z,.nr
            push    hl
            push    bc
            ld      a,c
            call    hud_row_out
            pop     bc
            pop     hl
.nr:        inc     c
            ld      a,c
            cp      25
            jr      c,.r
            ret

; ---------------------------------------------------------------- the original of the dead slots comes back, the new ones are saved
; A = slot: its original (SAVEV) goes back into its code, in all 8 table sets
restore_slot:
            ld      (CURJ),a
            ld      l,a
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ld      de,#0800            ; SAVEV
            add     hl,de
            ld      a,2
            call    vsetr
            ld      hl,B16
            ld      b,16
            call    rd_block
            ld      a,(CURJ)
            call    codeof
            call    codeaddr
            ld      (CURA),hl
            xor     a
.s:         ld      (CURS),a
            ld      hl,(CURA)
            call    vsetw
            ld      hl,B16
            ld      b,8
            call    wr_block
            ld      hl,(CURA)
            set     5,h
            ld      a,(CURS)
            call    vsetw
            ld      hl,B16 + 8
            ld      b,8
            call    wr_block
            ld      a,(CURS)
            inc     a
            cp      8
            jr      c,.s
            ret

; A = slot: the original of its code (table set 0) into SAVEV
save_slot:  ld      (CURJ),a
            call    codeof
            ld      de,B16
            call    tileget
            ld      a,(CURJ)
            ld      l,a
            ld      h,0
            add     hl,hl
            add     hl,hl
            add     hl,hl
            add     hl,hl
            ld      de,#0800
            add     hl,de
            ld      a,2
            call    vsetw
            ld      hl,B16
            ld      b,16
            jp      wr_block

; B = how many slots at most (FFh: all).  Restores first, then saves
work:       xor     a
.l:         ld      hl,POOLN
            cp      (hl)
            ret     nc
            ld      (TJ),a
            ld      l,a
            ld      h,CNT >> 8
            ld      a,(hl)
            cp      #81
            jr      z,.re
            cp      #82
            jr      nz,.n
            push    bc
            ld      a,(TJ)
            call    save_slot
            ld      a,(TJ)
            ld      l,a
            ld      h,CNT >> 8
            ld      (hl),0
            pop     bc
            jr      .d
.re:        push    bc
            ld      a,(TJ)
            call    restore_slot
            ld      a,(TJ)
            ld      l,a
            ld      h,CNT >> 8
            ld      (hl),#80
            pop     bc
.d:         djnz    .n
            ret
.n:         ld      a,(TJ)
            inc     a
            jr      .l

tbits:      INCLUDE "tbits.inc"

; ============================================================================ into and out of the black before the end credits
; Called by the video interrupt (through fade_call, fadehooks.asm) while FADE is not 0.  The V9938's palette: the standard one of the
; MSX2 with FLVL taken off every part, one step every 4 frames.  1 = out, 2 = black until the credits scroll (or 17 s, never longer),
; 3 = in.  Changes everything but the shadow registers.
FADE        EQU     #D1EC
FCNT        EQU     #D1ED
FLVL        EQU     #D1EE
FWAIT       EQU     #D1EF
fade_isr:   ld      a,(FADE)
            cp      2
            jr      z,.black
            ld      hl,FCNT
            inc     (hl)
            ld      a,(hl)
            and     3
            ret     nz
            ld      a,(FADE)
            ld      hl,FLVL
            cp      3
            jr      z,.in
            inc     (hl)
            ld      a,(hl)
            cp      7
            jr      c,palette
            ld      a,2
            ld      (FADE),a
            xor     a
            ld      (FCNT),a
            ld      (FWAIT),a
            ld      (CEACT),a           ; (the credits set it when their first page runs)
            ld      a,7
            jr      palette
.in:        dec     (hl)
            ld      a,(hl)
            or      a
            jr      nz,palette
            ld      (FADE),a
            jr      palette
.black:     ld      hl,FCNT
            inc     (hl)
            jr      nz,.t
            ld      hl,FWAIT
            inc     (hl)
            ld      a,(hl)
            cp      4
            jr      nc,.go
.t:         ld      a,(#E701)
            or      a
            ret     nz
            ld      a,(MODE)
            dec     a
            ret     nz
            ld      a,(EBLK)
            or      a
            ret     nz
            ld      a,(CEACT)
            or      a
            ret     z
.go:        ld      a,3
            ld      (FADE),a
            xor     a
            ld      (FCNT),a
            ret
; A = how dark (0..7)
palette:    ld      b,a
            push    bc
            ld      e,16
            xor     a
            call    wreg                ; from colour 0 on
            pop     bc
            ld      a,(7)               ; the VDP's write port (BIOS); the palette port is 2 higher
            add     a,2
            ld      c,a
            ld      hl,msx2pal
            ld      d,16
.col:       ld      a,(hl)              ; red and blue
            inc     hl
            ld      e,a
            and     #70
            rrca
            rrca
            rrca
            rrca
            sub     b
            jr      nc,.r
            xor     a
.r:         add     a,a
            add     a,a
            add     a,a
            add     a,a
            push    af
            ld      a,e
            and     7
            sub     b
            jr      nc,.b
            xor     a
.b:         ld      e,a
            pop     af
            or      e
            out     (c),a
            ld      a,(hl)              ; green
            inc     hl
            sub     b
            jr      nc,.g
            xor     a
.g:         out     (c),a
            dec     d
            jr      nz,.col
            ret
msx2pal:    db      #00,0, #00,0, #11,6, #33,7, #17,1, #27,3, #51,1, #27,6, #71,1, #73,3, #61,6, #64,6, #11,4, #65,2, #55,5, #77,7
swap_end:
            ASSERT  swap_end <= #C000
            SAVEBIN "../build/swap.bin", #B800, swap_end - #B800

; ============================================================================
; Zanac's object routines that run for (nearly) every object in every game tick, rewritten for speed: move, animate and draw
; (4898h with 48DEh and 48F8h) and the collision tests (44D4h, 44EAh, 44F9h with the box test 4560h).
; The code runs from the cartridge, in places of the original ROM that nothing uses any more: the parts replaced earlier (the
; interrupt's sprite upload, the sound routine, the scroll write) and the routines rewritten here.  build.py patches the blocks
; in and points the callers at them.  (The entity loop is ent_loop in mx2.asm.)
; Registers, flags and memory afterwards are exactly those of the original: objtest.py compares every routine.  That includes the other register set, which the box test of the
; original leaves swapped when the second position is F0h or more.
; ============================================================================
            DEVICE  NOSLOT64K
            INCLUDE "../build/objsyms.inc"          ; SATGATE: the sprite Y hook (h_saty.gate in mx2.asm)

STEERA      EQU     #4942               ; steering towards (IX+19) / (IX+20), the original routines
STEERB      EQU     #496B
ANIM        EQU     #4912               ; the animation step
KILL        EQU     #48D0               ; the entity is gone
BOX         EQU     #4560               ; the original box test (used for the third shot, which play hardly uses)
SIZES       EQU     #45C9               ; box offsets by pattern / 2
FLAGE       EQU     #E14E               ; bits: the object at E380h counts
OBJ0        EQU     #E300               ; the player
SHOT1       EQU     #E320
SHOT2       EQU     #E340
SHOT3       EQU     #E360
OBJ4        EQU     #E380
SPRPTR      EQU     #E122               ; the sprite table entry of the next object

; ---------------------------------------------------------------- the box test, 4560h, for the object at a fixed address
; Entry: BC = range 1 and in the other set BC = range 2 (45A0h).  The caller has loaded IY with BASE.  Carry = hit.
; BOXRET: returns.  BOXJMP: goes on behind itself (where the label MISS must be) or to HIT.
            MACRO   BOXRET BASE
            ld      a,(BASE + 3)
            srl     a
            ld      e,a
            ld      d,0
            ld      hl,SIZES
            add     hl,de
            ld      a,(BASE + 1)
            cp      #F0
            ret     nc
            ld      d,a
            ld      e,(hl)
            add     a,e
            cp      b
            jp      nc,.far
            ld      a,d
            add     a,#10
            sub     e
            cp      b
            ccf
            ret     nc
            jr      .second
.far:       cp      c
            ret     nc
.second:    inc     hl
            ld      a,(hl)
            exx
            ld      e,a
            ld      a,(BASE + 2)
            cp      #F0
            ret     nc                  ; (the other register set stays in use: so does the original)
            ld      d,a
            add     a,e
            cp      b
            jp      nc,.far2
            ld      a,d
            add     a,#10
            sub     e
            cp      b
            ccf
            exx
            ret
.far2:      cp      c
            exx
            ret
            ENDM

            MACRO   BOXJMP BASE, MISS, HIT
            ld      a,(BASE + 3)
            srl     a
            ld      e,a
            ld      d,0
            ld      hl,SIZES
            add     hl,de
            ld      a,(BASE + 1)
            cp      #F0
            jr      nc,MISS
            ld      d,a
            ld      e,(hl)
            add     a,e
            cp      b
            jp      nc,.far
            ld      a,d
            add     a,#10
            sub     e
            cp      b
            ccf
            jr      nc,MISS
            jr      .second
.far:       cp      c
            jr      nc,MISS
.second:    inc     hl
            ld      a,(hl)
            exx
            ld      e,a
            ld      a,(BASE + 2)
            cp      #F0
            jr      nc,MISS
            ld      d,a
            add     a,e
            cp      b
            jp      nc,.far2
            ld      a,d
            add     a,#10
            sub     e
            cp      b
            ccf
            exx
            jp      .last
.far2:      cp      c
            exx
.last:      jp      c,HIT
            ENDM                        ; MISS comes right after

; ---------------------------------------------------------------- 44F9h: the object against the three shots (and E380h)
            ORG     #5099
blk5099:
s_chain:    ld      a,(SHOT1)
            cp      #82
            jr      nz,s2
            BOXJMP  SHOT1, s2, hit1
s2:         ld      a,(SHOT2)
            cp      #82
            jr      nz,s3j
            BOXJMP  SHOT2, s3j, hit2
s3j:        jp      s3
end5099:
            ASSERT  end5099 <= #513F
            SAVEBIN "../build/obj_5099.bin", blk5099, end5099 - blk5099

; ---------------------------------------------------------------- the rest of the shot chain, and the player (44EAh)
            ORG     #44D4
blk44D4:
s3:         ld      iy,SHOT3
            ld      a,(SHOT3)
            cp      #82
            jr      nz,s4
            jp      BOX
s4:         ld      a,(FLAGE)
            bit     1,a
            jr      z,none
            ld      iy,OBJ4
            ld      a,(OBJ4)
            cp      #83
            jr      nz,none
            jp      box4
none:       or      a
            ret
hit1:       ld      iy,SHOT1            ; (the carry stays)
            ret
hit2:       ld      iy,SHOT2
            ret
; 44D4h: the object against E380h (when it counts) and the player
g_chain:    ld      a,(FLAGE)
            and     1
            jp      z,GPTEST
            ld      iy,OBJ4
            ld      a,(OBJ4)
            cp      #83
            jp      nz,GPTEST
            call    box4
            ret     c
            jp      GPTEST
end44D4:
            ASSERT  end44D4 <= #453E
            SAVEBIN "../build/obj_44D4.bin", blk44D4, end44D4 - blk44D4

; ---------------------------------------------------------------- 44EAh: the object against the player
            ORG     #9A7D
blk9A7D:
            ASSERT  $ == #9A7D          ; PCHAIN in mx2.asm
p_chain:    ld      a,(OBJ0)
            cp      #81
            jr      nz,.no
            ld      iy,OBJ0
            BOXRET  OBJ0
.no:        or      a
            ret
end9A7D:
            ASSERT  end9A7D <= #9AE4
            SAVEBIN "../build/obj_9A7D.bin", blk9A7D, end9A7D - blk9A7D

            ORG     #43F0
blk43F0:
box4:       BOXRET  OBJ4
end43F0:
            ASSERT  end43F0 <= #444A
            SAVEBIN "../build/obj_43F0.bin", blk43F0, end43F0 - blk43F0

; ---------------------------------------------------------------- 4898h: steer, move, animate and draw the entity at IX
            MACRO   MOVE1                           ; position (IX+1):(IX+6) + speed (IX+9):(IX+8); off the screen: gone
            ld      h,(ix+1)
            ld      l,(ix+6)
            ld      e,(ix+8)
            ld      d,(ix+9)
            add     hl,de
            ld      (ix+1),h
            ld      (ix+6),l
            ld      a,h
            cp      #D0
            jr      nc,upd_kill
            ENDM
            MACRO   MOVE2                           ; position (IX+2):(IX+7) + speed (IX+11):(IX+10)
            ld      h,(ix+2)
            ld      l,(ix+7)
            ld      e,(ix+10)
            ld      d,(ix+11)
            add     hl,de
            ld      (ix+2),h
            ld      (ix+7),l
            ld      a,h
            cp      #D1
            jr      nc,upd_kill
            ENDM

            ORG     #4E7B
blk4E7B:
upd:        ld      a,(ix+12)           ; what this entity does
            cp      3
            jr      nz,upd_other
            MOVE1                       ; 3: move in both directions (the usual case)
            MOVE2
            jp      draw
upd_kill:   call    KILL                ; the rest of the entity's step is skipped, its (empty) sprite still goes out
            jp      draw
upd_other:  cp      1
            jr      nz,upd_gen
            MOVE1
            jp      draw
upd_gen:    or      a
            jp      z,draw
            and     #18
            jr      z,.nosteer
            bit     3,(ix+12)
            call    nz,STEERA
            bit     4,(ix+12)
            call    nz,STEERB
.nosteer:   ld      c,(ix+12)
            bit     0,c
            jr      z,.n1
            MOVE1
.n1:        bit     1,c
            jr      z,.n2
            MOVE2
.n2:        bit     2,c
            call    nz,ANIM
            jp      draw
end4E7B:
            ASSERT  end4E7B <= #4F4A
            SAVEBIN "../build/obj_4E7B.bin", blk4E7B, end4E7B - blk4E7B

; 48B8h: the entity's sprite
            ORG     #48DE
blk48DE:
draw:       ld      hl,(SPRPTR)
            push    ix
            pop     de
            inc     de
            ld      a,(de)
            sub     #11
            ld      (hl),a
            call    SATGATE
            ex      de,hl
            inc     hl
            inc     de
            ld      bc,3
            ldi
            ldi
            ldi
            ld      (SPRPTR),de
            ret
end48DE:
            ASSERT  end48DE <= #4912
            SAVEBIN "../build/obj_48DE.bin", blk48DE, end48DE - blk48DE

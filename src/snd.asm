; ============================================================================
; Zanac's sound routine (4E7Bh..50D1h, without the note reader), rewritten for speed.  This is mapper bank 3: it is in page 2
; (8000h) only during the call from the interrupt (snd_call in mx2.asm), with interrupts off.
; The same sound RAM (E200h-E292h) afterwards and the same writes to the PSG as the original (sndtest.py):
;  * five copies of the channel code, one per channel, with fixed addresses instead of (IX+d) and no calls;
;  * the mixer part once more per PSG channel 0..2;
;  * the note reader (4F4Ah, called now and then) is the original one.  Its "end of the tune" command ends with a jump back into
;    the original routine (4F9Bh); build.py makes that a RET, to the address that is pushed here before the call.
; ============================================================================
READNOTE    EQU     #4F4A               ; IX = channel
ENVPTRS     EQU     #527D               ; envelope pointers, by 2 * envelope number
SNDF        EQU     #E200               ; bit 0 = silence once, bit 1 = sound paused
REGS        EQU     #E201               ; PSG registers 0..10
NOISE       EQU     #E207
MIXER       EQU     #E208
VOLS        EQU     #E209
CHAN        EQU     #E20C               ; 5 channels of 27 bytes
CSIZE       EQU     27
REGS2       EQU     #D1C8               ; as mx2.asm: registers 0..10 of the second PSG
; channel: 0 status, 1 volume, 2 envelope, 3 transpose, 4 envelope speed, 5 PSG channel, 6-7 note data, 8 flags, 9 ticks,
; 10 note length, 12 envelope divider, 14 volume now, 16 sweep speed, 17 sweep count, 18-19 period, 20 fade speed,
; 21 fade count, 22 fade end, 23 sweep shift, 25 noise period, 26 envelope position

            ; the variant for a second PSG at ports 10h/11h (-DPSG2): the sound effects (channels 3 and 4, status bit 6 clear)
            ; go there with a register copy and mixer of their own; the music and the jingles stay as they are
            IFDEF   PSG2
            ORG     #A000
FXON        EQU     1
            ELSE
            ORG     #8000
FXON        EQU     0
            ENDIF
sound:      ld      hl,SNDF
            bit     0,(hl)
            res     0,(hl)
            jp      nz,silence
            bit     1,(hl)
            ret     nz
            ld      a,#B8
            ld      (MIXER),a
            xor     a
            ld      (VOLS),a
            ld      (VOLS + 1),a
            ld      (VOLS + 2),a
            IFDEF   PSG2
            ld      (REGS2 + 8),a
            ld      (REGS2 + 9),a
            ld      (REGS2 + 10),a
            ld      a,#38               ; tone on, noise off, both I/O ports inputs
            ld      (REGS2 + 7),a
            ENDIF
            jp      ch0

; the mixer part for PSG channel N: HL = period, E = status; RG = the register copy it goes to
            MACRO   MIXCH   CHB, PSGN, ORBIT, RG
            bit     1,e
            jr      nz,.noise
            ld      a,(RG + 7)
            or      ORBIT
            jp      .mx
.noise:     ld      a,(CHB + 25)
            ld      (RG + 6),a
            ld      a,(RG + 7)
            and     #FF - (ORBIT)
.mx:        ld      (RG + 7),a
            ld      a,(CHB + 14)
            ld      (RG + 8 + PSGN),a
            ld      (RG + 2 * PSGN),hl
            ENDM

            ; tone, noise and volume into register copy RG (50D2h); A = status
            MACRO   TOMIX   CHB, RG
            ld      e,a                 ; status
            ld      hl,(CHB + 18)
            ld      a,l
            or      h
            jr      nz,.p1
            ld      (CHB + 14),a          ; no period: silent
.p1:        bit     0,e
            jr      nz,.p2
            ld      hl,0                ; no tone
.p2:        ld      a,(CHB + 5)
            or      a
            jp      z,.psg0
            dec     a
            jp      z,.psg1
            ; PSG channel 2: the tunes of the game use 0, 1 or 2 only (sndtest.py)
            MIXCH   CHB, 2, #20, RG
            jp      .done
.psg0:      MIXCH   CHB, 0, #08, RG
            jp      .done
.psg1:      MIXCH   CHB, 1, #10, RG
.done:
            ENDM

            MACRO   CHANNEL CHB, FX
            ld      a,(CHB + 0)
            or      a
            jp      z,.next
            ld      hl,CHB + 12
            dec     (hl)
            jr      nz,.env
            ld      a,(CHB + 4)
            ld      (hl),a
            ld      hl,CHB + 9
            inc     (hl)
            ld      a,(hl)
            inc     hl
            cp      (hl)
            jp      z,.parse
            ; ---- the envelope (5099h): the volume now
.env:       ld      a,(CHB + 2)
            add     a,a
            jr      z,.noenv
            ld      l,a
            ld      h,ENVT >> 8
            ld      c,(hl)
            inc     l
            ld      b,(hl)              ; BC -> envelope
            ld      hl,CHB + 26
            ld      a,(hl)
            inc     (hl)
            ld      l,a
            ld      h,0
            add     hl,bc
            ld      a,(hl)
            or      a
            jp      m,.rep
.val:       cpl
            add     a,16
            ld      c,a
            ld      a,(CHB + 1)
            sub     c
            jr      nc,.vol
            xor     a
            jp      .vol
.rep:       dec     hl                  ; the end of the envelope: the last value again
            ld      a,(CHB + 26)
            dec     a
            ld      (CHB + 26),a
            ld      a,(hl)
            jp      .val
.noenv:     ld      a,(CHB + 1)
.vol:       ld      (CHB + 14),a
            ; ---- the period sweep (4F0Dh)
            ld      a,(CHB + 8)
            rla
            jr      nc,.mix
            ld      a,(CHB + 16)
            ld      hl,CHB + 17
            add     a,(hl)
            ld      (hl),a
            jr      nc,.mix
            ld      a,(CHB + 23)
            or      a
            jr      z,.mix
            ld      hl,(CHB + 18)
            ld      b,h
            ld      c,l
.shift:     srl     b
            rr      c
            dec     a
            jp      nz,.shift
            ld      a,(CHB + 8)
            bit     6,a
            jr      nz,.down
            add     hl,bc
            ld      a,h
            cp      #10
            jr      c,.per
            jr      .zero
.down:      and     a
            sbc     hl,bc
            jr      nc,.per
.zero:      ld      hl,0
.per:       ld      (CHB + 18),hl
            ; ---- tone, noise and volume into the register copy (50D2h)
.mix:       ld      a,(CHB + 0)
            IF FX
            bit     6,a
            jp      z,.fx               ; a sound effect: to the second PSG
            ENDIF
            bit     5,a
            call    nz,wipe
            TOMIX   CHB, REGS
            IF FX
            jp      .fade
.fx:        bit     5,a
            call    nz,wipe2
            TOMIX   CHB, REGS2
            ENDIF
            ; ---- the fade (4ECEh)
.fade:      ld      a,(CHB + 8)
            bit     5,a
            jr      z,.next
            ld      a,(CHB + 20)
            ld      hl,CHB + 21
            add     a,(hl)
            ld      (hl),a
            jr      nc,.next
            ld      a,(CHB + 1)
            ld      hl,CHB + 22
            cp      (hl)
            jr      nz,.dn
            ld      hl,CHB + 8
            set     1,(hl)
            jp      .next
.dn:        dec     a
            ld      (CHB + 1),a
            ld      hl,CHB + 8
            res     1,(hl)
            jp      .next
            ; ---- the next note (rare).  An "end of the tune" command goes on at .stop with the flags from before, and without
            ; envelope, sweep and mixer, as in the original.
.parse:     ld      a,(CHB + 8)
            push    af
            ld      hl,.stop
            push    hl
            ld      ix,CHB
            call    READNOTE
            di                          ; its "play a tune" command ends with EI
            pop     hl
            pop     af
            jp      .env
.stop:      di
            pop     af
            ld      (CHB + 8),a
            jp      .fade
.next:
            ENDM

ch0:        CHANNEL CHAN, 0
ch1:        CHANNEL CHAN + CSIZE, 0
ch2:        CHANNEL CHAN + 2 * CSIZE, 0
ch3:        CHANNEL CHAN + 3 * CSIZE, FXON
ch4:        CHANNEL CHAN + 4 * CSIZE, FXON
; ---- the register copy to the PSG (4EFDh)
            ld      hl,REGS
            ld      c,#A1
            xor     a
            DUP     10
            out     (#A0),a
            outi
            inc     a
            EDUP
            out     (#A0),a
            ld      a,(hl)
            out     (#A1),a
            IFDEF   PSG2
            ld      hl,REGS2
            ld      c,#11
            xor     a
            DUP     10
            out     (#10),a
            outi
            inc     a
            EDUP
            out     (#10),a
            ld      a,(hl)
            out     (#11),a
            ENDIF
            ret
silence:    ld      a,7                 ; 5182h: tone and noise off
            out     (#A0),a
            ld      a,#BF
            out     (#A1),a
            IFDEF   PSG2
            ld      a,7
            out     (#10),a
            ld      a,#3F
            out     (#11),a
            ENDIF
            ret
            IFDEF   PSG2
wipe2:      ld      hl,REGS2 + 7        ; as wipe, for the second PSG
            ld      (hl),#38
            inc     l
            ld      (hl),0
            inc     l
            ld      (hl),0
            inc     l
            ld      (hl),0
            ret
            ENDIF
wipe:       ld      hl,MIXER            ; a channel that takes the PSG for itself: forget the channels before it (keeps A)
            ld      (hl),#B8
            inc     l
            ld      (hl),0
            inc     l
            ld      (hl),0
            inc     l
            ld      (hl),0
            ret
; a page aligned copy of the envelope pointers (build.py)
            ALIGN   256
ENVT:       INCBIN  "../build/envptrs.bin"
snd_end:
            ASSERT  snd_end <= #C000

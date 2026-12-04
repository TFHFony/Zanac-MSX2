; ============================================================================
; From the last fortress to the end credits through black (build.py patches 40E8h, 4105h and 4133h): instead of the sound of a round
; change, the screen wiped to black, a wait with the ship on it and a black gap with a status bar, the whole picture fades to black
; with the palette, everything is made behind it, and the credits' ground fades in when it scrolls, with the ending music.
; These hooks sit in places of the original that nothing uses any more (page 1: always mapped).  The fade itself is fade_isr in
; swap.asm (mapper bank 3), run from the video interrupt.
; ============================================================================
            DEVICE  NOSLOT64K
            INCLUDE "../build/fadesyms.inc"
FADE        EQU     #D1EC               ; 0 = no fade, 1 = fading out, 2 = black, 3 = fading in
FLVL        EQU     #D1EE               ; how dark: 0 = the normal palette, 7 = black

            ORG     #442F
; from the video interrupt (interrupts off) while FADE is not 0
fade_call:  ld      a,3
            ld      (#7000),a
            call    FADEISR
            ld      a,1
            ld      (#7000),a
            ret
; 4133h, instead of the ending music: behind the black it starts when the tiles are made (music_later), not before: it would stutter
fade_music: ld      a,(FADE)
            or      a
            ld      a,#0A
            jp      z,#5189
            jp      H_MUSIC
end442F:    ASSERT  end442F <= #444A
            SAVEBIN "../build/fade_442F.bin", #442F, end442F - #442F

            ORG     #451E
; 40E8h, instead of the sound of the round change.  HL = the new map (E722h).  From round 8 to the map of the ending: fade out and
; wait until it is black (the game's own frame wait).  Every other change: the sound, as before.
fade_out:   ld      a,(#E701)
            cp      8
            jr      nz,.n
            ld      a,h
            cp      #A6                 ; the ending's map is at A6F4h
            jr      nz,.n
            xor     a
            ld      (FLVL),a
            inc     a
            ld      (FADE),a
            ld      b,34                ; 7 steps of 4 frames, and a few
            jp      #5BEC
.n:         ld      a,#0B
            jp      #5189
end451E:    ASSERT  end451E <= #453E
            SAVEBIN "../build/fade_451E.bin", #451E, end451E - #451E

            ORG     #48FD
; 4105h, instead of the wipe to black and the wait of 100 frames: not behind the black
fade_wait:  ld      a,(FADE)
            or      a
            ret     nz
            call    #4177
            ld      b,#64
            jp      #5BEC
; from round_hook (mx2.asm), A = E701h, HL = the new map: Z = the map stream's round change stays as the original's, without a wipe.
; That is so in round 7 (its map loops), and at the end of the stretch behind a warp circle of round 2 (to the map AAEFh): the only
; change of any round where the round xor the high byte of the new map is A8h.
stay:       cp      7
            ret     z
            xor     h
            cp      #A8
            ret
            ASSERT  stay == #490A
end48FD:    ASSERT  end48FD <= #4912
            SAVEBIN "../build/fade_48FD.bin", #48FD, end48FD - #48FD

            ORG     #4F33
; from music_later: the music that was put off.  In the ending its tune, else the music of the round (4163h)
fade_later: ld      a,(#E102)
            and     8
            jp      z,#4163
            ld      a,#0A
            jp      #5189
end4F33:    ASSERT  end4F33 <= #4F40
            SAVEBIN "../build/fade_4F33.bin", #4F33, end4F33 - #4F33

; ---------------------------------------------------------------- the ALC at a round change
; The round change after the fortress of round 7 (and into the ending) goes through 40DAh, which sets the second part of the ALC
; (E132h) to 0 (40D6h) and adds 20h to it (4152h).  The map stream's round change of rounds 1..6 does neither.  Here all those
; changes go through 40DAh too (round_hook, boss_next, time_next set KEEPALC), so both are left out for them.
KEEPALC     EQU     #D1F0               ; word; the high byte tells

            ORG     #4F40
; 40D6h  LD (E132h),A with A = 0
alc_zero:   ld      a,(KEEPALC + 1)
            or      a
            ret     nz
            ld      (#E132),a
            ret
end4F40:    ASSERT  end4F40 <= #4F4A
            SAVEBIN "../build/fade_4F40.bin", #4F40, end4F40 - #4F40

            ORG     #9AC9
; 4152h..415Ch  add 20h to E132h, FFh at most
alc_add:    ld      hl,KEEPALC + 1
            ld      a,(hl)
            ld      (hl),0              ; (this change is done)
            or      a
            ret     nz
            ld      a,(#E132)
            add     a,#20
            jr      nc,.s
            ld      a,#FF
.s:         ld      (#E132),a
            ret
end9AC9:    ASSERT  end9AC9 <= #9AE4
            SAVEBIN "../build/fade_9AC9.bin", #9AC9, end9AC9 - #9AC9

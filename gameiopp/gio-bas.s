; ---------------------------------------------------------------------------
; gio-bas.s - the Game I/O++ API for Applesoft BASIC (ca65)
;
;   *** Preliminary: the calls may still change before the first release. ***
;
; Copyright (c) 2026 Patrick Montelo. SPDX-License-Identifier: MIT
; (published with its LICENSE in github.com/RetroEndeavors/re-apple2-apis)
;
; Built at $9100 (GIO = 37120) as GIO.BAS.DRV.  Set HIMEM: 36096 ($8D00) before
; the BLOAD, not 37120: under ProDOS, BASIC.SYSTEM keeps its 1K general
; purpose buffer (the one BLOAD reads through) in the page just above HIMEM,
; so HIMEM: 37120 puts that buffer at $9100-$94FF, under GIO.BAS.DRV, and BLOAD
; stops with NO BUFFERS AVAILABLE.  $8D00 leaves the buffer at $8D00-$8FFF.
; DOS 3.3 doesn't mind either way; 36096 works under both.
; Built elsewhere, keep gio.s's two paddle loops within a page (see gio.s):
; the build stops with a message if one crosses.
; Every entry is a CALL; arguments and answers are PEEK / POKE bytes, so
; it needs no & vector and no zero page beyond the API's own two bytes.
;
;   CALL GIO          probe:  PEEK(GIO+32) = 1 if a Game I/O++ answered;
;                             GIO+48 to GIO+63: its firmware version as text
;                             ("0.9.15"), ASCII, ending in a 0
;   CALL GIO+3        mode:   POKE GIO+40,M first (0 apple, 1 atari,
;                             2 joyport-paddles, 3 back); PEEK(GIO+41) = 0 done
;   CALL GIO+6        read:   PEEK(GIO+36) = direction 0-8, PEEK(GIO+37) = fire,
;                             PEEK(GIO+38) = bits; for the Apple joystick,
;                             PEEK(GIO+42/43) = X / Y as PDL(0) / PDL(1) (0-255)
;   CALL GIO+9        paddle: POKE GIO+39,N first; PEEK(GIO+44) = PDL(N)
;   POKE GIO+34,I     what CALL GIO+6 reads: 0 Apple joystick, 1 Joyport
;                     stick 1, 2 stick 2 (set by the probe and by mode)
;   POKE GIO+35,1     4 directions instead of 8
;   PEEK(GIO+33)      the card's firmware (major * 16 + minor; the whole
;                     version is the text at GIO+48)
; ---------------------------------------------------------------------------
        .include "gio.s"        ; the API itself (its data come first)

; The jump table must start the file: gio.s is included above, in CODE,
; and gio-bas.cfg puts segment BASIC first.
        .segment "BASIC"
bas:    jmp bas_probe           ; GIO+0
        jmp bas_mode            ; GIO+3
        jmp bas_read            ; GIO+6
        jmp bas_paddle          ; GIO+9
        .res 32 - (* - bas), 0
p_found:        .byte 0         ; GIO+32
p_version:      .byte 0         ; GIO+33
p_input:        .byte 0         ; GIO+34
p_4way:         .byte 0         ; GIO+35
p_dir:          .byte 0         ; GIO+36
p_fire:         .byte 0         ; GIO+37
p_bits:         .byte 0         ; GIO+38
p_paddle:       .byte 0         ; GIO+39
p_mode:         .byte 0         ; GIO+40
p_result:       .byte 0         ; GIO+41  0 = done, 1 = not done
p_x:            .byte 0         ; GIO+42
p_y:            .byte 0         ; GIO+43
p_value:        .byte 0         ; GIO+44
        .res 48 - (* - bas), 0
p_vtext:        .res 16, 0      ; GIO+48  the firmware version, text, 0 at the end

bas_probe:
        jsr gio_probe
        lda gio_found
        sta p_found
        lda gio_version
        sta p_version
        lda gio_input
        sta p_input
        ldx #15                 ; no version text until the card gives one
        lda #0
:       sta p_vtext,x
        dex
        bpl :-
        lda gio_found
        beq bv_out

; The whole version ("0.9.15"): the first line of `get` is "version=...".
        jsr gio_open
        bcs bv_out
        lda #<c_get
        ldy #>c_get
        jsr gio_command
        jsr gio_close
        lda gio_text+7
        cmp #'='
        bne bv_out
        ldx #0
:       lda gio_text+8,x        ; after "version="
        sta p_vtext,x
        beq bv_out
        inx
        cpx #15                 ; p_vtext keeps its 0 at the end
        bne :-
bv_out: rts

c_get:  .byte "get", 0

bas_mode:
        lda p_mode
        jsr gio_setmode
        lda #0
        rol a                   ; C -> 1 = not done
        sta p_result
        lda gio_input
        sta p_input
        rts

bas_read:
        lda p_input
        sta gio_input
        lda p_4way
        sta gio_4way
        jsr gio_read
        sta p_bits
        stx p_dir
        and #GIO_FIRE
        sta p_fire
        lda p_input             ; the Apple joystick: X / Y as PDL() gives them
        bne :+                  ; (gio_x / gio_y are gio_read_apple's loop counts)
        ldx #0
        jsr gio_read_paddle
        sty p_x
        ldx #1
        jsr gio_read_paddle
        sty p_y
:       rts

bas_paddle:
        ldx p_paddle
        cpx #4
        bcs :+
        jsr gio_read_paddle
        sty p_value
:       rts

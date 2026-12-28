*
* The Merlin-32 version of gio-bas.s (ca65), made from it: change gio-bas.s, not this file.
* ---------------------------------------------------------------------------
* gio-bas.s - the Game I/O++ API for Applesoft BASIC (ca65)
*
*   *** Preliminary: the calls may still change before the first release. ***
*
* Copyright (c) 2026 Patrick Montelo. SPDX-License-Identifier: MIT
* (published with its LICENSE in github.com/RetroEndeavors/re-apple2-apis)
*
* Built at $9100 (GIO = 37120) as GIO.BAS.DRV.  Set HIMEM: 36096 ($8D00) before
* the BLOAD, not 37120: under ProDOS, BASIC.SYSTEM keeps its 1K general
* purpose buffer (the one BLOAD reads through) in the page just above HIMEM,
* so HIMEM: 37120 puts that buffer at $9100-$94FF, under GIO.BAS.DRV, and BLOAD
* stops with NO BUFFERS AVAILABLE.  $8D00 leaves the buffer at $8D00-$8FFF.
* DOS 3.3 doesn't mind either way; 36096 works under both.
* Built elsewhere, keep gio.s's two paddle loops within a page (see gio.s):
* the build stops with a message if one crosses.
* Every entry is a CALL; arguments and answers are PEEK / POKE bytes, so
* it needs no & vector and no zero page beyond the API's own two bytes.
*
*   CALL GIO          probe:  PEEK(GIO+32) = 1 if a Game I/O++ answered;
*                             GIO+48 to GIO+63: its firmware version as text
*                             ("0.9.15"), ASCII, ending in a 0
*   CALL GIO+3        mode:   POKE GIO+40,M first (0 apple, 1 atari,
*                             2 joyport-paddles, 3 back); PEEK(GIO+41) = 0 done
*   CALL GIO+6        read:   PEEK(GIO+36) = direction 0-8, PEEK(GIO+37) = fire,
*                             PEEK(GIO+38) = bits; for the Apple joystick,
*                             PEEK(GIO+42/43) = X / Y as PDL(0) / PDL(1) (0-255)
*   CALL GIO+9        paddle: POKE GIO+39,N first; PEEK(GIO+44) = PDL(N)
*   POKE GIO+34,I     what CALL GIO+6 reads: 0 Apple joystick, 1 Joyport
*                     stick 1, 2 stick 2 (set by the probe and by mode)
*   POKE GIO+35,1     4 directions instead of 8
*   PEEK(GIO+33)      the card's firmware (major * 16 + minor; the whole
*                     version is the text at GIO+48)
* ---------------------------------------------------------------------------

                ORG   $9100
                TYP   $06       ; a ProDOS BIN file
                DSK   GIO.BAS.DRV
GIO_ZP          EQU   $06
GIO_READ_ONLY   EQU   0
GIO_NO_4WAY     EQU   0
bas             JMP   bas_probe ; GIO+0
                JMP   bas_mode  ; GIO+3
                JMP   bas_read  ; GIO+6
                JMP   bas_paddle ; GIO+9
                DS    32-{*-bas}
p_found         DFB   0         ; GIO+32
p_version       DFB   0         ; GIO+33
p_input         DFB   0         ; GIO+34
p_4way          DFB   0         ; GIO+35
p_dir           DFB   0         ; GIO+36
p_fire          DFB   0         ; GIO+37
p_bits          DFB   0         ; GIO+38
p_paddle        DFB   0         ; GIO+39
p_mode          DFB   0         ; GIO+40
p_result        DFB   0         ; GIO+41  0 = done, 1 = not done
p_x             DFB   0         ; GIO+42
p_y             DFB   0         ; GIO+43
p_value         DFB   0         ; GIO+44
                DS    48-{*-bas}
p_vtext         DS    16        ; GIO+48  the firmware version, text, 0 at the end

bas_probe
                JSR   gio_probe
                LDA   gio_found
                STA   p_found
                LDA   gio_version
                STA   p_version
                LDA   gio_input
                STA   p_input
                LDX   #15       ; no version text until the card gives one
                LDA   #0
bas_probe__1    STA   p_vtext,x
                DEX
                BPL   bas_probe__1
                LDA   gio_found
                BEQ   bv_out

* The whole version ("0.9.15"): the first line of `get` is "version=...".
                JSR   gio_open
                BCS   bv_out
                LDA   #<c_get
                LDY   #>c_get
                JSR   gio_command
                JSR   gio_close
                LDA   gio_text+7
                CMP   #'='
                BNE   bv_out
                LDX   #0
bas_probe__2    LDA   gio_text+8,x ; after "version="
                STA   p_vtext,x
                BEQ   bv_out
                INX
                CPX   #15       ; p_vtext keeps its 0 at the end
                BNE   bas_probe__2
bv_out          RTS

c_get           ASC   'get'
                DFB   0

bas_mode
                LDA   p_mode
                JSR   gio_setmode
                LDA   #0
                ROL             ; C -> 1 = not done
                STA   p_result
                LDA   gio_input
                STA   p_input
                RTS

bas_read
                LDA   p_input
                STA   gio_input
                LDA   p_4way
                STA   gio_4way
                JSR   gio_read
                STA   p_bits
                STX   p_dir
                AND   #GIO_FIRE
                STA   p_fire
                LDA   p_input   ; the Apple joystick: X / Y as PDL() gives them
                BNE   bas_read__1 ; (gio_x / gio_y are gio_read_apple's loop counts)
                LDX   #0
                JSR   gio_read_paddle
                STY   p_x
                LDX   #1
                JSR   gio_read_paddle
                STY   p_y
bas_read__1     RTS

bas_paddle
                LDX   p_paddle
                CPX   #4
                BCS   bas_paddle__1
                JSR   gio_read_paddle
                STY   p_value
bas_paddle__1   RTS
                PUT   gio.s     ; the API itself (its data come first)

* The jump table must start the file: gio.s is included above, in CODE,
* and gio-bas.cfg puts segment BASIC first.

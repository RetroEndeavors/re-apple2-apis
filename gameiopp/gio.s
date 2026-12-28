; ---------------------------------------------------------------------------
; gio.s - Game I/O++ developer API for the 6502 (ca65)
;
;   *** Preliminary: the calls may still change before the first release. ***
;   Card side: firmware 0.9.15 or later. The developer guide is on the
;   Game I/O++ page at retroendeavors.com.
;
; Copyright (c) 2026 Patrick Montelo. SPDX-License-Identifier: MIT
; (published with its LICENSE in github.com/RetroEndeavors/re-apple2-apis)
;
; Reads an Apple joystick, Apple paddles or a Joyport (Atari sticks, 4 or 8
; directions) the same way whether the controller is a Game I/O++, a real
; Joyport or a plain Apple joystick, finds out whether a Game I/O++ is in the
; game socket, and switches its mode from software.
;
; - Any Apple ][, ][+, //e or IIgs with 48K. No ROM, DOS or ProDOS calls,
;   except gio_which (two ROM ID bytes and the IIgs check), which gio_probe
;   calls unless gio_machine is set first.
; - Assembles at any address (.include it, or link the object). No
;   self-modifying code.
; - Zero page: two bytes, GIO_ZP and GIO_ZP+1, only inside gio_command, and
;   put back as they were. Define GIO_ZP before the .include to move them.
; - Registers: A, X and Y are changed unless a routine says otherwise.
; - The two paddle timing loops must each sit within one page: a branch to
;   another page takes a cycle more, and gio_read_paddle would count 12
;   cycles, not PDL()'s 11 (a centred stick read 118, not 128). They come
;   first in the code, so gio.s starting at or near a page start is fine;
;   elsewhere the assembler (or linker) stops with a message if one
;   crosses, and a few bytes (.res) before the .include move it.
;
; Build choices (define before the .include, as GIO_READ_ONLY = 1):
;   GIO_READ_ONLY   the reads only: no gio_probe, gio_setmode or link, no
;                   zero page. For games that leave the mode to the player
;                   (View + D-pad on a controller).
;   GIO_NO_4WAY     no 4-direction filter (gio_4way): 8 directions only.
;
; The routines, each called with JSR:
;   gio_probe         is a Game I/O++ there?            C clear = yes
;   gio_setmode       A = GIO_MODE_xxx                  C clear = done
;   gio_read          the controller chosen in gio_input -> A = bits, X = direction 0-8
;   gio_read_joyport  X = 0 stick 1, 1 stick 2          -> A = bits
;   gio_read_joy4     X = 0 stick 1, 1 stick 2          -> A = bits, X = direction (4, the quickest)
;   gio_read_apple    joystick on PDL0/PDL1 + buttons   -> A = bits, X/Y = axes
;   gio_read_paddle   X = 0-3                           -> Y = value, as PDL(X)
;   gio_which         which Apple (gio_machine)
;   gio_open / gio_xfer / gio_rx / gio_close / gio_command   the console link
; Not in GIO_READ_ONLY builds: gio_probe, gio_setmode and the link.
; ---------------------------------------------------------------------------

.ifndef GIO_ZP
GIO_ZP          = $06           ; two bytes; $06-$09 are free under Applesoft
.endif

; ---- What gio_read and friends return in A --------------------------------
GIO_FIRE        = $01           ; button 0 / Joyport fire
GIO_LEFT        = $02
GIO_RIGHT       = $04
GIO_UP          = $08
GIO_DOWN        = $10
GIO_BUTTON1     = $20           ; Apple joystick only
GIO_BUTTON2     = $40           ; Apple joystick only
GIO_BUTTON3     = $80           ; Apple joystick on a IIgs only (PB3)

; ---- gio_input: which controller gio_read reads ---------------------------
GIO_IN_APPLE    = 0             ; Apple joystick: PDL0/PDL1, PB0-PB2 (PB3)
GIO_IN_STICK1   = 1             ; Joyport, Atari stick 1
GIO_IN_STICK2   = 2             ; Joyport, Atari stick 2

; ---- gio_setmode --------------------------------------------------------
GIO_MODE_APPLE  = 0             ; "mode apple"
GIO_MODE_ATARI  = 1             ; "mode atari" (Joyport, Atari sticks)
GIO_MODE_PADDLES = 2            ; "mode joyport-paddles"
GIO_MODE_BACK   = 3             ; "mode back": the mode before the program changed it

; ---- gio_machine --------------------------------------------------------
GIO_M_UNKNOWN   = 0
GIO_M_IIPLUS    = 1             ; ][ or ][+
GIO_M_IIE       = 2             ; //e (or a //c: no game socket, no Game I/O++)
GIO_M_IIGS      = 3

; ---- The link (the guide's link chapter) ------------------------------------
GIO_PROTO       = $01           ; protocol version, sent after the knock
GIO_CLOSE       = $80           ; Apple -> card: close the session
GIO_ST_OK       = $80           ; card -> Apple: answer ends, command done
GIO_ST_FAILED   = $81           ;   ... unknown, or not offered from the Apple
GIO_ST_REFUSED  = $83           ;   ... no session now (a firmware update runs)
GIO_HELLO_TRIES = 1024          ; idle bytes to wait for the card's hello

; ---- Soft switches --------------------------------------------------------
AN0_OFF         = $C058         ; +1 = on
AN1_OFF         = $C05A
AN2_OFF         = $C05C
PB3             = $C060         ; IIgs only (cassette input elsewhere)
PB0             = $C061
PB1             = $C062
PB2             = $C063
PDL0            = $C064
PDL1            = $C065
PTRIG           = $C070

; Apple joystick to directions: below LO = left/up, HI or more = right/down,
; in gio_read_apple's loop counts (43 cycles each; PDL() 64 ~ 18, 192 ~ 52).
GIO_AXIS_LO     = 18
GIO_AXIS_HI     = 52
GIO_AXIS_CAP    = 80            ; give up on an axis with nothing plugged in

; ===========================================================================
; Data (inside the module, so it moves with it)
; ===========================================================================
gio_input:      .byte GIO_IN_APPLE
gio_machine:    .byte GIO_M_UNKNOWN
gio_x:          .byte 0         ; gio_read_apple's axes (loop counts)
gio_y:          .byte 0
gio_t:          .byte 0         ; work byte
.ifndef GIO_NO_4WAY
gio_4way:       .byte 0         ; 1 = gio_read gives 4 directions, not 8
gio_prev_raw:   .byte 0         ; 4-way filter
gio_prev_out:   .byte 0
.endif
.ifndef GIO_READ_ONLY
gio_found:      .byte 0         ; 1 = a Game I/O++ answered gio_probe
gio_version:    .byte 0         ; its firmware: major << 4 | minor (0.9 = $09)
gio_mode:       .byte 0         ; its mode at the last answer (GIO_MODE_xxx)
gio_status:     .byte 0         ; last command's status (GIO_ST_xxx)
gio_text:       .res 24, 0      ; gio_command: the answer's first line, 0 at the end
gio_tn:         .byte 0
gio_o:          .byte 0         ; work bytes
gio_i:          .byte 0
gio_an2:        .byte 0         ; where this code left AN2
gio_nonce:      .byte $5A
gio_cnt:        .word 0
.endif

; ===========================================================================
; gio_read_paddle: X = 0-3 -> Y = 0-255, timed exactly as the Monitor's
; PDL() read (11 cycles a count), so a Game I/O++ gives the value it was
; asked for. It first waits for that paddle's timer to finish, so two reads
; in a row (PDL0 then PDL1, or after gio_read_apple) both come out right.
; No ROM call, so it works with the language card banked in.
; ===========================================================================
gio_read_paddle:
        ldy #0                  ; that paddle's timer may still run from an
@wait:  lda PDL0,x              ; earlier trigger (the 558 doesn't start again
        bpl @go                 ; while it runs): wait for it, ~3.8 ms at most
        nop
        nop
        dey
        bne @wait
@go:    lda PTRIG
        ldy #0
        nop
        nop
@count: lda PDL0,x              ; 4
        bpl @end                ; 2
        iny                     ; 2
        bne @count              ; 3
        .assert >@count = >*, error, "gio.s: gio_read_paddle's loop crosses a page (12 cycles a count, not PDL()'s 11): move gio.s a few bytes"
        dey                     ; ran out: 255
@end:   rts

; ===========================================================================
; gio_read_apple: Apple joystick -> A = GIO_ bits, X = gio_x, Y = gio_y
; Both axes are timed in one loop (about half the time of two PDL() reads);
; the directions come from GIO_AXIS_LO/HI. Use gio_read_paddle for values
; that match PDL().
; ===========================================================================
gio_read_apple:
        lda #0
        sta gio_t
        lda PB1                 ; buttons are active high
        asl a
        ror gio_t
        lda PB2
        asl a
        ror gio_t
        clc                     ; no PB3 off a IIgs ($C060 is the cassette in)
        lda gio_machine
        cmp #GIO_M_IIGS
        bne :+
        lda PB3                 ; IIgs: PB3 (pin 9)
        asl a
:       ror gio_t               ; bits 7-5 = PB3 PB2 PB1
        lda PB0
        asl a                   ; C = PB0
        lda gio_t
        and #$E0
        adc #0                  ; bit 0 = PB0
        sta gio_t

        ldy #0                  ; the timers may still run from an earlier
@wait:  lda PDL0                ; read (a 558 doesn't start again while it
        ora PDL1                ; runs): wait for both, ~4.4 ms at most
        bpl @go
        nop
        dey
        bne @wait
@go:    lda PTRIG               ; start the four timers
        ldx #0
        ldy #0
@loop:  lda PDL0                ; 4
        asl a                   ; 2   C = still timing
        txa                     ; 2
        adc #0                  ; 2
        tax                     ; 2
        lda PDL1                ; 4
        asl a                   ; 2
        tya                     ; 2
        adc #0                  ; 2
        tay                     ; 2
        cpx #GIO_AXIS_CAP       ; 2
        bcs @done               ; 2
        cpy #GIO_AXIS_CAP       ; 2
        bcs @done               ; 2
        lda PDL0                ; 4
        ora PDL1                ; 4
        bmi @loop               ; 3   = 43 cycles a count
        .assert >@loop = >*, error, "gio.s: gio_read_apple's loop crosses a page (a branch to another page takes a cycle more): move gio.s a few bytes"
@done:  stx gio_x
        sty gio_y
        lda gio_t
        cpx #GIO_AXIS_LO
        bcs :+
        ora #GIO_LEFT
:       cpx #GIO_AXIS_HI
        bcc :+
        ora #GIO_RIGHT
:       cpy #GIO_AXIS_LO
        bcs :+
        ora #GIO_UP
:       cpy #GIO_AXIS_HI
        bcc :+
        ora #GIO_DOWN
:       rts

; ===========================================================================
; gio_read_joyport: X = 0 (stick 1) or 1 (stick 2) -> A = GIO_ bits
; Works with a Game I/O++ in "mode atari" and with a real Joyport switched
; to Atari. All 8 directions; gio_read applies the 4-way filter. X and Y
; are kept. 61 to 66 cycles with the JSR.
; ===========================================================================
gio_read_joyport:
        lda AN0_OFF,x           ; AN0 off = stick 1, on = stick 2
        lda AN1_OFF             ; AN1 off: PB1 left, PB2 right
        lda #0                  ; (Joyport lines: 0 = pressed)
        bit PB0                 ; fire
        bmi :+
        ora #GIO_FIRE
:       bit PB1                 ; left
        bmi :+
        ora #GIO_LEFT
:       bit PB2                 ; right
        bmi :+
        ora #GIO_RIGHT
:       bit AN1_OFF+1           ; AN1 on: PB1 up, PB2 down
        bit PB1                 ; up (4 cycles after the switch, as Boulder Dash)
        bmi :+
        ora #GIO_UP
:       bit PB2                 ; down
        bmi :+
        ora #GIO_DOWN
:       rts

; ===========================================================================
; gio_read_joy4: X = 0 (stick 1) or 1 (stick 2) -> A = GIO_ bits with one
; direction at most, X = that direction (0 none, 1 up, 3 right, 5 down,
; 7 left), Y kept. As Boulder Dash reads the Joyport: left, right, up, down
; are looked at in that order and the first one held wins, so it is the
; quickest read: 43 to 65 cycles with the JSR. For a game on a grid that
; wants 4 directions and speed; gio_read with gio_4way turns corners better
; (the axis pressed most recently wins).
; ===========================================================================
gio_read_joy4:
        lda AN0_OFF,x           ; AN0 off = stick 1, on = stick 2
        lda AN1_OFF             ; AN1 off: PB1 left, PB2 right
        lda PB0                 ; fire: bit 7 = 0 pressed
        asl a                   ; C = 1 released
        lda #0
        rol a
        eor #GIO_FIRE           ; A = GIO_FIRE if pressed
        bit PB1
        bpl @left
        bit PB2
        bpl @right
        bit AN1_OFF+1           ; AN1 on: PB1 up, PB2 down
        bit PB1                 ; (4 cycles after the switch, as Boulder Dash)
        bpl @up
        bit PB2
        bpl @down
        ldx #0
        rts
@left:  ora #GIO_LEFT
        ldx #7
        rts
@right: ora #GIO_RIGHT
        ldx #3
        rts
@up:    ora #GIO_UP
        ldx #1
        rts
@down:  ora #GIO_DOWN
        ldx #5
        rts

; ===========================================================================
; gio_read: reads the controller gio_input names.
;   -> A = GIO_ bits (4-way filtered if gio_4way), Y = the same bits,
;      X = direction 0-8:
;      0 none, 1 up, 2 up-right, 3 right, 4 down-right, 5 down,
;      6 down-left, 7 left, 8 up-left (for Applesoft's ON X GOTO).
; ===========================================================================
gio_read:
        ldx gio_input
        bne @joy
        jsr gio_read_apple
        jmp @got
@joy:   dex                     ; stick 1 -> 0, stick 2 -> 1
        jsr gio_read_joyport
@got:
.ifndef GIO_NO_4WAY
        ldx gio_4way
        beq @dir
        jsr gio_four
.endif
@dir:   tay                     ; the bits, kept in Y
        lsr a
        and #$0F                ; left right up down
        tax
        lda gio_dirs,x
        tax
        tya
        rts

gio_dirs:       .byte 0, 7, 3, 0, 1, 8, 2, 1, 5, 6, 4, 5, 0, 7, 3, 0

.ifndef GIO_NO_4WAY
; 4-way: on a diagonal, the axis pressed most recently wins (turning a
; corner works); a diagonal held on keeps the direction it gave last time.
gio_four:
        tax                     ; the bits, kept in X
        and #GIO_UP | GIO_DOWN
        beq @one
        txa
        and #GIO_LEFT | GIO_RIGHT
        beq @one
        lda gio_prev_raw        ; a diagonal: which axis is new?
        and #GIO_UP | GIO_DOWN
        beq @v                  ; vertical wasn't held: it is the new one
        lda gio_prev_raw
        and #GIO_LEFT | GIO_RIGHT
        beq @h                  ; horizontal wasn't held: it is the new one
        lda gio_prev_out        ; both held before: keep last time's axis
        and #GIO_UP | GIO_DOWN
        bne @v
@h:     txa
        and #<~(GIO_UP | GIO_DOWN)
        bne @set                ; (never 0: left or right is held)
@v:     txa
        and #<~(GIO_LEFT | GIO_RIGHT)
@set:   sta gio_prev_out
        stx gio_prev_raw
        rts
@one:   stx gio_prev_raw        ; not a diagonal: as it is
        stx gio_prev_out
        txa
        rts
.endif

.ifndef GIO_READ_ONLY
; ===========================================================================
; The link (the developer guide's link chapter). One byte each way per gio_xfer.
; ===========================================================================
; gio_rx: sends $00 (nothing to say) -> A = the card's byte. X, Y changed.
gio_rx: lda #0
; gio_xfer: A = byte to the card -> A = byte from the card. X, Y changed.
; Per pair of bits: AN1, AN0 = the Apple's two bits; then PB1, PB0 are read
; (the card's two bits, shown since the last AN2 edge); then AN2 is turned
; over, which is when the card takes AN1/AN0. ~75 cycles a pair.
gio_xfer:
        sta gio_o
        ldy #4
@pair:  lda #0
        asl gio_o               ; the pair's high bit
        rol a
        tax
        lda AN1_OFF,x           ; AN1 = it
        lda #0
        asl gio_o
        rol a
        tax
        lda AN0_OFF,x           ; AN0 = the low bit
        lda PB1                 ; the card's high bit
        asl a
        rol gio_i
        lda PB0                 ; ... and its low bit
        asl a
        rol gio_i
        lda gio_an2
        eor #1
        sta gio_an2
        tax
        lda AN2_OFF,x           ; the edge
        dey
        bne @pair
        lda gio_i
        rts

; gio_open: knock, then wait for the card's hello.
;   -> C clear: a session is open; gio_version and gio_mode are set.
;      C set: no Game I/O++ answered (up to ~0.43 s at 1 MHz).
gio_open:
        jsr gio_quiet           ; a known start: AN0, AN1, then AN2 off, so
        php                     ; any edge made here carries "00"
        sei                     ; the knock's edges must come < 2 ms apart
        ldx #0
@knock: lda gio_knock,x         ; $00 (puts a half-matched card back at its
        stx gio_t               ; start), "GIO+" (16 AN2 edges), then
        jsr gio_xfer            ; session byte 0: the protocol
        ldx gio_t
        inx
        cpx #6
        bne @knock
        plp
        lda gio_machine         ; byte 1: which Apple
        jsr gio_xfer
        inc gio_nonce
        lda gio_nonce           ; byte 2: the card must give it back inverted
        jsr gio_xfer
        lda #<GIO_HELLO_TRIES
        sta gio_cnt
        lda #>GIO_HELLO_TRIES
        sta gio_cnt+1
@wait:  jsr gio_rx
        cmp #'G'
        beq @hello
        dec gio_cnt
        bne @wait
        dec gio_cnt+1
        bpl @wait
@none:  jsr gio_quiet           ; leaves the annunciators off
        sec
        rts
@hello: jsr gio_rx
        cmp #GIO_PROTO
        bne @none
        jsr gio_rx
        eor #$FF
        cmp gio_nonce
        bne @none
        jsr gio_rx
        sta gio_version
        jsr gio_rx
        sta gio_mode
        clc
        rts

gio_knock:      .byte $00, "GIO+", GIO_PROTO

; gio_close: ends the session; the card shows the controllers again.
gio_close:
        lda #GIO_CLOSE
        jsr gio_xfer
        jsr gio_rx              ; the card acts on a whole byte: one more
gio_quiet:
        lda AN0_OFF             ; leave AN0 and AN1 off (a Joyport's reset
        lda AN1_OFF             ; state), and AN2 off
        lda AN2_OFF
        lda #0
        sta gio_an2
        rts

; gio_command: a session must be open. A/Y = address of a command line
; (low/high, ending in 0), the USB console's words: "mode atari".
;   -> A = status (GIO_ST_xxx), C clear if it was GIO_ST_OK; gio_mode set;
;      the answer's first line (up to 23 characters, without its CR) in
;      gio_text, ending in a 0. The rest of the answer is skipped (a
;      program that wants it all sends the line with gio_xfer and reads with
;      gio_rx itself).
gio_command:
        tax                     ; borrow two zero page bytes, keeping the
        lda GIO_ZP              ; caller's on the stack
        pha
        lda GIO_ZP+1
        pha
        stx GIO_ZP
        sty GIO_ZP+1
        ldy #0
@send:  lda (GIO_ZP),y
        beq @cr
        sty gio_t
        jsr gio_xfer
        ldy gio_t
        iny
        bne @send
@cr:    pla                     ; done with zero page: put it back
        sta GIO_ZP+1
        pla
        sta GIO_ZP
        lda #$0D
        jsr gio_xfer
        lda #0
        sta gio_text
        sta gio_tn              ; characters kept; $FF once past the line
        sta gio_cnt             ; give up after 65,536 idle bytes (~20 s)
        sta gio_cnt+1
@ans:   jsr gio_rx
        cmp #$80
        bcs @end
        tax
        beq @idle
        ldx gio_tn
        bmi @ans                ; past the first line
        cmp #$0D
        beq @eol
        cpx #23
        bcs @ans
        sta gio_text,x
        inx
        stx gio_tn
        lda #0
        sta gio_text,x
        beq @ans
@eol:   lda #$FF
        sta gio_tn
        bne @ans
@idle:  inc gio_cnt
        bne @ans
        inc gio_cnt+1
        bne @ans
        lda #GIO_ST_FAILED
        bne @fin
@end:   pha
        jsr gio_rx              ; the status is followed by the mode
        sta gio_mode
        pla
@fin:   sta gio_status
        cmp #GIO_ST_OK+1        ; C clear only for GIO_ST_OK
        rts

; ===========================================================================
; gio_probe -> C clear: a Game I/O++ answered (gio_found = 1, gio_version,
; gio_mode set, gio_input set to suit the mode). C set: none; gio_found = 0
; (a plain Apple joystick or a real Joyport may still be there: the program
; asks the player, as games always did).
; If gio_machine is still GIO_M_UNKNOWN it is read from the ROM's ID bytes
; first (gio_which); a program that knows (or has the ROM banked out) sets
; it before calling.
; ===========================================================================
gio_probe:
        lda gio_machine
        bne @known
        jsr gio_which
@known: lda #0
        sta gio_found
        jsr gio_open
        bcs @out
        jsr gio_close
        inc gio_found
        jsr gio_follow
        clc
@out:   rts

; gio_follow: gio_input to suit the card's mode: stick 1 in Atari mode,
; the Apple joystick otherwise.
gio_follow:
        lda #GIO_IN_APPLE
        ldx gio_mode
        cpx #GIO_MODE_ATARI
        bne :+
        lda #GIO_IN_STICK1
:       sta gio_input
        rts
.endif

; ===========================================================================
; gio_which: which Apple this is, from the ROM's ID bytes -> A and
; gio_machine = GIO_M_IIPLUS, GIO_M_IIE or GIO_M_IIGS. Calls Apple's IIgs
; check (SEC, JSR $FE1F). In GIO_READ_ONLY builds call it once yourself if
; you want button 3 on a IIgs (or set gio_machine).
; ===========================================================================
gio_which:
        lda $FBB3
        cmp #$06
        beq @iie
        lda #GIO_M_IIPLUS
        bne @set
@iie:   sec
        jsr $FE1F               ; IIgs: clears C; older ROMs: an RTS there
        lda #GIO_M_IIE
        bcs @set
        lda #GIO_M_IIGS
@set:   sta gio_machine
        rts

.ifndef GIO_READ_ONLY
; ===========================================================================
; gio_setmode: A = GIO_MODE_xxx -> C clear if the card did it. Lasts until
; power-off (or "mode back"); never saved. gio_input follows the new mode.
; ===========================================================================
gio_setmode:
        cmp #4
        bcs @bad
        tax
        lda gio_mode_txt,x      ; the word's offset in gio_m
        pha
        jsr gio_open
        pla
        bcs @bad
        adc #<gio_m             ; C is clear
        ldy #>gio_m
        bcc :+
        iny
:       jsr gio_command
        php
        jsr gio_close
        jsr gio_follow
        plp
        rts
@bad:   sec
        rts

; "m" is the console's short word for "mode"
gio_mode_txt:   .byte gio_m0 - gio_m, gio_m1 - gio_m, gio_m2 - gio_m, gio_m3 - gio_m
gio_m:
gio_m0:         .byte "m apple", 0
gio_m1:         .byte "m atari", 0
gio_m2:         .byte "m joyport-paddles", 0
gio_m3:         .byte "m back", 0
.endif

; ---------------------------------------------------------------------------
; gio-starter.s - GEM GRAB, a starter game for the Game I/O++ API (ca65)
;
; Copyright (c) 2026 Patrick Montelo. SPDX-License-Identifier: MIT
; (published with its LICENSE in github.com/RetroEndeavors/re-apple2-apis)
;
; How a game uses gio.s, start to finish:
;   1. gio_probe: is a Game I/O++ in the game socket? (The game also works
;      without one: a plain Apple joystick, or a real Joyport.)
;   2. A menu: A for an Apple joystick, J for a Joyport (Atari stick).
;   3. gio_setmode puts the Game I/O++ in that mode, so a Bluetooth or USB
;      controller drives what the game reads. gio_input follows it.
;   4. The game: gio_read once a frame -> A = the button and direction
;      bits, X = the direction 0-8. The status line shows both.
;   5. On the way out: gio_setmode with GIO_MODE_BACK gives the card back
;      the mode it was in before the game changed it.
;
; The game: walk the @ over the eight gems (*) on a text screen. Hold the
; fire button (PB0 on an Apple joystick) to run. Esc goes back to the menu,
; Q at the menu leaves. Any Apple with 48K; a BIN at $6000 for ProDOS and
; DOS 3.3 (BRUN GIO.STARTER). No OS calls but the exit ($3D0).
;
; Build:  ca65 gio-starter.s -o gio-starter.o
;         ld65 -C gio-starter.cfg -o GIO.STARTER gio-starter.o
; ---------------------------------------------------------------------------

GIO_ZP  = $EB                   ; gio_command's two bytes, put back after

SCR     = $06                   ; a screen row (two bytes)
SRC     = $08                   ; text to print (two bytes)

KBD     = $C000
KBDSTRB = $C010
TXTSET  = $C051                 ; text, not graphics
TXTPAGE1 = $C054
HOME    = $FC58
WARM    = $03D0

TOP     = 2                     ; the field: rows 2-21, columns 0-39
BOTTOM  = 21
STATUS  = 23                    ; the status line
GEMS    = 8

        .segment "CODE"
start:  jmp main

        .include "gio.s"

card:   .byte 0                 ; 1 = a Game I/O++ answered gio_probe
px:     .byte 0                 ; the @
py:     .byte 0
left:   .byte 0                 ; gems still on the field
tick:   .byte 0
seed:   .byte $A5
tmp:    .byte 0
col:    .byte 0
nx:     .byte 0                 ; where the @ goes next
ny:     .byte 0
bits:   .byte 0                 ; this frame's gio_read: A
dir:    .byte 0                 ;                        X

; ===========================================================================
; 1. Is there a Game I/O++?
; ===========================================================================
main:   cld
        sta TXTSET
        sta TXTPAGE1
        jsr gio_probe           ; also sets gio_machine (for button 3 on a IIgs)
        lda #0
        rol a
        eor #1
        sta card                ; C clear = found -> 1

; ===========================================================================
; 2. The menu
; ===========================================================================
menu:   jsr HOME
        ldx #10
        ldy #4
        jsr text
        .byte "G E M   G R A B",0
        ldx #5
        ldy #8
        jsr text
        .byte "A  APPLE JOYSTICK",0
        ldx #5
        ldy #10
        jsr text
        .byte "J  JOYPORT (ATARI STICK)",0
        ldx #5
        ldy #12
        jsr text
        .byte "Q  QUIT",0
        ldx #5
        ldy #16
        lda card
        beq @none
        jsr text
        .byte "GAME I/O++ FOUND",0
        jmp @key
@none:  jsr text
        .byte "NO GAME I/O++: A PLAIN STICK WORKS",0
@key:   inc seed                ; the gems' places come from the wait
        lda KBD
        bpl @key
        sta KBDSTRB
        and #$5F                ; upper case
        cmp #'A'
        beq @apple
        cmp #'J'
        beq @joyport
        cmp #'Q'
        beq quit
        jmp @key

; ===========================================================================
; 3. Put the Game I/O++ in the mode the player chose
; ===========================================================================
@apple: lda #GIO_IN_APPLE       ; read an Apple joystick (PDL0/PDL1, PB0-PB2)
        ldx #GIO_MODE_APPLE
        jmp @set
@joyport:
        lda #GIO_IN_STICK1      ; read Joyport stick 1
        ldx #GIO_MODE_ATARI
@set:   sta gio_input           ; for a plain stick or a real Joyport
        lda card
        beq @go
        txa
        jsr gio_setmode         ; the card: its controllers now act as that
@go:    lda #1                  ; a grid game: 4 directions, so a diagonal
        sta gio_4way            ; turns a corner instead of going nowhere
        jsr game
        jmp menu

; ===========================================================================
; 5. Leaving: give the card back the mode it had before the game
; ===========================================================================
quit:   lda card
        beq :+
        lda #GIO_MODE_BACK
        jsr gio_setmode
:       jsr HOME
        jmp WARM

; ===========================================================================
; 4. The game
; ===========================================================================
game:   jsr HOME
        ldx #0
        ldy #0
        jsr text
        .byte "GEM GRAB  FIRE: RUN  ESC: MENU",0
        lda #20                 ; the @ starts in the middle
        sta px
        lda #12
        sta py
        jsr draw_me             ; first, so no gem lands under it
        lda #GEMS
        sta left
@place: jsr random              ; a gem somewhere empty
        and #$3F
        cmp #40
        bcs @place
        tax
@row:   jsr random
        and #$1F
        cmp #BOTTOM-TOP+1
        bcs @row
        adc #TOP
        tay
        jsr peek
        cmp #' '|$80
        bne @place
        lda #'*'|$80
        jsr poke
        dec left
        bne @place
        lda #GEMS
        sta left

@frame: lda KBD                 ; Esc: back to the menu
        bpl :+
        sta KBDSTRB
        cmp #$9B
        bne :+
        rts
:       jsr gio_read            ; A = bits, X = direction 0-8
        sta bits
        stx dir
        jsr show_status
        lda bits                ; the fire button: run (a move every frame)
        and #GIO_FIRE
        bne @move
        inc tick                ; else a move every other frame
        lda tick
        lsr a
        bcs @wait
@move:  jsr step
        lda left
        beq @won
@wait:  jsr delay
        jmp @frame

@won:   ldx #8
        ldy #12
        jsr text
        .byte " ALL GEMS! FIRE: AGAIN ",0
@up:    jsr gio_read            ; wait for fire to be let go, then pressed
        and #GIO_FIRE
        bne @up
@dn:    lda KBD
        bpl :+
        sta KBDSTRB
        cmp #$9B
        bne :+
        rts
:       jsr gio_read
        and #GIO_FIRE
        beq @dn
        jmp game

; step: the @ one place in the direction the stick shows (dir 1, 3, 5, 7;
; gio_4way leaves no diagonals)
step:   ldx px
        ldy py
        lda dir
        cmp #1                  ; up
        bne :+
        cpy #TOP
        beq @no
        dey
:       cmp #5                  ; down
        bne :+
        cpy #BOTTOM
        beq @no
        iny
:       cmp #7                  ; left
        bne :+
        cpx #0
        beq @no
        dex
:       cmp #3                  ; right
        bne :+
        cpx #39
        beq @no
        inx
:       cpx px
        bne @go
        cpy py
        bne @go
@no:    rts
@go:    stx nx
        sty ny
        ldx px                  ; rub out the old @
        ldy py
        lda #' '|$80
        jsr poke
        ldx nx
        ldy ny
        stx px
        sty py
        jsr peek                ; a gem there?
        cmp #'*'|$80
        bne draw_me
        dec left
        ; fall through
draw_me:
        ldx px
        ldy py
        lda #'@'|$80
        jmp poke

; show_status: what gio_read gave this frame, on the bottom line
show_status:
        ldx #0
        ldy #STATUS
        jsr text
        .byte "DIR ",0
        lda dir
        ora #'0'|$80
        sta (SCR),y             ; text leaves Y at the next column
        iny
        sty tmp
        ldx tmp
        ldy #STATUS
        jsr text
        .byte "  BITS ",0
        lda bits
        jsr hex
        iny
        lda #' '|$80
        sta (SCR),y
        iny
        lda #GIO_FIRE           ; the buttons by name
        ldx #'F'
        jsr flag
        lda #GIO_BUTTON1
        ldx #'1'
        jsr flag
        lda #' '|$80
        sta (SCR),y
        iny
        lda #'G'|$80
        sta (SCR),y
        iny
        lda #'E'|$80
        sta (SCR),y
        iny
        lda #'M'|$80
        sta (SCR),y
        iny
        lda #'S'|$80
        sta (SCR),y
        iny
        lda #' '|$80
        sta (SCR),y
        iny
        lda left
        ora #'0'|$80
        sta (SCR),y
        rts

; flag: A = a button bit, X = its letter: the letter if pressed, else '-'
flag:   and bits
        beq :+
        txa
        ora #$80
        bne @p
:       lda #'-'|$80
@p:     sta (SCR),y
        iny
        rts

hex:    pha                     ; A as two hex digits at (SCR),Y
        lsr a
        lsr a
        lsr a
        lsr a
        jsr @d
        pla
        and #$0F
@d:     cmp #10
        bcc :+
        adc #6                  ; C set: +7
:       adc #'0'|$80
        sta (SCR),y
        iny
        rts

; ===========================================================================
; The screen, written directly (no COUT)
; ===========================================================================

; row: Y = row 0-23 -> SCR = its first byte
row:    lda rowlo,y
        sta SCR
        lda rowhi,y
        sta SCR+1
        rts

peek:   sty col                 ; X = column, Y = row -> A = the character
        jsr row                 ; (X and Y kept)
        txa
        tay
        lda (SCR),y
        ldy col
        rts

poke:   sty col                 ; A = a character, X = column, Y = row
        pha                     ; (X and Y kept)
        jsr row
        txa
        tay
        pla
        sta (SCR),y
        ldy col
        rts

; text: X = column, Y = row; JSR text / .byte "TEXT",0. Leaves Y = the
; column after it, SCR = the row.
text:   jsr row
        stx col
        pla
        sta SRC
        pla
        sta SRC+1
@l:     inc SRC
        bne :+
        inc SRC+1
:       ldy #0
        lda (SRC),y
        beq @d
        ora #$80
        ldy col
        sta (SCR),y
        inc col
        bne @l
@d:     ldy col
        lda SRC+1
        pha
        lda SRC
        pha
        rts

rowlo:  .byte $00,$80,$00,$80,$00,$80,$00,$80
        .byte $28,$A8,$28,$A8,$28,$A8,$28,$A8
        .byte $50,$D0,$50,$D0,$50,$D0,$50,$D0
rowhi:  .byte $04,$04,$05,$05,$06,$06,$07,$07
        .byte $04,$04,$05,$05,$06,$06,$07,$07
        .byte $04,$04,$05,$05,$06,$06,$07,$07

; random: A = the next of 255 values (an 8-bit Galois shift register)
random: lda seed
        bne :+
        lda #1                  ; never 0 (it would stay 0)
:       asl a
        bcc :+
        eor #$1D
:       sta seed
        rts

; delay: about 60 ms at 1 MHz: a walk is about 8 places a second, a run 16
delay:  ldx #48
@o:     ldy #0
@i:     dey
        bne @i
        dex
        bne @o
        rts

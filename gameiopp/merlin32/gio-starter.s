*
* The Merlin-32 version of gio-starter.s (ca65), made from it: change gio-starter.s, not this file.
* ---------------------------------------------------------------------------
* gio-starter.s - GEM GRAB, a starter game for the Game I/O++ API (ca65)
*
* Copyright (c) 2026 Patrick Montelo. SPDX-License-Identifier: MIT
* (published with its LICENSE in github.com/RetroEndeavors/re-apple2-apis)
*
* How a game uses gio.s, start to finish:
*   1. gio_probe: is a Game I/O++ in the game socket? (The game also works
*      without one: a plain Apple joystick, or a real Joyport.)
*   2. A menu: A for an Apple joystick, J for a Joyport (Atari stick).
*   3. gio_setmode puts the Game I/O++ in that mode, so a Bluetooth or USB
*      controller drives what the game reads. gio_input follows it.
*   4. The game: gio_read once a frame -> A = the button and direction
*      bits, X = the direction 0-8. The status line shows both.
*   5. On the way out: gio_setmode with GIO_MODE_BACK gives the card back
*      the mode it was in before the game changed it.
*
* The game: walk the @ over the eight gems (*) on a text screen. Hold the
* fire button (PB0 on an Apple joystick) to run. Esc goes back to the menu,
* Q at the menu leaves. Any Apple with 48K; a BIN at $6000 for ProDOS and
* DOS 3.3 (BRUN GIO.STARTER). No OS calls but the exit ($3D0).
*
* Build:  ca65 gio-starter.s -o gio-starter.o
*         ld65 -C gio-starter.cfg -o GIO.STARTER gio-starter.o
* ---------------------------------------------------------------------------


                ORG   $6000
                TYP   $06       ; a ProDOS BIN file
                DSK   GIO.STARTER
GIO_READ_ONLY   EQU   0
GIO_NO_4WAY     EQU   0
GIO_ZP          EQU   $EB       ; gio_command's two bytes, put back after

SCR             EQU   $06       ; a screen row (two bytes)
SRC             EQU   $08       ; text to print (two bytes)

KBD             EQU   $C000
KBDSTRB         EQU   $C010
TXTSET          EQU   $C051     ; text, not graphics
TXTPAGE1        EQU   $C054
HOME            EQU   $FC58
WARM            EQU   $03D0

TOP             EQU   2         ; the field: rows 2-21, columns 0-39
BOTTOM          EQU   21
STATUS          EQU   23        ; the status line
GEMS            EQU   8

start           JMP   main

                PUT   gio.s

card            DFB   0         ; 1 = a Game I/O++ answered gio_probe
px              DFB   0         ; the @
py              DFB   0
left            DFB   0         ; gems still on the field
tick            DFB   0
seed            DFB   $A5
tmp             DFB   0
col             DFB   0
nx              DFB   0         ; where the @ goes next
ny              DFB   0
bits            DFB   0         ; this frame's gio_read: A
dir             DFB   0         ;                        X

* ===========================================================================
* 1. Is there a Game I/O++?
* ===========================================================================
main            CLD
                STA   TXTSET
                STA   TXTPAGE1
                JSR   gio_probe ; also sets gio_machine (for button 3 on a IIgs)
                LDA   #0
                ROL
                EOR   #1
                STA   card      ; C clear = found -> 1

* ===========================================================================
* 2. The menu
* ===========================================================================
menu            JSR   HOME
                LDX   #10
                LDY   #4
                JSR   text
                ASC   'G E M   G R A B'
                DFB   0
                LDX   #5
                LDY   #8
                JSR   text
                ASC   'A  APPLE JOYSTICK'
                DFB   0
                LDX   #5
                LDY   #10
                JSR   text
                ASC   'J  JOYPORT (ATARI STICK)'
                DFB   0
                LDX   #5
                LDY   #12
                JSR   text
                ASC   'Q  QUIT'
                DFB   0
                LDX   #5
                LDY   #16
                LDA   card
                BEQ   menu__none
                JSR   text
                ASC   'GAME I/O++ FOUND'
                DFB   0
                JMP   menu__key
menu__none      JSR   text
                ASC   'NO GAME I/O++: A PLAIN STICK WORKS'
                DFB   0
menu__key       INC   seed      ; the gems' places come from the wait
                LDA   KBD
                BPL   menu__key
                STA   KBDSTRB
                AND   #$5F      ; upper case
                CMP   #'A'
                BEQ   menu__apple
                CMP   #'J'
                BEQ   menu__joyport
                CMP   #'Q'
                BEQ   quit
                JMP   menu__key

* ===========================================================================
* 3. Put the Game I/O++ in the mode the player chose
* ===========================================================================
menu__apple     LDA   #GIO_IN_APPLE ; read an Apple joystick (PDL0/PDL1, PB0-PB2)
                LDX   #GIO_MODE_APPLE
                JMP   menu__set
menu__joyport
                LDA   #GIO_IN_STICK1 ; read Joyport stick 1
                LDX   #GIO_MODE_ATARI
menu__set       STA   gio_input ; for a plain stick or a real Joyport
                LDA   card
                BEQ   menu__go
                TXA
                JSR   gio_setmode ; the card: its controllers now act as that
menu__go        LDA   #1        ; a grid game: 4 directions, so a diagonal
                STA   gio_4way  ; turns a corner instead of going nowhere
                JSR   game
                JMP   menu

* ===========================================================================
* 5. Leaving: give the card back the mode it had before the game
* ===========================================================================
quit            LDA   card
                BEQ   quit__1
                LDA   #GIO_MODE_BACK
                JSR   gio_setmode
quit__1         JSR   HOME
                JMP   WARM

* ===========================================================================
* 4. The game
* ===========================================================================
game            JSR   HOME
                LDX   #0
                LDY   #0
                JSR   text
                ASC   'GEM GRAB  FIRE: RUN  ESC: MENU'
                DFB   0
                LDA   #20       ; the @ starts in the middle
                STA   px
                LDA   #12
                STA   py
                JSR   draw_me   ; first, so no gem lands under it
                LDA   #GEMS
                STA   left
game__place     JSR   random    ; a gem somewhere empty
                AND   #$3F
                CMP   #40
                BCS   game__place
                TAX
game__row       JSR   random
                AND   #$1F
                CMP   #BOTTOM-TOP+1
                BCS   game__row
                ADC   #TOP
                TAY
                JSR   peek
                CMP   #$A0
                BNE   game__place
                LDA   #$AA
                JSR   poke
                DEC   left
                BNE   game__place
                LDA   #GEMS
                STA   left

game__frame     LDA   KBD       ; Esc: back to the menu
                BPL   game__1
                STA   KBDSTRB
                CMP   #$9B
                BNE   game__1
                RTS
game__1         JSR   gio_read  ; A = bits, X = direction 0-8
                STA   bits
                STX   dir
                JSR   show_status
                LDA   bits      ; the fire button: run (a move every frame)
                AND   #GIO_FIRE
                BNE   game__move
                INC   tick      ; else a move every other frame
                LDA   tick
                LSR
                BCS   game__wait
game__move      JSR   step
                LDA   left
                BEQ   game__won
game__wait      JSR   delay
                JMP   game__frame

game__won       LDX   #8
                LDY   #12
                JSR   text
                ASC   ' ALL GEMS! FIRE: AGAIN '
                DFB   0
game__up        JSR   gio_read  ; wait for fire to be let go, then pressed
                AND   #GIO_FIRE
                BNE   game__up
game__dn        LDA   KBD
                BPL   game__2
                STA   KBDSTRB
                CMP   #$9B
                BNE   game__2
                RTS
game__2         JSR   gio_read
                AND   #GIO_FIRE
                BEQ   game__dn
                JMP   game

* step: the @ one place in the direction the stick shows (dir 1, 3, 5, 7;
* gio_4way leaves no diagonals)
step            LDX   px
                LDY   py
                LDA   dir
                CMP   #1        ; up
                BNE   step__1
                CPY   #TOP
                BEQ   step__no
                DEY
step__1         CMP   #5        ; down
                BNE   step__2
                CPY   #BOTTOM
                BEQ   step__no
                INY
step__2         CMP   #7        ; left
                BNE   step__3
                CPX   #0
                BEQ   step__no
                DEX
step__3         CMP   #3        ; right
                BNE   step__4
                CPX   #39
                BEQ   step__no
                INX
step__4         CPX   px
                BNE   step__go
                CPY   py
                BNE   step__go
step__no        RTS
step__go        STX   nx
                STY   ny
                LDX   px        ; rub out the old @
                LDY   py
                LDA   #$A0
                JSR   poke
                LDX   nx
                LDY   ny
                STX   px
                STY   py
                JSR   peek      ; a gem there?
                CMP   #$AA
                BNE   draw_me
                DEC   left
        ; fall through
draw_me
                LDX   px
                LDY   py
                LDA   #$C0
                JMP   poke

* show_status: what gio_read gave this frame, on the bottom line
show_status
                LDX   #0
                LDY   #STATUS
                JSR   text
                ASC   'DIR '
                DFB   0
                LDA   dir
                ORA   #$B0
                STA   (SCR),y   ; text leaves Y at the next column
                INY
                STY   tmp
                LDX   tmp
                LDY   #STATUS
                JSR   text
                ASC   '  BITS '
                DFB   0
                LDA   bits
                JSR   hex
                INY
                LDA   #$A0
                STA   (SCR),y
                INY
                LDA   #GIO_FIRE ; the buttons by name
                LDX   #'F'
                JSR   flag
                LDA   #GIO_BUTTON1
                LDX   #'1'
                JSR   flag
                LDA   #$A0
                STA   (SCR),y
                INY
                LDA   #$C7
                STA   (SCR),y
                INY
                LDA   #$C5
                STA   (SCR),y
                INY
                LDA   #$CD
                STA   (SCR),y
                INY
                LDA   #$D3
                STA   (SCR),y
                INY
                LDA   #$A0
                STA   (SCR),y
                INY
                LDA   left
                ORA   #$B0
                STA   (SCR),y
                RTS

* flag: A = a button bit, X = its letter: the letter if pressed, else '-'
flag            AND   bits
                BEQ   flag__1
                TXA
                ORA   #$80
                BNE   flag__p
flag__1         LDA   #$AD
flag__p         STA   (SCR),y
                INY
                RTS

hex             PHA             ; A as two hex digits at (SCR),Y
                LSR
                LSR
                LSR
                LSR
                JSR   hex__d
                PLA
                AND   #$0F
hex__d          CMP   #10
                BCC   hex__1
                ADC   #6        ; C set: +7
hex__1          ADC   #$B0
                STA   (SCR),y
                INY
                RTS

* ===========================================================================
* The screen, written directly (no COUT)
* ===========================================================================

* row: Y = row 0-23 -> SCR = its first byte
row             LDA   rowlo,y
                STA   SCR
                LDA   rowhi,y
                STA   SCR+1
                RTS

peek            STY   col       ; X = column, Y = row -> A = the character
                JSR   row       ; (X and Y kept)
                TXA
                TAY
                LDA   (SCR),y
                LDY   col
                RTS

poke            STY   col       ; A = a character, X = column, Y = row
                PHA             ; (X and Y kept)
                JSR   row
                TXA
                TAY
                PLA
                STA   (SCR),y
                LDY   col
                RTS

* text: X = column, Y = row; JSR text / .byte "TEXT",0. Leaves Y = the
* column after it, SCR = the row.
text            JSR   row
                STX   col
                PLA
                STA   SRC
                PLA
                STA   SRC+1
text__l         INC   SRC
                BNE   text__1
                INC   SRC+1
text__1         LDY   #0
                LDA   (SRC),y
                BEQ   text__d
                ORA   #$80
                LDY   col
                STA   (SCR),y
                INC   col
                BNE   text__l
text__d         LDY   col
                LDA   SRC+1
                PHA
                LDA   SRC
                PHA
                RTS

rowlo           DFB   $00,$80,$00,$80,$00,$80,$00,$80
                DFB   $28,$A8,$28,$A8,$28,$A8,$28,$A8
                DFB   $50,$D0,$50,$D0,$50,$D0,$50,$D0
rowhi           DFB   $04,$04,$05,$05,$06,$06,$07,$07
                DFB   $04,$04,$05,$05,$06,$06,$07,$07
                DFB   $04,$04,$05,$05,$06,$06,$07,$07

* random: A = the next of 255 values (an 8-bit Galois shift register)
random          LDA   seed
                BNE   random__1
                LDA   #1        ; never 0 (it would stay 0)
random__1       ASL
                BCC   random__2
                EOR   #$1D
random__2       STA   seed
                RTS

* delay: about 60 ms at 1 MHz: a walk is about 8 places a second, a run 16
delay           LDX   #48
delay__o        LDY   #0
delay__i        DEY
                BNE   delay__i
                DEX
                BNE   delay__o
                RTS

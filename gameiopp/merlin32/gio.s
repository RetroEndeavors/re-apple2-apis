*
* The Merlin-32 version of gio.s (ca65), made from it: change gio.s, not this file.
*
* Merlin-32 can't ask whether a name is defined, so define all three before
* PUT gio.s (0 = the full API; 1 leaves the part out; GIO_ZP is the two
* zero page bytes):
*   GIO_ZP        EQU $06
*   GIO_READ_ONLY EQU 0
*   GIO_NO_4WAY   EQU 0
* ---------------------------------------------------------------------------
* gio.s - Game I/O++ developer API for the 6502 (ca65)
*
*   *** Preliminary: the calls may still change before the first release. ***
*   Card side: firmware 0.9.15 or later. The developer guide is on the
*   Game I/O++ page at retroendeavors.com.
*
* Copyright (c) 2026 Patrick Montelo. SPDX-License-Identifier: MIT
* (published with its LICENSE in github.com/RetroEndeavors/re-apple2-apis)
*
* Reads an Apple joystick, Apple paddles or a Joyport (Atari sticks, 4 or 8
* directions) the same way whether the controller is a Game I/O++, a real
* Joyport or a plain Apple joystick, finds out whether a Game I/O++ is in the
* game socket, and switches its mode from software.
*
* - Any Apple ][, ][+, //e or IIgs with 48K. No ROM, DOS or ProDOS calls,
*   except gio_which (two ROM ID bytes and the IIgs check), which gio_probe
*   calls unless gio_machine is set first.
* - Assembles at any address (.include it, or link the object). No
*   self-modifying code.
* - Zero page: two bytes, GIO_ZP and GIO_ZP+1, only inside gio_command, and
*   put back as they were. Define GIO_ZP before the .include to move them.
* - Registers: A, X and Y are changed unless a routine says otherwise.
* - The two paddle timing loops must each sit within one page: a branch to
*   another page takes a cycle more, and gio_read_paddle would count 12
*   cycles, not PDL()'s 11 (a centred stick read 118, not 128). They come
*   first in the code, so gio.s starting at or near a page start is fine;
*   elsewhere the assembler (or linker) stops with a message if one
*   crosses, and a few bytes (.res) before the .include move it.
*
* Build choices (define before the .include, as GIO_READ_ONLY = 1):
*   GIO_READ_ONLY   the reads only: no gio_probe, gio_setmode or link, no
*                   zero page. For games that leave the mode to the player
*                   (View + D-pad on a controller).
*   GIO_NO_4WAY     no 4-direction filter (gio_4way): 8 directions only.
*
* The routines, each called with JSR:
*   gio_probe         is a Game I/O++ there?            C clear = yes
*   gio_setmode       A = GIO_MODE_xxx                  C clear = done
*   gio_read          the controller chosen in gio_input -> A = bits, X = direction 0-8
*   gio_read_joyport  X = 0 stick 1, 1 stick 2          -> A = bits
*   gio_read_joy4     X = 0 stick 1, 1 stick 2          -> A = bits, X = direction (4, the quickest)
*   gio_read_apple    joystick on PDL0/PDL1 + buttons   -> A = bits, X/Y = axes
*   gio_read_paddle   X = 0-3                           -> Y = value, as PDL(X)
*   gio_which         which Apple (gio_machine)
*   gio_open / gio_xfer / gio_rx / gio_close / gio_command   the console link
* Not in GIO_READ_ONLY builds: gio_probe, gio_setmode and the link.
* ---------------------------------------------------------------------------

* GIO_ZP: defined before PUT gio.s (see the top)

* ---- What gio_read and friends return in A --------------------------------
GIO_FIRE        EQU   $01       ; button 0 / Joyport fire
GIO_LEFT        EQU   $02
GIO_RIGHT       EQU   $04
GIO_UP          EQU   $08
GIO_DOWN        EQU   $10
GIO_BUTTON1     EQU   $20       ; Apple joystick only
GIO_BUTTON2     EQU   $40       ; Apple joystick only
GIO_BUTTON3     EQU   $80       ; Apple joystick on a IIgs only (PB3)

* ---- gio_input: which controller gio_read reads ---------------------------
GIO_IN_APPLE    EQU   0         ; Apple joystick: PDL0/PDL1, PB0-PB2 (PB3)
GIO_IN_STICK1   EQU   1         ; Joyport, Atari stick 1
GIO_IN_STICK2   EQU   2         ; Joyport, Atari stick 2

* ---- gio_setmode --------------------------------------------------------
GIO_MODE_APPLE  EQU   0         ; "mode apple"
GIO_MODE_ATARI  EQU   1         ; "mode atari" (Joyport, Atari sticks)
GIO_MODE_PADDLES EQU   2        ; "mode joyport-paddles"
GIO_MODE_BACK   EQU   3         ; "mode back": the mode before the program changed it

* ---- gio_machine --------------------------------------------------------
GIO_M_UNKNOWN   EQU   0
GIO_M_IIPLUS    EQU   1         ; ][ or ][+
GIO_M_IIE       EQU   2         ; //e (or a //c: no game socket, no Game I/O++)
GIO_M_IIGS      EQU   3

* ---- The link (the guide's link chapter) ------------------------------------
GIO_PROTO       EQU   $01       ; protocol version, sent after the knock
GIO_CLOSE       EQU   $80       ; Apple -> card: close the session
GIO_ST_OK       EQU   $80       ; card -> Apple: answer ends, command done
GIO_ST_FAILED   EQU   $81       ;   ... unknown, or not offered from the Apple
GIO_ST_REFUSED  EQU   $83       ;   ... no session now (a firmware update runs)
GIO_HELLO_TRIES EQU   1024      ; idle bytes to wait for the card's hello

* ---- Soft switches --------------------------------------------------------
AN0_OFF         EQU   $C058     ; +1 = on
AN1_OFF         EQU   $C05A
AN2_OFF         EQU   $C05C
PB3             EQU   $C060     ; IIgs only (cassette input elsewhere)
PB0             EQU   $C061
PB1             EQU   $C062
PB2             EQU   $C063
PDL0            EQU   $C064
PDL1            EQU   $C065
PTRIG           EQU   $C070

* Apple joystick to directions: below LO = left/up, HI or more = right/down,
* in gio_read_apple's loop counts (43 cycles each; PDL() 64 ~ 18, 192 ~ 52).
GIO_AXIS_LO     EQU   18
GIO_AXIS_HI     EQU   52
GIO_AXIS_CAP    EQU   80        ; give up on an axis with nothing plugged in

* ===========================================================================
* Data (inside the module, so it moves with it)
* ===========================================================================
gio_input       DFB   GIO_IN_APPLE
gio_machine     DFB   GIO_M_UNKNOWN
gio_x           DFB   0         ; gio_read_apple's axes (loop counts)
gio_y           DFB   0
gio_t           DFB   0         ; work byte
                DO    GIO_NO_4WAY
                ELSE            ; assembled when GIO_NO_4WAY is 0
gio_4way        DFB   0         ; 1 = gio_read gives 4 directions, not 8
gio_prev_raw    DFB   0         ; 4-way filter
gio_prev_out    DFB   0
                FIN
                DO    GIO_READ_ONLY
                ELSE            ; assembled when GIO_READ_ONLY is 0
gio_found       DFB   0         ; 1 = a Game I/O++ answered gio_probe
gio_version     DFB   0         ; its firmware: major << 4 | minor (0.9 = $09)
gio_mode        DFB   0         ; its mode at the last answer (GIO_MODE_xxx)
gio_status      DFB   0         ; last command's status (GIO_ST_xxx)
gio_text        DS    24        ; gio_command: the answer's first line, 0 at the end
gio_tn          DFB   0
gio_o           DFB   0         ; work bytes
gio_i           DFB   0
gio_an2         DFB   0         ; where this code left AN2
gio_nonce       DFB   $5A
gio_cnt         DA    0
                FIN

* ===========================================================================
* gio_read_paddle: X = 0-3 -> Y = 0-255, timed exactly as the Monitor's
* PDL() read (11 cycles a count), so a Game I/O++ gives the value it was
* asked for. It first waits for that paddle's timer to finish, so two reads
* in a row (PDL0 then PDL1, or after gio_read_apple) both come out right.
* No ROM call, so it works with the language card banked in.
* ===========================================================================
gio_read_paddle
                LDY   #0        ; that paddle's timer may still run from an
gio_read_paddle__wait LDA   PDL0,x ; earlier trigger (the 558 doesn't start again
                BPL   gio_read_paddle__go ; while it runs): wait for it, ~3.8 ms at most
                NOP
                NOP
                DEY
                BNE   gio_read_paddle__wait
gio_read_paddle__go LDA   PTRIG
                LDY   #0
                NOP
                NOP
gio_read_paddle__count LDA   PDL0,x ; 4
                BPL   gio_read_paddle__end ; 2
                INY             ; 2
                BNE   gio_read_paddle__count ; 3
                ERR   */256-{gio_read_paddle__count/256} ; gio.s: gio_read_paddle's loop crosses a page (12 cycles a count, not PDL()'s 11): move gio.s a few bytes
                DEY             ; ran out: 255
gio_read_paddle__end RTS

* ===========================================================================
* gio_read_apple: Apple joystick -> A = GIO_ bits, X = gio_x, Y = gio_y
* Both axes are timed in one loop (about half the time of two PDL() reads);
* the directions come from GIO_AXIS_LO/HI. Use gio_read_paddle for values
* that match PDL().
* ===========================================================================
gio_read_apple
                LDA   #0
                STA   gio_t
                LDA   PB1       ; buttons are active high
                ASL
                ROR   gio_t
                LDA   PB2
                ASL
                ROR   gio_t
                CLC             ; no PB3 off a IIgs ($C060 is the cassette in)
                LDA   gio_machine
                CMP   #GIO_M_IIGS
                BNE   gio_read_apple__1
                LDA   PB3       ; IIgs: PB3 (pin 9)
                ASL
gio_read_apple__1 ROR   gio_t   ; bits 7-5 = PB3 PB2 PB1
                LDA   PB0
                ASL             ; C = PB0
                LDA   gio_t
                AND   #$E0
                ADC   #0        ; bit 0 = PB0
                STA   gio_t

                LDY   #0        ; the timers may still run from an earlier
gio_read_apple__wait LDA   PDL0 ; read (a 558 doesn't start again while it
                ORA   PDL1      ; runs): wait for both, ~4.4 ms at most
                BPL   gio_read_apple__go
                NOP
                DEY
                BNE   gio_read_apple__wait
gio_read_apple__go LDA   PTRIG  ; start the four timers
                LDX   #0
                LDY   #0
gio_read_apple__loop LDA   PDL0 ; 4
                ASL             ; 2   C = still timing
                TXA             ; 2
                ADC   #0        ; 2
                TAX             ; 2
                LDA   PDL1      ; 4
                ASL             ; 2
                TYA             ; 2
                ADC   #0        ; 2
                TAY             ; 2
                CPX   #GIO_AXIS_CAP ; 2
                BCS   gio_read_apple__done ; 2
                CPY   #GIO_AXIS_CAP ; 2
                BCS   gio_read_apple__done ; 2
                LDA   PDL0      ; 4
                ORA   PDL1      ; 4
                BMI   gio_read_apple__loop ; 3   = 43 cycles a count
                ERR   */256-{gio_read_apple__loop/256} ; gio.s: gio_read_apple's loop crosses a page (a branch to another page takes a cycle more): move gio.s a few bytes
gio_read_apple__done STX   gio_x
                STY   gio_y
                LDA   gio_t
                CPX   #GIO_AXIS_LO
                BCS   gio_read_apple__2
                ORA   #GIO_LEFT
gio_read_apple__2 CPX   #GIO_AXIS_HI
                BCC   gio_read_apple__3
                ORA   #GIO_RIGHT
gio_read_apple__3 CPY   #GIO_AXIS_LO
                BCS   gio_read_apple__4
                ORA   #GIO_UP
gio_read_apple__4 CPY   #GIO_AXIS_HI
                BCC   gio_read_apple__5
                ORA   #GIO_DOWN
gio_read_apple__5 RTS

* ===========================================================================
* gio_read_joyport: X = 0 (stick 1) or 1 (stick 2) -> A = GIO_ bits
* Works with a Game I/O++ in "mode atari" and with a real Joyport switched
* to Atari. All 8 directions; gio_read applies the 4-way filter. X and Y
* are kept. 61 to 66 cycles with the JSR.
* ===========================================================================
gio_read_joyport
                LDA   AN0_OFF,x ; AN0 off = stick 1, on = stick 2
                LDA   AN1_OFF   ; AN1 off: PB1 left, PB2 right
                LDA   #0        ; (Joyport lines: 0 = pressed)
                BIT   PB0       ; fire
                BMI   gio_read_joyport__1
                ORA   #GIO_FIRE
gio_read_joyport__1 BIT   PB1   ; left
                BMI   gio_read_joyport__2
                ORA   #GIO_LEFT
gio_read_joyport__2 BIT   PB2   ; right
                BMI   gio_read_joyport__3
                ORA   #GIO_RIGHT
gio_read_joyport__3 BIT   AN1_OFF+1 ; AN1 on: PB1 up, PB2 down
                BIT   PB1       ; up (4 cycles after the switch, as Boulder Dash)
                BMI   gio_read_joyport__4
                ORA   #GIO_UP
gio_read_joyport__4 BIT   PB2   ; down
                BMI   gio_read_joyport__5
                ORA   #GIO_DOWN
gio_read_joyport__5 RTS

* ===========================================================================
* gio_read_joy4: X = 0 (stick 1) or 1 (stick 2) -> A = GIO_ bits with one
* direction at most, X = that direction (0 none, 1 up, 3 right, 5 down,
* 7 left), Y kept. As Boulder Dash reads the Joyport: left, right, up, down
* are looked at in that order and the first one held wins, so it is the
* quickest read: 43 to 65 cycles with the JSR. For a game on a grid that
* wants 4 directions and speed; gio_read with gio_4way turns corners better
* (the axis pressed most recently wins).
* ===========================================================================
gio_read_joy4
                LDA   AN0_OFF,x ; AN0 off = stick 1, on = stick 2
                LDA   AN1_OFF   ; AN1 off: PB1 left, PB2 right
                LDA   PB0       ; fire: bit 7 = 0 pressed
                ASL             ; C = 1 released
                LDA   #0
                ROL
                EOR   #GIO_FIRE ; A = GIO_FIRE if pressed
                BIT   PB1
                BPL   gio_read_joy4__left
                BIT   PB2
                BPL   gio_read_joy4__right
                BIT   AN1_OFF+1 ; AN1 on: PB1 up, PB2 down
                BIT   PB1       ; (4 cycles after the switch, as Boulder Dash)
                BPL   gio_read_joy4__up
                BIT   PB2
                BPL   gio_read_joy4__down
                LDX   #0
                RTS
gio_read_joy4__left ORA   #GIO_LEFT
                LDX   #7
                RTS
gio_read_joy4__right ORA   #GIO_RIGHT
                LDX   #3
                RTS
gio_read_joy4__up ORA   #GIO_UP
                LDX   #1
                RTS
gio_read_joy4__down ORA   #GIO_DOWN
                LDX   #5
                RTS

* ===========================================================================
* gio_read: reads the controller gio_input names.
*   -> A = GIO_ bits (4-way filtered if gio_4way), Y = the same bits,
*      X = direction 0-8:
*      0 none, 1 up, 2 up-right, 3 right, 4 down-right, 5 down,
*      6 down-left, 7 left, 8 up-left (for Applesoft's ON X GOTO).
* ===========================================================================
gio_read
                LDX   gio_input
                BNE   gio_read__joy
                JSR   gio_read_apple
                JMP   gio_read__got
gio_read__joy   DEX             ; stick 1 -> 0, stick 2 -> 1
                JSR   gio_read_joyport
gio_read__got
                DO    GIO_NO_4WAY
                ELSE            ; assembled when GIO_NO_4WAY is 0
                LDX   gio_4way
                BEQ   gio_read__dir
                JSR   gio_four
                FIN
gio_read__dir   TAY             ; the bits, kept in Y
                LSR
                AND   #$0F      ; left right up down
                TAX
                LDA   gio_dirs,x
                TAX
                TYA
                RTS

gio_dirs        DFB   0,7,3,0,1,8,2,1,5,6,4,5,0,7,3,0

                DO    GIO_NO_4WAY
                ELSE            ; assembled when GIO_NO_4WAY is 0
* 4-way: on a diagonal, the axis pressed most recently wins (turning a
* corner works); a diagonal held on keeps the direction it gave last time.
gio_four
                TAX             ; the bits, kept in X
                AND   #$18
                BEQ   gio_four__one
                TXA
                AND   #$06
                BEQ   gio_four__one
                LDA   gio_prev_raw ; a diagonal: which axis is new?
                AND   #$18
                BEQ   gio_four__v ; vertical wasn't held: it is the new one
                LDA   gio_prev_raw
                AND   #$06
                BEQ   gio_four__h ; horizontal wasn't held: it is the new one
                LDA   gio_prev_out ; both held before: keep last time's axis
                AND   #$18
                BNE   gio_four__v
gio_four__h     TXA
                AND   #$E7
                BNE   gio_four__set ; (never 0: left or right is held)
gio_four__v     TXA
                AND   #$F9
gio_four__set   STA   gio_prev_out
                STX   gio_prev_raw
                RTS
gio_four__one   STX   gio_prev_raw ; not a diagonal: as it is
                STX   gio_prev_out
                TXA
                RTS
                FIN

                DO    GIO_READ_ONLY
                ELSE            ; assembled when GIO_READ_ONLY is 0
* ===========================================================================
* The link (the developer guide's link chapter). One byte each way per gio_xfer.
* ===========================================================================
* gio_rx: sends $00 (nothing to say) -> A = the card's byte. X, Y changed.
gio_rx          LDA   #0
* gio_xfer: A = byte to the card -> A = byte from the card. X, Y changed.
* Per pair of bits: AN1, AN0 = the Apple's two bits; then PB1, PB0 are read
* (the card's two bits, shown since the last AN2 edge); then AN2 is turned
* over, which is when the card takes AN1/AN0. ~75 cycles a pair.
gio_xfer
                STA   gio_o
                LDY   #4
gio_xfer__pair  LDA   #0
                ASL   gio_o     ; the pair's high bit
                ROL
                TAX
                LDA   AN1_OFF,x ; AN1 = it
                LDA   #0
                ASL   gio_o
                ROL
                TAX
                LDA   AN0_OFF,x ; AN0 = the low bit
                LDA   PB1       ; the card's high bit
                ASL
                ROL   gio_i
                LDA   PB0       ; ... and its low bit
                ASL
                ROL   gio_i
                LDA   gio_an2
                EOR   #1
                STA   gio_an2
                TAX
                LDA   AN2_OFF,x ; the edge
                DEY
                BNE   gio_xfer__pair
                LDA   gio_i
                RTS

* gio_open: knock, then wait for the card's hello.
*   -> C clear: a session is open; gio_version and gio_mode are set.
*      C set: no Game I/O++ answered (up to ~0.43 s at 1 MHz).
gio_open
                JSR   gio_quiet ; a known start: AN0, AN1, then AN2 off, so
                PHP             ; any edge made here carries "00"
                SEI             ; the knock's edges must come < 2 ms apart
                LDX   #0
gio_open__knock LDA   gio_knock,x ; $00 (puts a half-matched card back at its
                STX   gio_t     ; start), "GIO+" (16 AN2 edges), then
                JSR   gio_xfer  ; session byte 0: the protocol
                LDX   gio_t
                INX
                CPX   #6
                BNE   gio_open__knock
                PLP
                LDA   gio_machine ; byte 1: which Apple
                JSR   gio_xfer
                INC   gio_nonce
                LDA   gio_nonce ; byte 2: the card must give it back inverted
                JSR   gio_xfer
                LDA   #<GIO_HELLO_TRIES
                STA   gio_cnt
                LDA   #>GIO_HELLO_TRIES
                STA   gio_cnt+1
gio_open__wait  JSR   gio_rx
                CMP   #'G'
                BEQ   gio_open__hello
                DEC   gio_cnt
                BNE   gio_open__wait
                DEC   gio_cnt+1
                BPL   gio_open__wait
gio_open__none  JSR   gio_quiet ; leaves the annunciators off
                SEC
                RTS
gio_open__hello JSR   gio_rx
                CMP   #GIO_PROTO
                BNE   gio_open__none
                JSR   gio_rx
                EOR   #$FF
                CMP   gio_nonce
                BNE   gio_open__none
                JSR   gio_rx
                STA   gio_version
                JSR   gio_rx
                STA   gio_mode
                CLC
                RTS

gio_knock       DFB   $00
                ASC   'GIO+'
                DFB   GIO_PROTO

* gio_close: ends the session; the card shows the controllers again.
gio_close
                LDA   #GIO_CLOSE
                JSR   gio_xfer
                JSR   gio_rx    ; the card acts on a whole byte: one more
gio_quiet
                LDA   AN0_OFF   ; leave AN0 and AN1 off (a Joyport's reset
                LDA   AN1_OFF   ; state), and AN2 off
                LDA   AN2_OFF
                LDA   #0
                STA   gio_an2
                RTS

* gio_command: a session must be open. A/Y = address of a command line
* (low/high, ending in 0), the USB console's words: "mode atari".
*   -> A = status (GIO_ST_xxx), C clear if it was GIO_ST_OK; gio_mode set;
*      the answer's first line (up to 23 characters, without its CR) in
*      gio_text, ending in a 0. The rest of the answer is skipped (a
*      program that wants it all sends the line with gio_xfer and reads with
*      gio_rx itself).
gio_command
                TAX             ; borrow two zero page bytes, keeping the
                LDA   GIO_ZP    ; caller's on the stack
                PHA
                LDA   GIO_ZP+1
                PHA
                STX   GIO_ZP
                STY   GIO_ZP+1
                LDY   #0
gio_command__send LDA   (GIO_ZP),y
                BEQ   gio_command__cr
                STY   gio_t
                JSR   gio_xfer
                LDY   gio_t
                INY
                BNE   gio_command__send
gio_command__cr PLA             ; done with zero page: put it back
                STA   GIO_ZP+1
                PLA
                STA   GIO_ZP
                LDA   #$0D
                JSR   gio_xfer
                LDA   #0
                STA   gio_text
                STA   gio_tn    ; characters kept; $FF once past the line
                STA   gio_cnt   ; give up after 65,536 idle bytes (~20 s)
                STA   gio_cnt+1
gio_command__ans JSR   gio_rx
                CMP   #$80
                BCS   gio_command__end
                TAX
                BEQ   gio_command__idle
                LDX   gio_tn
                BMI   gio_command__ans ; past the first line
                CMP   #$0D
                BEQ   gio_command__eol
                CPX   #23
                BCS   gio_command__ans
                STA   gio_text,x
                INX
                STX   gio_tn
                LDA   #0
                STA   gio_text,x
                BEQ   gio_command__ans
gio_command__eol LDA   #$FF
                STA   gio_tn
                BNE   gio_command__ans
gio_command__idle INC   gio_cnt
                BNE   gio_command__ans
                INC   gio_cnt+1
                BNE   gio_command__ans
                LDA   #GIO_ST_FAILED
                BNE   gio_command__fin
gio_command__end PHA
                JSR   gio_rx    ; the status is followed by the mode
                STA   gio_mode
                PLA
gio_command__fin STA   gio_status
                CMP   #GIO_ST_OK+1 ; C clear only for GIO_ST_OK
                RTS

* ===========================================================================
* gio_probe -> C clear: a Game I/O++ answered (gio_found = 1, gio_version,
* gio_mode set, gio_input set to suit the mode). C set: none; gio_found = 0
* (a plain Apple joystick or a real Joyport may still be there: the program
* asks the player, as games always did).
* If gio_machine is still GIO_M_UNKNOWN it is read from the ROM's ID bytes
* first (gio_which); a program that knows (or has the ROM banked out) sets
* it before calling.
* ===========================================================================
gio_probe
                LDA   gio_machine
                BNE   gio_probe__known
                JSR   gio_which
gio_probe__known LDA   #0
                STA   gio_found
                JSR   gio_open
                BCS   gio_probe__out
                JSR   gio_close
                INC   gio_found
                JSR   gio_follow
                CLC
gio_probe__out  RTS

* gio_follow: gio_input to suit the card's mode: stick 1 in Atari mode,
* the Apple joystick otherwise.
gio_follow
                LDA   #GIO_IN_APPLE
                LDX   gio_mode
                CPX   #GIO_MODE_ATARI
                BNE   gio_follow__1
                LDA   #GIO_IN_STICK1
gio_follow__1   STA   gio_input
                RTS
                FIN

* ===========================================================================
* gio_which: which Apple this is, from the ROM's ID bytes -> A and
* gio_machine = GIO_M_IIPLUS, GIO_M_IIE or GIO_M_IIGS. Calls Apple's IIgs
* check (SEC, JSR $FE1F). In GIO_READ_ONLY builds call it once yourself if
* you want button 3 on a IIgs (or set gio_machine).
* ===========================================================================
gio_which
                LDA   $FBB3
                CMP   #$06
                BEQ   gio_which__iie
                LDA   #GIO_M_IIPLUS
                BNE   gio_which__set
gio_which__iie  SEC
                JSR   $FE1F     ; IIgs: clears C; older ROMs: an RTS there
                LDA   #GIO_M_IIE
                BCS   gio_which__set
                LDA   #GIO_M_IIGS
gio_which__set  STA   gio_machine
                RTS

                DO    GIO_READ_ONLY
                ELSE            ; assembled when GIO_READ_ONLY is 0
* ===========================================================================
* gio_setmode: A = GIO_MODE_xxx -> C clear if the card did it. Lasts until
* power-off (or "mode back"); never saved. gio_input follows the new mode.
* ===========================================================================
gio_setmode
                CMP   #4
                BCS   gio_setmode__bad
                TAX
                LDA   gio_mode_txt,x ; the word's offset in gio_m
                PHA
                JSR   gio_open
                PLA
                BCS   gio_setmode__bad
                ADC   #<gio_m   ; C is clear
                LDY   #>gio_m
                BCC   gio_setmode__1
                INY
gio_setmode__1  JSR   gio_command
                PHP
                JSR   gio_close
                JSR   gio_follow
                PLP
                RTS
gio_setmode__bad SEC
                RTS

* "m" is the console's short word for "mode"
gio_mode_txt    DFB   gio_m0-gio_m,gio_m1-gio_m,gio_m2-gio_m,gio_m3-gio_m
gio_m
gio_m0          ASC   'm apple'
                DFB   0
gio_m1          ASC   'm atari'
                DFB   0
gio_m2          ASC   'm joyport-paddles'
                DFB   0
gio_m3          ASC   'm back'
                DFB   0
                FIN

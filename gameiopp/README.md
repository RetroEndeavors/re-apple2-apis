# Game I/O++: the 6502 API

For Apple II programs that read controllers through a Retro Endeavors Game I/O++ adapter, or
without one: the same calls read an Apple joystick, Apple paddles, a Sirius Joyport (Atari
sticks) or the adapter, find out whether a Game I/O++ is in the game socket, and change its mode.

**Preliminary:** the calls may still change before the first release. The adapter side needs
firmware 0.9.15 or later.

The developer guide, which explains every call, the bits and directions, the modes and the link,
is on the Game I/O++ page at [retroendeavors.com](https://retroendeavors.com). It is not part of
this repository and not under its licence.

| File | What it is |
|---|---|
| `gio.s` | The API (ca65). Any Apple ][, ][+, //e or IIgs with 48K, no DOS, ProDOS or ROM calls, assembles at any address (see below), two zero page bytes, put back. |
| `gio-bas.s`, `gio-bas.cfg` | `GIO.BAS.DRV`, the API for Applesoft at `$9100`: every entry a `CALL`, arguments and answers by `POKE` and `PEEK`. |
| `examples/gio-demo.bas` | `GIO.DEMO`, an Applesoft program that uses each entry of `GIO.BAS.DRV`. |

## Build

With [cc65](https://cc65.github.io/) (ca65 and ld65):

```
ca65 gio-bas.s -o gio-bas.o && ld65 -C gio-bas.cfg -o GIO.BAS.DRV gio-bas.o
```

In your own program, `.include "gio.s"` (or assemble it and link the object). The Merlin-32 and
ACME versions come with the first release.

**Build choices** (define before the `.include`):

| Define | What it leaves out | Bytes |
|---|---|---|
| (none) | nothing | 836 |
| `GIO_NO_4WAY = 1` | the 4-direction filter | 767 |
| `GIO_READ_ONLY = 1` | `gio_probe`, `gio_setmode` and the link (no zero page) | 358 |
| both | | 289 |

## Changing the origin

`gio_read_paddle` and `gio_read_apple` time the paddles by counting cycles. A 6502 branch that
lands in another 256-byte page takes one cycle more, so a loop that crosses a page counts 12
cycles instead of PDL()'s 11, and a centred stick reads about 118 instead of 128. The two loops
come first in `gio.s`, so it is right at or just after the start of a page. Anywhere else,
`.assert` lines stop the build with a message if a loop would cross; a few bytes of `.res`
before the `.include` move it.

## Applesoft

```
10  HIMEM: 36096: PRINT CHR$ (4)"BLOAD GIO.BAS.DRV": G = 37120
20  CALL G: IF PEEK (G + 32) THEN POKE G + 40,1: CALL G + 3: REM ATARI STICKS
30  CALL G + 6:D = PEEK (G + 36):F = PEEK (G + 37)
40  ON D + 1 GOTO 100,110,120,130,140,150,160,170,180
```

HIMEM goes to 36096, 1K below `GIO.BAS.DRV`, because ProDOS's BASIC.SYSTEM keeps its BLOAD buffer
just above HIMEM.

Copyright (c) 2026 Patrick Montelo. The source code in this folder is under the MIT licence: see
[LICENSE](../LICENSE). Apple II is a trademark of Apple Inc.; Retro Endeavors is not affiliated
with Apple.

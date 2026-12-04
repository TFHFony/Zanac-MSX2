# Zanac A.I. Enhanced: smooth scrolling on MSX2

The MSX1 version of Zanac (Compile, 1986, 32 KB ROM) on an MSX2, with **per-pixel vertical scrolling**. The playfield scrolls
smoothly, the status bar stays on the right, and the game content, graphics and layout are those of the original.

Current version: **v1.1**. Made by Claude & The File-Hunter of FONY.

This repository holds an IPS patch, the source code and the build script. **It contains no ROM images**: you need your own
copy of the original game.

▶ **[Play it online](https://www.file-hunter.com/MSX/?id=zanac)**

## Screenshots

| Title screen | Debug screen | End credits |
|---|---|---|
| ![Title screen](screenshots/title.png) | ![Debug screen](screenshots/debug.png) | ![End credits with the Zanac logo](screenshots/credits-logo.png) |

## The goal

* **Smooth scrolling** on MSX2
* **8 sprites on a line** instead of 4
* As **few frame drops** as possible
* Otherwise **the complete game, running its course as in the original**

A few small adjustments were made so that everything runs as fluently as possible, but the game should still feel the same. They
are described under [Changes to the course of the game](#changes-to-the-course-of-the-game-and-why).

## Patching

Apply the patch from [`patch/`](patch/) (or from the latest release) to the original ROM with any IPS patcher that can make a file longer (for example
Floating IPS or Lunar IPS). Work on a copy of the ROM.

| | |
|---|---|
| Patch | `Zanac A.I. Enhanced - Compile (1986)[Enhanced by The File-Hunter v1.1].ips` |
| File to patch | `Zanac A.I. - Compile (1986) [GoodMSX] [2553]`, 32 KB |
| SHA-1 / CRC32 of that file | `46e9ed7b7f6dfda8eee266476c9ebc4dd9d8fcc2` / `425E0D34` |
| Result | 64 KB ROM, ASCII16 mapper |
| SHA-1 of the result | `148275c4e36c504a46bc4157059c1b2fc8f6b4e6` |

openMSX can also apply it while starting. It then picks the mapper of the original ROM, so name the mapper yourself:

```
openmsx -cart zanac.rom -ips "Zanac A.I. Enhanced - Compile (1986)[Enhanced by The File-Hunter v1.1].ips" -romtype ASCII16
```

## What you get

**Picture**

* Smooth vertical scrolling in SCREEN 4, using the V9938's vertical scroll register
* Sprite mode 2: 8 sprites per line instead of 4
* A status bar that stays in place while the screen scrolls underneath it
* "ROUND n" and "GAME OVER" stand still while the ground moves

**Rounds and ending**

* Rounds 1-6: the next round starts right after the bonus of the destroyed fortress, or at once when its time runs out
* The next round is built while the screen is black; its music starts when the scroll starts
* The warp circles take you where they do in the original
* The last fortress of round 8 goes from part to part without a pause
* From the last fortress the picture fades to black and into the end credits, and the ending music plays on without a hitch
* End credits as in the original, now with smooth scrolling: the texts stand still on the moving ground, and the ground slows
  down to a standstill for the ZANAC logo page
* The A.I. that decides how hard the enemy waves are works as in the original

**Speed, sound and hardware**

* Far fewer skipped frames than the original game
* Uses the R800 of a turbo R, the 5.37 MHz mode of Panasonic MSX2+ machines, and a second PSG for sound effects

**Extras**

* A debug screen: CPU speed, second PSG, invincibility, start round and the version number

## Requirements

MSX2 or higher with 128 KB video RAM. The ROM is 64 KB, ASCII16 mapper.

## Controls added on the title screen

| Input | Result |
|---|---|
| Press and release **ESC** | Debug screen (ESC again to leave) |
| Hold **ESC** and press fire | Continue from the last round reached (a feature of the original game) |

On the debug screen: cursor up/down selects a line, space changes it.

| Line | Choices |
|---|---|
| TURBO | ON / OFF on a turbo R or a Panasonic with 5.37 MHz, otherwise NOT FOUND |
| 2ND PSG | Found: YES / NO. Not found: NOT FOUND / FORCED (for a chip that cannot be read back; without a chip the sound effects are silent) |
| INVINCIBILITY | NO / INVISIBLE (enemies cannot touch you, pick-ups still work) / UNLIMITED LIVES |
| START ROUND | 1-8: the round a new game starts in, with the A.I. level of a new game (ESC and fire still continues from the round reached) |

## Performance

A *skipped frame* is a displayed frame in which the scroll does not advance because the game did not finish its work in time.
Measured with version 0.80D in openMSX during automated play of rounds 1-8 (about 500,000 frames per machine; random game pauses longer than
20 frames are left out).

| Machine (emulated) | Original ROM | This version | Per minute | Worst minute |
|---|---|---|---|---|
| MSX2 NTSC (Sony HB-F1XD) | 10.9 % | **0.40 %** | 14 | 42 |
| MSX2 PAL (Philips NMS 8250) | 4.4 % | **0.04 %** | 1.2 | 12 |
| MSX2+ turbo (Panasonic FS-A1WSX) | 11.9 % | **0.03 %** | 1.2 | 6 |
| MSX turbo R (Panasonic FS-A1GT) | 11.9 % | **0.00 %** | 0.2 | 5 |

How it got there (the same measure, in the order the work was done; the first row already includes the earlier video
optimisations; differences of about 0.1 point on NTSC are noise):

| After this step | NTSC | PAL | turbo R |
|---|---|---|---|
| Sound routine rewritten | 1.9 % | 0.51 % | 1.9 % |
| Object routines rewritten | 1.39 % | 0.36 % | 1.5 % |
| Status bar code unrolled | 1.05 % | 0.20 % | 1.11 % |
| One status bar row per frame | 0.78 % | 0.10 % | 0.83 % |
| R800 / 5.37 MHz and second PSG | 0.83 % | 0.11 % | 0.03 % |
| Sound and status bar later in the frame | 0.40 % | 0.04 % | 0.00 % |

## Optimisations

### Video memory

* Transfers take **18 CPU cycles per byte instead of 29** (17 for sprite colours). The V9938/V9958 can take this in every
  screen mode.
* A scroll step writes only the new row, plus the rows the game itself drew into; the rest is moved by the scroll register.
* The sprite table upload is unrolled, with a separate loop for the common case without ground-bound sprites.
* Four sprite tables (two for the normal and two for the reversed sprite order), so the colour tables rarely need rewriting;
  consecutive colour entries are written without setting the address again.
* The sprite hook returns at once when nothing is ground-bound, and the ground flags are cleared only when one was set.

### Status bar

Keeping the status bar still on a scrolling screen is the most expensive part.

* Eight pattern and colour table sets, one per pixel position, selected with VDP registers 3, 4 and 10. Each status bar cell
  uses a "pair tile": the bottom lines of the cell above followed by the top lines of its own cell.
* The tile codes come from a per-round list of codes the playfield does not use (`data/tile_codes.json`).
* The update code is unrolled in its own ROM bank: writing a new pair tile costs about half of what it did (was 2.5 ms).
* A cell whose tile pair does not change keeps its tile.
* At most one status bar row is updated per frame; a change can show a few frames later.
* The countdown timer row is only checked when its value changes (the game rewrites the same digits every tick).
* Moving the bar one name table row (every 8 pixels) is unrolled, about 0.5 ms faster in that frame.
* Row "changed" flags are scanned much faster.

### Sound

* The game's sound routine is rewritten: a copy of the channel code for each of the five channels with fixed addresses
  instead of index registers, no calls inside a channel, and its own mixing code per PSG channel. Average cost went from
  **1.84 ms to 1.12 ms per frame**, with the same writes to the sound chip.
* Sound chip registers are written directly instead of through the BIOS.

### Game code

* The loop over the 26 objects, moving/animating/drawing, and the collision tests are rewritten (`src/obj.asm`). The new
  code sits in places of the original ROM that nothing uses any more. Registers, flags, memory and port writes are the same
  as before.
* "Enable the vertical blank interrupt" was done through the BIOS about 26 times per game tick. It is now written directly,
  once per pass of the object loop (and again only if the interrupt routine switched it off).

### Order of work in a frame

* The interrupt no longer runs the sound routine and the status bar update itself. It notes that they are due, and the game
  does them when its own work for that frame is done. If the game is not done before the next interrupt, that interrupt does
  them first. Both still happen exactly once per frame, only later in it. This halved the skipped frames on NTSC.

### Extra hardware, detected at start-up

* **turbo R:** the game runs on the R800.
* **Panasonic FS-A1FX/WX/WSX:** the main loop runs at 5.37 MHz; the interrupt and the fast video routines at 3.58 MHz,
  because they are at the limit of the video chip.
* **Second PSG** (ports 10h-12h): sound effects go to the second chip, so they no longer cut off the music. Costs about
  0.13 ms per frame.

### Tried and not used

* Letting the status bar wait after a busy game tick: no gain.
* Keeping or pre-building the countdown timer tiles: no gain, the work only moves.
* Doing the sprite colours later in the frame as well: calculated at 0.40 % to 0.34 % on NTSC, with a risk of picture errors.
* Getting to zero on NTSC: a simulation of the measured load puts the floor around 0.05 % even without any of the added
  video work, because of the game's own heavy ticks.

## Changes to the course of the game, and why

### Round changes

In the original the picture is wiped and the next round begins when the map reaches that point. With the MSX2 picture the tiles
and the status bar of a new round have to be made first, so a change of round now goes through the wipe the game itself uses
after a boss (new map pointer and bit 5 of E102h):

* **Rounds 1-6:** when the fortress that ends a round is destroyed, the change comes right after the bonus instead of some
  seconds later, so there is no short stretch of play between the boss and the wipe. When the time of that fortress runs out,
  the change comes at once, without bonus.
* **Round 7** keeps the original's route.
* **Warp circles:** taking a black circle changes round with its own wipe, as in the original. One circle in round 2 leads over a
  short stretch back to the start of round 2. The tiles stay the same there, so the change at the end of that stretch runs on
  seamlessly, as in the original.
* The new round is made while the screen is black (the black screen lasts about half a second longer), the wipe-in then runs as
  in the original, and the stage music starts when the scroll starts, so music and movement begin together.
* The A.I. level behind the enemy waves (ALC) goes through these changes exactly as at the original's change of round, so the
  difficulty builds up as it did.

### The last fortress of round 8

Its three parts each have their own pictures, and the status bar borrows tile codes, so parts 2 and 3 need a different set of
borrowed codes than part 1. The change is made while part 1 is being fought: for about 2.4 seconds after the fortress has come
to rest, a few tile codes a frame are handed over (`src/swap.asm`, about 5 ms a frame, 13 ms at most). Picture and sound run on
and nothing happens at the change from part to part. If part 1 is destroyed within those seconds, the rest is done at once, with
a pause of about half a second.

### From the last fortress to the end credits

The original plays the sound of a round change, wipes the screen and shows the ship on an empty screen before the ending. Now the
picture fades to black and back in (using the MSX2 palette), the ending is made while the screen is black, and its music starts
when everything is ready (`src/fadehooks.asm`, `fade_isr` in `src/swap.asm`).

### End credits

The texts stand still as in the original, but the ground under them scrolls per pixel. The black blocks behind the texts are made
of tiles and sprites so that the real ground shows right up to them. 

### Debug screen

To make the extra hardware visible and controllable, and to practise or test later rounds: CPU speed, second PSG (with FORCED for
a chip that cannot be read back), invincibility and START ROUND.

### Cartridge

Four bank-register instructions that are never executed make emulators and loaders recognise the 64 KB ROM as ASCII16.

## Versions

Every patch in [`patch/`](patch/) is applied to the same original ROM and gives a complete version.

| Version | Date | What is new | SHA-1 of the result |
|---|---|---|---|
| **v1.1** | 4 Dec 2026 | The short stretch behind a warp circle of round 2 runs on into round 2 without a wipe, as in the original | `148275c4e36c504a46bc4157059c1b2fc8f6b4e6` |
| v1.0 | 3 Dec 2026 | Next round right after the fortress (rounds 1-6, also on time-out) with the original's A.I. level; last fortress of round 8 without pauses between its parts; fade into the end credits; START ROUND on the debug screen | `9c42a978c1dcf041b801831a611a24338dfe1867` |
| v0.85C | 2 Dec 2026 | New layout of the logo page of the ending | `59a20a9082684854fa448a5374323e65aee1a769` |
| v0.80G | 2 Dec 2026 | End credits with texts that stand still on the smoothly scrolling ground, and a standstill for the logo page | `68a2dd1f38070f87e13da2ad88a4b402b1f4cdcb` |
| v0.80F | 2 Dec 2026 | The next round is made during the black screen; stage music starts with the scroll | `ecf5c1fe2a877ccc7d0726139542ec4e224a0fb9` |
| v0.80E | 30 Nov 2026 | Debug screen: second PSG can be forced when it is not found | `73e15aa27d5f1aa5cec9a8124d29eac720330583` |
| v0.80D | 30 Nov 2026 | Smooth scrolling, static status bar, rewritten sound, object and status bar routines, turbo R, Panasonic turbo and second PSG, debug screen | `ea2f7b6c5c609d5d2c1a39f608dc17fb6ac581de` |

## Differences from the original

* The round changes, the way into the ending and the debug screen, as described above.
* The black blocks behind the texts stand still with the texts and have a margin of 4 pixels above and below; the real ground shows right up to them. The black of that
  margin is made by up to 12 sprites that stand still on the screen (never more than 8 on a line), and the cells under a block
  hold the ground tile in every other frame. The plane stays above them.
* The game takes random numbers from the CPU's refresh register, so a faster game gives a different random sequence.
* Status bar changes can appear a few frames later.
* After the start jingle the music begins one frame earlier.
* When the scroll stops, the picture first slides to a tile boundary.

## Building

You need Python 3, [sjasmplus](https://github.com/z00m128/sjasmplus) (tested with 1.23.1) and the original ROM:

| File | SHA-1 |
|---|---|
| Zanac, MSX1, 32 KB (`zanac.rom`) | `46e9ed7b7f6dfda8eee266476c9ebc4dd9d8fcc2` |

Put it next to `build.py` as `zanac.rom` (or set `ZANAC_ROM`), put sjasmplus on the PATH (or set `SJASMPLUS`) and run:

```
python build.py
```

The ROM is written to `build/` (version v1.1: SHA-1 `148275c4e36c504a46bc4157059c1b2fc8f6b4e6`) and the IPS
patch to `patch/`.

Build options (environment variables): `HUDROWS=2` updates two status bar rows per frame, `NOLATERSND=1` and `NOLATERHUD=1`
keep the sound routine or the status bar update in the interrupt.

## Source layout

| File | Contents |
|---|---|
| `build.py` | Patches the original ROM, assembles everything and writes the IPS patch |
| `patch/` | The IPS patches of all versions |
| `src/mx2.asm` | Scrolling, interrupt, status bar and text handling, hardware detection (copied to RAM) |
| `src/snd.asm` | Rewritten sound routine (ROM bank 3), also built for the second PSG |
| `src/hud3.asm` | Status bar update (ROM bank 3) |
| `src/obj.asm` | Rewritten object and collision routines |
| `src/menu.asm` | Debug screen (ROM bank 3) |
| `src/fadehooks.asm` | Hooks in unused places of the original: fade into the end credits, A.I. level at round changes |
| `src/swap.asm` | Gradual change of the borrowed tile codes in the last fortress, and the palette fade (ROM bank 3) |
| `src/credits.asm`, `credits_data.py` | End credits pages: cells that stand still on the scrolling ground (ROM bank 2) |
| `data/tile_codes.json` | Tile codes in use per round, measured in the running game |

## Testing

The measurements and checks were done with scripts that drive openMSX and a Z80 simulator; those scripts are not part of this
repository. The rewritten routines were compared with the code they replace for identical output, for example about 350,000
sound states and more than a million object states without a difference. Builds have also been run on real MSX hardware.

## Credits

Zanac is a game by Compile, published by Pony Canyon (1986). All rights to the original game belong to their owners. For a
disassembly of the original, see [mgmalheiros/zanac-re](https://github.com/mgmalheiros/zanac-re).

## Links

* [arnauddeklerk.com](https://www.arnauddeklerk.com)
* [file-hunter.com](https://www.file-hunter.com)

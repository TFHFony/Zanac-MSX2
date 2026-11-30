# Zanac A.I. Enhanced: smooth scrolling on MSX2

The MSX1 version of Zanac (Compile, 1986, 32 KB ROM) on an MSX2, with **per-pixel vertical scrolling**. The playfield scrolls
smoothly, the status bar stays on the right, and the game content, graphics and layout are those of the original.

Current version: **0.80E**. Made by Claude & The File-Hunter of FONY.

This repository holds an IPS patch, the source code and the build script. **It contains no ROM images**: you need your own
copy of the original game.

## Patching

Apply the patch in [`patch/`](patch/) to the original ROM with any IPS patcher that can make a file longer (for example
Floating IPS or Lunar IPS). Work on a copy of the ROM.

| | |
|---|---|
| Patch | `Zanac A.I. Enhanced - Compile (1986)[Enhanced by The File-Hunter v0.80E].ips` |
| File to patch | `Zanac A.I. - Compile (1986) [GoodMSX] [2553]`, 32 KB |
| SHA-1 / CRC32 of that file | `46e9ed7b7f6dfda8eee266476c9ebc4dd9d8fcc2` / `425E0D34` |
| Result | 64 KB ROM, ASCII16 mapper |
| SHA-1 of the result | `73e15aa27d5f1aa5cec9a8124d29eac720330583` |

openMSX can also apply it while starting. It then picks the mapper of the original ROM, so name the mapper yourself:

```
openmsx -cart zanac.rom -ips "Zanac A.I. Enhanced - Compile (1986)[Enhanced by The File-Hunter v0.80E].ips" -romtype ASCII16
```

## What you get

* Smooth vertical scrolling in SCREEN 4, using the V9938's vertical scroll register
* Sprite mode 2: 8 sprites per line instead of 4
* A status bar that stays in place while the screen scrolls underneath it
* "ROUND n" and "GAME OVER" stand still while the ground moves
* End credits that scroll along with the ground
* Far fewer skipped frames than the original game
* Uses the R800 of a turbo R, the 5.37 MHz mode of Panasonic MSX2+ machines, and a second PSG for sound effects
* A debug screen: CPU speed, second PSG and invincibility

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

## Performance

A *skipped frame* is a displayed frame in which the scroll does not advance because the game did not finish its work in time.
Measured in openMSX during automated play of rounds 1-8 (about 500,000 frames per machine; random game pauses longer than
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
  screen mode; the limit was measured in openMSX (12 cycles is too fast).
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
* Skipping VDP register writes with an unchanged value: the game hangs at start-up, because it relies on rewriting to repair
  a write that went wrong.
* Doing the sprite colours later in the frame as well: calculated at 0.40 % to 0.34 % on NTSC, with a risk of picture errors.
* Getting to zero on NTSC: a simulation of the measured load puts the floor around 0.05 % even without any of the added
  video work, because of the game's own heavy ticks.

## Fixes made along the way

* A turbo R could hang at start-up: the game's sprite counter had no value yet at the first interrupt.
* Four dummy bank-register instructions make emulators and loaders recognise the ROM as ASCII16.
* The music on the debug screen was slow and uneven on real hardware: it waited for the frame by polling VDP status
  register 0, and a real VDP loses that flag when it is read just as it is set
  ([openMSX issue 2244](https://github.com/openMSX/openMSX/issues/2244)). It now uses the interrupt. This fix has been
  tested in openMSX; confirmation on real hardware is pending.

## Differences from the original

* The end credits run at a different pace (they scroll with the ground).
* The black screen between rounds lasts a little longer, and one frame can tear right after a round change.
* The game takes random numbers from the CPU's refresh register, so a faster game gives a different random sequence.
* Status bar changes can appear a few frames later.
* After the start jingle the music begins one frame earlier.
* Game logic is unchanged apart from one point: when the scroll stops, the picture first slides to a tile boundary.

## Building

You need Python 3, [sjasmplus](https://github.com/z00m128/sjasmplus) (tested with 1.23.1) and the original ROM:

| File | SHA-1 |
|---|---|
| Zanac, MSX1, 32 KB (`zanac.rom`) | `46e9ed7b7f6dfda8eee266476c9ebc4dd9d8fcc2` |

Put it next to `build.py` as `zanac.rom` (or set `ZANAC_ROM`), put sjasmplus on the PATH (or set `SJASMPLUS`) and run:

```
python build.py
```

The ROM is written to `build/` (SHA-1 of version 0.80E: `73e15aa27d5f1aa5cec9a8124d29eac720330583`) and the IPS patch
to `patch/`.

Build options (environment variables): `HUDROWS=2` updates two status bar rows per frame, `NOLATERSND=1` and `NOLATERHUD=1`
keep the sound routine or the status bar update in the interrupt.

## Source layout

| File | Contents |
|---|---|
| `build.py` | Patches the original ROM, assembles everything and writes the IPS patch |
| `patch/` | The IPS patch of the current version |
| `src/mx2.asm` | Scrolling, interrupt, status bar and text handling, hardware detection (copied to RAM) |
| `src/snd.asm` | Rewritten sound routine (ROM bank 3), also built for the second PSG |
| `src/hud3.asm` | Status bar update (ROM bank 3) |
| `src/obj.asm` | Rewritten object and collision routines |
| `src/menu.asm` | Debug screen (ROM bank 3) |
| `data/tile_codes.json` | Tile codes in use per round, measured in the running game |

## Testing

The measurements and checks were done with scripts that drive openMSX and a Z80 simulator; those scripts are not part of this
repository. The rewritten routines were compared with the code they replace for identical output, for example about 350,000
sound states and more than a million object states without a difference. Builds have also been run on real MSX hardware.

## Credits

Zanac is a game by Compile, published by Pony Canyon (1986). All rights to the original game belong to their owners. For a
disassembly of the original, see [mgmalheiros/zanac-re](https://github.com/mgmalheiros/zanac-re).

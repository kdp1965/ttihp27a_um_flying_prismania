# The web model

Flying Prismania's picture in a browser, at the chip's own 60 frames a second, without
simulating the chip.

An RTL simulation has to do 800 x 525 clocks for every frame, 25.2 million a second for real
time. This design, compiled by Verilator at `-O3`, does 4.1 million on a fast laptop: 10 frames
a second. The model here does not simulate. It is `model/prismania.py`, the arithmetic of the
picture that the RTL is checked against pixel for pixel, written in C and compiled to
WebAssembly, so a visitor's browser runs it as it is: nothing to install or compile.

It plays all eight programs. Programs 1 to 7 are read from the image of the QSPI Pmod's flash,
the same 8 MB that `model/flash_image.py` writes for the board, at the chip's addresses: the
memory's 2 KB, a script's row for every frame, the pictures. So one file is what the board and
the page show.

## The page

The design's Verilog is on the left, to read. On the right are the picture, what is playing,
and the eight `ui_in` pins as switches (click one, or press its number; `R` resets the chip).

| Pin | On the page as on the chip |
|---|---|
| 0 | Freeze |
| 1 | Starburst (not in program 7) |
| 2, 3, 4 | The program, read at reset |
| 5 | Cycle through the programs, 2,048 frames each, read at reset |
| 6, 7 | Which of program 7's four galaxies, read at reset |

The page resets the chip when one of pins 2 to 7 changes, since the chip reads those only at
reset. There is no clock to set here. (The chip itself needs 25.175 MHz for program 0 alone
and 50.35 MHz for anything else, and tells which it has from pins 2 to 5.)

The address can say where to start: `?program=3`, `?program=7&galaxy=2`, `?cycle=1`, or all
eight pins as `?ui=0x5c`. `?benchmark=600` works out 600 frames as fast as they go and says
how long a frame took.

**Another flash image.** "The flash's image" on the page takes a file that
`model/flash_image.py` has written (as it is, or gzipped) in place of the one the page came
with. That is how to show pictures, bodies, walls and scripts of your own for now: put them
where `model/flash_image.py` reads them, write the image, choose it on the page. The page
does not turn a picture into flash contents itself yet.

## The files

| File | What it is |
|---|---|
| `fp_model.c`, `fp_model.h` | The model: the sequencer's step once a frame, the player, and the picture of a frame |
| `gen_tables.py` | Writes `build/fp_tables.h`: every table and constant, read out of the Python model |
| `fp_native.c` | The model on this machine: frames to a file for the checks, timing, a checksum |
| `time_wasm.mjs` | The same three things for the WebAssembly build, under Node |
| `check_web.py` | Compares the C model's frames with the Python model's |
| `check_rtl.py` | Compares the C model's frames with the RTL's pins, in Verilator |
| `check_wasm.sh` | Compares the WebAssembly build with the C model, by checksums |
| `site/` | The page: `index.html`, `style.css`, `main.js` |
| `make_site.py` | Puts the page together in `build/site`, with the Verilog it shows |

## Using it

```
make             # the page, in build/site
make check       # the C model against the Python model; the WebAssembly build against the C model
make check_rtl   # the C model against the RTL in Verilator
make time        # how long a frame of each program takes
make serve       # http://localhost:8017/
```

It needs the Python that the model runs in (numpy, Pillow), a C compiler, Emscripten and Node,
and for `check_rtl` Verilator. The page itself needs none of them: `build/site` is plain files
for any web server (`index.html`, `style.css`, `main.js`, `fp_model.wasm`, `flash.bin.gz`,
`sources.json`, `src/`).

## How it stays the chip's picture

Three checks, each comparing whole frames, every pixel.

**`make check`, against the Python model** (`check_web.py`): 173 frames.

- The chip's own show: 59 frames from reset (a plain hit, the first starburst, shooting stars,
  the wrap of the prisms' 2,048-frame loop and of the frame counter at 32,768), then the two
  buttons as `rtl/check_buttons.py` checks them on the RTL.
- Every program from the flash, and each of program 7's four galaxies, against
  `rtl/player_expected.py`, the answer that `rtl/check_player.py` holds the RTL and the
  hardened netlist to: the program's first frames, frames of its first events, and frames late
  in its script.

**`make check`, the WebAssembly build against the C model** (`check_wasm.sh`): one checksum of
5,000 frames of the chip's own show, 1,200 of each program and galaxy, and 4,200 of a run that
cycles from program 6 through 7 into 0.

**`make check_rtl`, against the RTL** (`check_rtl.py`): 219 frames. The Python model says what
a frame of a program looks like; how the chip gets from frame to frame around a reset, a frozen
frame or a change of program is `src/fp_player.v` and `src/project.v`. So the model's frames
are compared with the RTL's pins in Verilator, run the same way:

- frames 0 to 3 of every program from reset (frame 0 is the chip's own show while the memory
  loads; the program plays from frame 1);
- the freeze pin held over a few frames of programs 2, 3, 5 and 7. The player reads the
  script's row in every blanking, frozen or not, so the first frozen frame shows what the next
  row names (in program 3 the tunnel turns once more) while the frame number holds;
- the starburst pin in programs 1 and 3 (pressed for a frame, and held down from reset), and
  in program 7, where it is not a button;
- cycling from program 5 through 6, 7, 0 and 1, every frame, with the bench's eight frames a
  program; the same with the freeze pin held across a change, which waits for it; and cycling
  that starts on program 0;
- program 0 alone with pins 7 and 6 high, for which the RTL's bench gives the chip one clock a
  pixel: the chip takes its clock for the slow one whatever the galaxy's pins say.

So: the hardened netlist and the RTL match the Python model (`rtl/`), the C model matches the
Python model and the RTL, and the WebAssembly build matches the C model.

**Where it is the chip and not the Python model.** The chip's polar converter keeps ten bits
of the radius, so a radius of 1,024 or more wraps; the Python model does not wrap. The model
here wraps, as the chip does. No radius is that large unless a script tilts the view with its
center far from the middle of the screen (`docs/info.md` says where to keep it), which no
script on the flash does, so no check here reaches it.

## Why it is quick

Every expression is the Python model's, on the same integers. What differs is how much of it
is done for a pixel:

| Layer | The chip | The model here |
|---|---|---|
| Sky | Blends four table entries at every pixel | It never changes: worked out once |
| Stars | Hashes the pixel's cell at every pixel | Goes through the cells on the screen, and in each the few pixels its star can light |
| Prisms | Three planes at every pixel | Only inside the boxes of a plane's birds |
| Bodies | Two planes at every pixel | Only inside a bird's box and body square; who has each pixel of a plane's world is worked out once |
| An event's light | An eleven-step polar converter and four hashes at every pixel | The converter's answer for every place a pixel can be is in a table; a hash is taken once per angle bin and frame; a part that is off, or cannot reach that far, is skipped |
| A tunnel or a galaxy | The converter, two reads of the memory and a dimming at every pixel | The converter's answer from the table; what each texel looks like at each distance is worked out once a frame |
| Shooting stars | Two at every pixel | Only the stretch of path where the star is |

## The numbers (2026-12-20, an Apple M4 Max)

Milliseconds for a frame, on average and for the slowest frame of 2,400 (1,200 in the browser).
A 60-frame-a-second display allows 16.7 ms.

| Program | The C model, compiled for the machine | The WebAssembly build, under Node | The page's benchmark in headless Chrome 159 |
|---|---|---|---|
| 0, the chip's own show | 1.9, 3.9 | 2.3, 4.8 | 2.3, 4.8 |
| 1, a picture behind the flock | 2.0, 3.9 | 2.5, 5.2 | 2.4, 5.1 |
| 2, the directed show | 1.0, 3.2 | 1.3, 4.1 | 1.6, 4.1 |
| 3, the tunnel | 2.0, 4.1 | 2.3, 4.8 | 2.3, 4.7 |
| 4, the tunnel with the logo | 2.0, 4.1 | 2.3, 5.0 | 2.2, 4.6 |
| 5, bodies between the wings | 1.5, 1.7 | 1.6, 2.7 | 1.6, 2.0 |
| 6, the second flock | 1.6, 1.8 | 1.7, 2.8 | 1.7, 2.1 |
| 7, the galaxy | 1.3, 3.3 | 1.6, 4.5 | 1.5, 4.3 |

For comparison, the RTL of the chip's own show in Verilator takes 102 ms a frame, and the
Python model 470 ms.

The slowest frames are a starburst's, when particles can be anywhere on the screen. Putting a
frame on the canvas took under 0.1 ms in that browser, and the page's ordinary run, measured
over three seconds in headless Chrome on programs 0, 3 and 7, showed 60.0 frames a second.

Not measured: a browser with a window on a real display, other machines, Firefox and Safari.

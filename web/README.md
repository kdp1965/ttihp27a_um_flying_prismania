# The web model

Flying Prismania's picture in a browser, at the chip's own 60 frames a second, without
simulating the chip.

An RTL simulation has to do 800 x 525 clocks for every frame, 25.2 million a second for real
time. This design, compiled by Verilator at `-O3`, does 4.1 million on a fast laptop: 10 frames
a second. The model here does not simulate. It is `model/prismania.py`, the arithmetic of the
picture that the RTL is checked against pixel for pixel, written in C and compiled to
WebAssembly, so a visitor's browser runs it as it is: nothing to install or compile.

So far it has the chip's own show (program 0), as a chip with no flash Pmod plays it, with the
freeze and starburst pins. The programs from the flash are not in it yet.

## The files

| File | What it is |
|---|---|
| `fp_model.c`, `fp_model.h` | The model: the sequencer's step once a frame, and the picture of a frame |
| `gen_tables.py` | Writes `build/fp_tables.h`: every table and constant, read out of the Python model |
| `fp_native.c` | The model on this machine: frames to a file for the check, timing, a checksum |
| `time_wasm.mjs` | The same three things for the WebAssembly build, under Node |
| `check_web.py` | Compares the C model's frames with the Python model's |
| `site/` | The page: `index.html`, `style.css`, `main.js` |
| `make_site.py` | Puts the page together in `build/site`, with the Verilog it shows |

## Using it

```
make          # the page, in build/site
make check    # the C model against the Python model; the WebAssembly build against the C model
make time     # how long a frame takes
make serve    # http://localhost:8017/
```

`http://localhost:8017/?benchmark=600` works out 600 frames as fast as they go and says how
long a frame took.

It needs the Python that the model runs in (numpy, Pillow), a C compiler, Emscripten and Node.
The page itself needs none of them: `build/site` is plain files for any web server.

## How it stays the chip's picture

`make check` compares whole frames, every pixel, with `model/prismania.py`: 59 frames from
reset (a plain hit, the first starburst, shooting stars, the wrap of the prisms' 2,048-frame
loop and of the frame counter at 32,768), then the two buttons as `rtl/check_buttons.py`
checks them on the RTL. The WebAssembly build is then held to the C model by one checksum of
5,000 frames. The chain is: the hardened netlist and the RTL match the Python model (`rtl/`),
the C model matches the Python model, and the WebAssembly build matches the C model.

## Why it is quick

Every expression is the Python model's, on the same integers. What differs is how much of it
is done for a pixel:

| Layer | The chip | The model here |
|---|---|---|
| Sky | Blends four table entries at every pixel | It never changes: worked out once |
| Stars | Hashes the pixel's cell at every pixel | Goes through the cells on the screen, and in each the few pixels its star can light |
| Prisms | Three planes at every pixel | Only inside the boxes of a plane's birds |
| An event's light | An eleven-step polar converter and four hashes at every pixel | The converter's answer for every place a pixel can be is in a table; a hash is taken once per angle bin and frame; a part that is off, or cannot reach that far, is skipped |
| Shooting stars | Two at every pixel | Only the stretch of path where the star is |

## The numbers (2026-12-20, an Apple M4 Max)

| | A frame on average | The slowest frame |
|---|---|---|
| The RTL in Verilator, for comparison | 102 ms | |
| The Python model | 470 ms | |
| The C model, compiled for the machine | 1.8 ms | 4.3 ms |
| The WebAssembly build, under Node | 2.3 ms | 5.0 ms |
| The page's benchmark in Chrome 159 and in Edge, both headless | 2.2 ms, 2.3 ms | 4.9 ms, 4.8 ms |

A 60-frame-a-second display allows 16.7 ms. The slowest frames are a starburst's, when
particles can be anywhere on the screen. Putting a frame on the canvas took under 0.1 ms in
those browsers, and the page's ordinary run, measured over three seconds in headless Chrome,
showed 60.0 frames a second.

Not measured: a browser with a window on a real display, other machines, Firefox and Safari.

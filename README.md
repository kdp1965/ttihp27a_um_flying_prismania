# Flying Prismania

A Tiny Tapeout VGA screen saver, and a player.  640 x 480 at 60 Hz, 64 colors, no frame buffer.

On its own the chip plays one show: a flock of winged prisms in three depths, rays of light that
strike them into sprays of spectrum, shooting stars, and now and then a starburst toward the
viewer.  With a QSPI flash on its bidirectional pins it plays seven more programs from the flash
and a 512 x 32 bit memory on the chip.

**[Watch all eight programs in your browser](https://kdp1965.github.io/prismania_websim/)**
(A model of the chip, compiled to WebAssembly, at the chip's own 60 frames a second, with the
flash's image behind it and the eight `ui_in` pins as switches.  It is checked pixel for pixel
against this repository's model and RTL; its sources are in [prismania_websim](https://github.com/kdp1965/prismania_websim).)

| Program | | |
|---|---|---|
| 0 | The chip's own show.  No flash needed. | ![A starburst](docs/screenshot.png) ![A hit](docs/screenshot_hit.png) |
| 1 | The flock and the light over a stored picture: 640 x 480, 16 colors of 18 bits.  On the flash: the pyramids at dusk, with the prisms flying over them. | ![Prisms over the pyramids](docs/screenshot_pyramids.png) |
| 2 | A directed show: pictures, fades and a script.  Fireworks over a city, then a meteor shower over Paris. | ![Fireworks](docs/screenshot_fireworks.png) |
| 3 | A flight down a tunnel with a 64 x 32 wall in 16 colors, and bolts fired down it. | ![The tunnel](docs/screenshot_tunnel.png) |
| 4 | The same flight with a 64 x 64 wall in four colors, the Tiny Tapeout logo, and no bolts. | ![The logo tunnel](docs/screenshot_tunnel_logo.png) |
| 5 | "Fly anything": bodies from the flash between the prisms' wings, four of 32 x 32 texels in 15 fixed colors, through a shower of shooting stars. | ![The winged flock](docs/screenshot_bodies.png) |
| 6 | A second flock: four more bodies, over a picture from the flash in the same 15 colors, with the chip's own stars where the picture is see-through. | ![The second flock at dusk](docs/screenshot_flock.png) |
| 7 | A spiral galaxy turning around a black hole, seen from a slant in the chip's own sky.  Four of them, chosen with two pins: four arms or two, and two arms that thin out into scattered stars. | ![The galaxy](docs/screenshot_galaxy.png) |

(The pictures are the model's, which is pixel for pixel what the chip puts out.)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/block_diag_dark.png">
  <img alt="The top-level block diagram" src="docs/block_diag.png">
</picture>

## Documentation

| | |
|---|---|
| [docs/info.md](docs/info.md) | Everything in one page, which is also the page of the Tiny Tapeout datasheet: what the chip does, the architecture with block diagrams, the programs, the flash layout, the formats of pictures, tunnel walls and bodies, every bit of the script, how the sequencer reads its number, the tools that build the flash image and import and export the bodies, the checks, and how to test. |
| `docs/*.txt` | The diagrams' sources, drawn as text for AscEE; `make -C docs` renders them to the PNGs beside them. |
| `docs/build_datasheet.py` | Builds this project's pages of the datasheet as a PDF, the way the shuttle does (pandoc, Typst, the tools' template), to see how `docs/info.md` lays out: `python docs/build_datasheet.py out/datasheet.pdf`. |
| [fpga/README.md](fpga/README.md) | The chip on a Digilent Arty A7-35T: building, writing the flash, and checking the board's frames against the simulation. |
| [prismania_websim](https://github.com/kdp1965/prismania_websim) | The web model, in a repository of its own, and [the page it makes](https://kdp1965.github.io/prismania_websim/): the chip's picture in a browser at the chip's 60 frames a second, without simulating the chip. The Python model in C, compiled to WebAssembly, playing all eight programs from the same flash image as the board, and checked pixel for pixel against this repository's Python model and RTL. |
| `src/config.json` | The harden recipe: the flow's settings. |
| [docs/hardening_notes.md](docs/hardening_notes.md) | The reason for every setting of the recipe, and the record of every hardening run and of the trials behind the settings. |
| `local_build/` | The layout that is submitted: the `final/` directory of harden run w27 (GDS, LEF, netlists, timing and parasitics, the run's metrics). The `gds` workflow publishes these files and prechecks them; it does not harden. To submit another run, copy its `final/` here, without `commit_id.json` and `json_h/` (the flow's own files; `json_h/` holds the path of the directory the run was made in). |

## Pins

| Pin | |
|---|---|
| `ui[0]` | Freeze the animation |
| `ui[1]` | Make the next hit a starburst (not in program 7) |
| `ui[4:2]` | The program, 0 to 7, read at reset |
| `ui[5]` | Cycle: play every program in turn, 17 seconds each.  Read at reset |
| `ui[7:6]` | Which of program 7's four galaxies, read at reset |
| `clk` | 50.35 MHz, twice the pixel rate, whatever is played (a clock gate inside passes every other pulse to the picture's logic) |
| `uo[7:0]` | The Tiny VGA Pmod |
| `uio[7:0]` | The Tiny Tapeout QSPI Pmod (its flash) |

## Changing what it shows

Everything the player shows is data on the flash, made by `model/flash_image.py`:

    python model/flash_image.py flash.bin          # the whole image, 8.0 MB, for address 0 of the flash

- **The birds' bodies** (programs 5 and 6) are `model/sprites/bodies.txt` and `bodies6.txt`, each four pictures of 32 x 32
  characters that can be edited in a text editor, or as PNGs with
  `model/sprites/bodies_tool.py export` and `import`.  A body has fifteen fixed colors, black
  among them, and is see-through (alpha) where there is nothing; `model/sprites/bodies.gpl` is
  the palette for GIMP.  The picture behind program 6's birds is `model/sprites/backdrop6.png`,
  640 x 480 in the same colors and see-through where the chip's own sky is to show.

  ![The four bodies](docs/bodies.png)

- **The shows** are scripts, 64 bits a frame, written by a function each (`fireworks()`,
  `tunnel_show()`, `pig_show()`) that follows the model's sequencer and hands it the numbers
  that make it do what the show wants.
- **The pictures and walls** are drawn by functions of the same file (`pyramids()`, `skyline()`,
  `paris()`, `panel_wall()`), but for program 4's logo, which is a picture to edit
  (`model/sprites/ttlogo.png`, read by `logo_wall()`; `straighten_logo.py` beside it bends
  the stroke across the logo so that it is straight on the monitor).

[docs/info.md](docs/info.md) has the formats and the tools in full.

## Layout

| Path | What |
|---|---|
| `src/` | The design: one Verilog file per module, `project.v` on top, and the tables they include (`*.vh`, generated from the model). This is what Tiny Tapeout builds. |
| `rtl/` | The table generators and the benches that compare the design with the model. |
| `model/prismania.py` | A Python model that computes every pixel with the same integer steps as the RTL. |
| `model/flash_image.py` | The flash image: the pictures, walls, bodies and scripts of programs 1 to 5. |
| `model/sprites/` | The birds' bodies (`bodies.txt`) and the tools for them. |
| `art/` | The wing pictures, baked from the reference page's own drawing code. |
| `ref/` | The reference page and a headless harness that pulls exact pixels out of it. |
| `fpga/` | The chip on a Digilent Arty A7-35T, with a frame checker that compares the board with the simulation. |

The modules the player added: `fp_flash.v` (the flash reader), `fp_player.v` (the programs),
`fp_sram_512x32.v` (the memory), `fp_clock_gate.v` (the pixel clock from the fast one).

## Checks (in `rtl/`)

| Command | What it compares with the model |
|---|---|
| `make check` | Every pixel of the picture and of each block, for a dozen frames. |
| `make check_seq` | Every output of the event sequencer, frame by frame, for 4200 frames from reset. |
| `make check_top` | Whole frames through the top level's pins from reset, plus the sync timing on every clock. |
| `make check_buttons` | The freeze and starburst inputs. |
| `make check_tt` | The same through the Tiny Tapeout wrapper's pins (`src/project.v`). |
| `make check_flash` | The flash reader against a model of the flash, at every read latency. |
| `make check_player` | Programs 1 to 7 through the wrapper's pins with the flash model on them: whole frames. |
| `make check_cycle` | Cycling through the programs (`ui[5]`): each follows the last and plays as from reset, and the sync pulses never move. |
| `make check_turn` | Cycling at the chip's own length: the first change of program, after 1,024 frames. |
| `make check_gates NETLIST=...` | The top-level checks on a hardened netlist, with plain models of its cells made from the cell library's logic functions. |
| `make check_player_gates NETLIST=...` | The player's check on a hardened netlist. |
| `make check_turn_gates NETLIST=...` | The first change of program on a hardened netlist (a few hours). |

`make tables` regenerates the tables in `src/` from the model.

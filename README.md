# Flying Prisms (fancy)

A Tiny Tapeout VGA screen saver: a flock of winged prisms in three depths, rays of light that
strike them into sprays of spectrum, shooting stars, and now and then a starburst toward the
viewer. 640 x 480 at 60 Hz, 64 colors, no frame buffer.

**[Watch it run in the VGA Playground](https://vga-playground.com/?repo=https://github.com/kdp1965/ttihp27a_um_pettit_fancy_prisms)**
(`ui[0]` freezes the animation, `ui[1]` makes the next hit a starburst.)

![A starburst](docs/screenshot.png)

![A hit](docs/screenshot_hit.png)

See [docs/info.md](docs/info.md) for how it works and how to test it.

## Layout

| Path | What |
|---|---|
| `src/` | The design: one Verilog file per module, `project.v` on top, and the tables they include (`*.vh`, generated from the model). This is what Tiny Tapeout builds. |
| `rtl/` | The table generators and the benches that compare the design with the model. |
| `model/fancy.py` | A Python model that computes every pixel with the same integer steps as the RTL. |
| `art/` | The wing pictures, baked from the reference page's own drawing code. |
| `ref/` | The reference page and a headless harness that pulls exact pixels out of it. |
| `fpga/` | The chip on a Digilent Arty A7-35T, with a frame checker that compares the board with the simulation. |

## Checks (in `rtl/`)

| Command | What it compares with the model |
|---|---|
| `make check` | Every pixel of the picture and of each block, for a dozen frames. |
| `make check_seq` | Every output of the event sequencer, frame by frame, for 4200 frames from reset. |
| `make check_top` | Whole frames through the top level's pins from reset, plus the sync timing on every clock. |
| `make check_buttons` | The freeze and starburst inputs. |
| `make check_tt` | The same through the Tiny Tapeout wrapper's pins (`src/project.v`). |
| `make check_gates NETLIST=...` | The same on a hardened netlist, with plain models of its cells made from the cell library's logic functions. |

`make tables` regenerates the tables in `src/` from the model.

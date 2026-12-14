## How it works

A screen saver for a VGA monitor, 640 x 480 at 60 Hz in 64 colors, drawn with no frame buffer
and no memory: every pixel is computed from its position and the frame number as the beam
passes.

- **The flock.** Eighteen winged prisms in three depth planes drift left and down at three
  speeds and wrap around the screen. Each sways, rocks a few degrees, turns its pyramid and
  beats its wings (five wing pictures in a small ROM, played forward and back).
- **The sky.** A faint nebula and a field of twinkling stars behind the flock.
- **Light.** Every couple of seconds a white ray flies in and strikes a prism away from the
  screen's edge, which sprays a wedge of spectrum out the other side, with glows, flares and
  sparks. Shooting stars cross the screen in between.
- **Starbursts.** About one hit in eight (never the first) is a flash toward the viewer:
  turning spokes of color, expanding rings and particles rushing outward.

Everything that radiates from a struck prism is worked out in polar coordinates around it, from
one rectangular-to-polar converter, with distances handled as logarithms so that perspective
motion needs no divider. An event sequencer with a 16-bit shift register for randomness decides
what happens; it has no multiplier either, only tables indexed by the frames since the hit.

## How to test

Connect a Tiny VGA Pmod to the output port and a VGA monitor to it, select the design, and
give it a 25.175 MHz clock (25.2 MHz also works) and a reset. The flock appears at once; the
first ray arrives within a second and the first starburst about six seconds after reset.

| Input | Effect |
|---|---|
| `ui[0]` | Freeze the animation while high (the picture stays on screen). |
| `ui[1]` | Make the next hit a starburst. Held high, every hit is one. |

## External hardware

[Tiny VGA Pmod](https://github.com/mole99/tiny-vga) on the output port.

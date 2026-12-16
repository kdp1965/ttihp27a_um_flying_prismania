## How it works

A screen saver for a VGA monitor, 640 x 480 at 60 Hz in 64 colors, drawn with no frame buffer:
every pixel is computed from its position and the frame number as the beam passes.  On its own
the chip plays one show.  With a QSPI flash on the bidirectional pins it becomes a player: five
more programs draw from the flash and from a 512 x 32 bit memory on the chip.

### The chip's own show (program 0)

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

### The player (programs 1 to 5)

The program is chosen with three pins at reset.  Each program owns one megabyte of the flash:
2 KB that is copied into the memory when the program starts, a stream of pictures, and a script
of 64 bits a frame for 4,096 frames (68 seconds), which then repeats.

| Program | What it shows |
|---|---|
| 0 | The chip's own show.  Needs no flash. |
| 1 | The flock and the light over a stored picture: 640 x 480 in 16 colors of 18 bits, streamed from the flash at a nibble a pixel. |
| 2 | A directed show: up to four pictures, 32 sets of colors for fades, and a script.  On the flash: fireworks over a city skyline, then a meteor shower over Paris. |
| 3 | A flight down a tunnel whose wall is a 64 x 32 texture in 16 colors, with the light at its far end and bolts fired down it. |
| 4 | The same flight with a 64 x 64 wall in four colors: the Tiny Tapeout logo. |
| 5 | "Fly anything": the flock with bodies from the flash between the prisms' wings (four bodies of 32 x 32 texels in 15 fixed colors), through a shower of shooting stars.  On the flash: pigs, the logo and a cube. |

How the pieces work:

- **The flash** is read with the quad I/O fast read at one nibble a pixel.  For that the chip
  is clocked at twice the pixel rate, 50.35 MHz, and a clock gate passes every other pulse to
  the picture's logic.  After reset the reader finds its own read latency (1, 2 or 3 clocks) by
  looking for eight known bytes at the start of the image; if it finds none, the chip plays its
  own show.
- **The memory** runs on the fast clock, so it is read twice in every pixel: a picture's nibble
  and then its color; the tunnel's texel and then its color; or one body texel for each of two
  planes of birds.
- **The script** supplies, frame by frame, the number the sequencer would otherwise draw at
  random, so it decides everything the dice would have: when an event starts, the ray's angle,
  spray or starburst, when a shooting star enters and on which path.  It also names the picture
  and the colors, where the light is centered, the tunnel's turn and its bolts, and can leave
  the prisms or the events' light out.
- **The tunnel** costs almost nothing: the light engine already has every pixel's angle and
  log-distance around the light's center, and those are the wall's two coordinates.
- **The bodies** ride the planes that fly the prisms: the plane paints its wings, and the body
  is looked up at the pixel's place in the bird's own space, so it is scaled and tilted with
  the bird for nothing.

[docs/player.md](player.md) is the full reference: the flash layout, the formats of pictures,
walls and bodies, every bit of the script, how the sequencer reads its number, and the tools
that build the flash image and import and export the bodies.

## How to test

**Without a flash.**  Connect a Tiny VGA Pmod to the output port and a VGA monitor to it,
select the design, leave all inputs low, and give it a 25.175 MHz clock (25.2 MHz also works)
and a reset.  The flock appears at once; the first ray arrives within a second and the first
starburst about six seconds after reset.

**With the flash.**  Add a Tiny Tapeout QSPI Pmod to the bidirectional port, with the image
from `model/flash_image.py` written at address 0 of its flash (5.5 MB).  Set `ui[7]` high, give
the chip a 50.35 MHz clock (50.4 MHz also works), set the program on `ui[4:2]`, and reset.  The
program starts within a few milliseconds.  To change the program, change the pins and reset
again.

| Input | Effect |
|---|---|
| `ui[0]` | Freeze the animation while high (the picture stays on screen). |
| `ui[1]` | Make the next hit a starburst. Held high, every hit is one. |
| `ui[4:2]` | The program, 0 to 5, read at reset. |
| `ui[7]` | The clock: low for 25.175 MHz (program 0 only), high for 50.35 MHz (all programs). Set it before reset. |

With `ui[7]` high and no flash, or a flash without the image, the chip plays its own show
whatever the program pins say.

## External hardware

- [Tiny VGA Pmod](https://github.com/mole99/tiny-vga) on the output port.
- For programs 1 to 5: the [Tiny Tapeout QSPI Pmod](https://github.com/mole99/qspi-pmod) on the
  bidirectional port.  Only its flash is used; its two RAMs are held deselected.

<!--
Laying this page out for the datasheet (pandoc to Typst, A4):
  - A table cannot break across a page, so keep tables short; long ones are better as lists.
  - A table's column widths come from the dashes of its separator row, in proportion, and ":---"
    aligns a column left.  With plain "|---|---|" every column is the same width and centered.
  - Code blocks do not wrap well: keep their lines under 62 characters.
  - Figures are scaled to the page's width: an AscEE drawing over about 125 columns gets small.
  python docs/build_datasheet.py out/datasheet.pdf   builds the pages to look at.
  - The paragraph before the first heading is there for the project's page on tinytapeout.com:
    the page puts this file right under its own list of links (GitHub, 3D viewer, VGA
    Playground), and that list cannot be added to.  Keep it first, and keep the link written
    as [text](address): the page does not turn a bare address into a link.
-->

**Watch it in your browser:
[kdp1965.github.io/prismania_websim](https://kdp1965.github.io/prismania_websim/)**
(all eight programs, from a model of the chip at its own 60 frames a second, with the flash's
image behind it and the eight `ui` pins as switches).

## What it is

A screen saver for a VGA monitor, 640 x 480 at 60 Hz in 64 colors, drawn with no frame buffer:
every pixel is computed from its position and the frame number as the beam passes.  On its own
the chip plays one show.  With a QSPI flash on the bidirectional pins it becomes a player: seven
more programs draw from the flash and from a 512 x 32 bit memory on the chip.

### Flying Prisms - The built in demo (program 0)

- **The flock.** Eighteen winged prisms in three depth planes drift left and down at three
  speeds and wrap around the screen. Each sways, rocks a few degrees, turns its pyramid and
  beats its wings (five wing pictures in a small ROM, played forward and back).
- **The sky.** A faint nebula and a field of twinkling stars behind the flock.
- **Light.** Every couple of seconds a white ray flies in and strikes a prism away from the
  screen's edge, which sprays a wedge of spectrum out the other side, with glows, flares and
  sparks. Shooting stars cross the screen in between.
- **Starbursts.** About one hit in eight is a flash toward the viewer:
  turning spokes of color, expanding rings and particles rushing outward.

Everything that radiates from a struck prism is worked out in polar coordinates around it, from
one rectangular-to-polar converter, with distances handled as logarithms so that perspective
motion needs no divider. An event sequencer with a 16-bit shift register for randomness decides
what happens; it has no multiplier either, only tables indexed by the frames since the hit.

### The player (programs 1 to 7)

The program is chosen with three pins at reset.  Each program owns one megabyte of the flash:
2 KB that is copied into the memory when the program starts, a stream of pictures, and a script
of 64 bits a frame for 4,096 frames (68 seconds), which then repeats.

| Program | What it shows |
|:----------|:----------------------------------------------------------------------|
| 0 | The chip's own show.  Needs no flash. |
| 1 | The flock and the light over a stored picture: 640 x 480 in 16 colors of 18 bits, streamed from the flash at a nibble a pixel.  On the flash: the pyramids at dusk, so that the prisms fly over the pyramids. |
| 2 | A directed show: up to four pictures, 32 sets of colors for fades, and a script.  On the flash: fireworks over a city skyline, then a meteor shower over Paris. |
| 3 | A flight down a tunnel whose wall is a 64 x 32 texture in 16 colors, with the light at its far end and bolts fired down it. |
| 4 | The same flight with a 64 x 64 wall in four colors, the Tiny Tapeout logo, and no bolts. |
| 5 | "Fly anything": the flock with bodies from the flash between the prisms' wings (four bodies of 32 x 32 texels in 15 fixed colors), through a shower of shooting stars.  On the flash: pigs, the logo and a cube. |
| 6 | A second flock with four bodies of its own, over a picture from the flash in the same fifteen colors.  On the flash: a heart, a star, a face and a ring, at dusk over a line of hills, with Jupiter close by and the chip's stars around it. |
| 7 | A spiral galaxy turning around a black hole, seen from a slant in the chip's own sky.  It is the tunnel's lookup with a wall that winds; the black hole swallows most of what the events send at it. |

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
- **The galaxy** is the tunnel again.  A wall of diagonal stripes is a spiral in those two
  coordinates; the script slides and turns it, each band of distance has its own colors, the
  sky shows where it is faint, and the view can be tilted.
- **The bodies** ride the planes that fly the prisms: the plane paints its wings, and the body
  is looked up at the pixel's place in the bird's own space, so it is scaled and tilted with
  the bird for nothing.
- **Cycling.**  With `ui[5]` high the chip plays every program in turn, 1,024 frames (17
  seconds) each.  A change of program is a reset the chip gives itself on a blank line of the
  scan, timed so that the sync pulses do not move: the monitor sees no break.

The rest of this page is the reference: the architecture, then the programs, the flash layout,
the formats of pictures, walls and bodies, every bit of the script, how the sequencer reads its
number, and the tools that build the flash image and import and export the bodies.  The Verilog
says the same things where they are done, in `src/`; the model that computes every pixel the
same way is `model/prismania.py`, and `model/flash_image.py` builds the flash image.

## Architecture

![](block_diag.png)

The wrapper (`src/project.v`) holds the reset synchronizer, the register that keeps the program
pins as they were at reset (and counts through the programs when the chip is cycling), and the
clock gate.  Everything else is one module each:

| Block | File | What it does |
|:---------------------------|:------------------------|:-----------------------------------|
| Video Timing | `fp_video.v` | Counts the raster: 800 x 525 positions, and the frame number |
| Event Sequencer | `fp_sequencer.v` | The only memory of what is going on: steps once a frame and gives the picture its setup for that frame |
| Picture | `fp_frame.v` | The color of one pixel, from its position, the frame number and the setup |
| Bird Plane (three) | `fp_bird_plane.v` | The winged prisms of one depth |
| Light Engine | `fp_impact.v`, `fp_polar.v` | Everything that radiates from a struck prism |
| Output Regs | `fp_top.v` | Color and sync registered together: glitch free, three pixel clocks after the raster position |
| Flash Reader | `fp_flash.v` | A stream of nibbles from the QSPI flash, from any address asked for |
| Player | `fp_player.v` | The programs: loads the memory, reads the script, streams pictures, looks up walls and bodies |
| Memory | `fp_sram_512x32.v` | The IHP 512 x 32 single-port SRAM macro |
| Clock Gate | `fp_clock_gate.v` | The picture's clock from the chip's |

The picture side (video timing, sequencer, picture) is the screen saver, and runs alone when no
program is chosen.  The player reaches into it at a few points only: it can replace what is
behind everything (the backdrop), give two of the bird planes bodies, hand the sequencer its
number, and switch the prisms or the light off.  In return it takes the raster position, the
frame number, the light engine's angle and log-distance (for the tunnel) and the planes' body
addresses.

### The two clocks

The picture needs one clock a pixel.  The flash gives a nibble for every two clocks of its
controller, because the SPI clock (SCK) is a flop that toggles.  So the chip is clocked at
twice the pixel rate, 50.35 MHz, and the clock gate passes every other pulse to the picture's
logic (`pixclk`), which never knows the difference.  `phase` is high when the next edge of
`clk` is one the picture gets too.

The flash reader and the memory run on `clk` itself.  That gives the memory two uses in every
pixel: slot A at the edge the picture does not get, and slot B at the edge it does.  Signals
that cross between the two clock trees always change on one kind of edge and are looked at on
the other, so each has half a pixel to settle.

That is so whatever the chip plays.  Program 0 reads nothing from the flash and could do with
the pixel clock alone, but it runs from the same clock as the rest: one clock serves the chip,
and nothing has to say which one it has been given.

![](clock_timing.png)

### The picture

Nothing remembers a picture.  Every block answers "what is at this pixel, on this frame?" and
the compositor lays the answers over one another, back to front, with two operations a channel:
a prism's paint *covers* what is behind it, and light is *added* and stops at full brightness.
The order is the background (the sky and stars, or the player's backdrop), the far plane, the
middle plane, the near plane, and then the struck prism's light and both shooting stars over
everything.

Colors inside the design are 18 bits, six a channel.  The pins have two bits a channel, so the
last step is an ordered 4 x 4 dither: rounding 64 levels to four is three comparisons, and the
dither moves the three thresholds by an amount that depends on where the pixel is in the
pattern.

The bird planes and the light engine are two pipeline stages each, and the output register is a
third, so the pins are three pixel clocks behind the raster position.  Color and sync are
delayed alike, which a monitor cannot see.

![](picture_arch.png)

### A bird plane

All the birds of one depth live in a 640 x 480 world that slides left and down under the screen
and wraps around.  For the pixel being drawn the plane finds its place in that world, finds the
bird whose box covers the place (or, where the birds wear a player's bodies, whose body square
does), and moves into that bird's own coordinates ("bird space"): the
offset from the bird's center, less its sway, divided by its size, turned by a few degrees of
tilt.  There the wings are a lookup in one of five wing pictures and the pyramid is four edge
equations.

Two things leave the plane besides its paint.  It flags the one pixel at the center of the bird
the sequencer is watching, which is how the sequencer learns where a prism is without working
it out a second time.  And its bird-space coordinates are the address of a body texel: in
program 5 the pyramid is left out and the player's memory supplies what is drawn there.

![](bird_plane_arch.png)

### The light engine

Every effect is described in polar coordinates around the struck prism, so one
rectangular-to-polar converter serves them all.  Radial distances are handled as logarithms,
which turns "distance from an axis" and "perspective motion" into additions: there is no
divider.  Brightness is a four-bit level, each step about 0.71 times dimmer, so fading a light
is adding to its level and dimming a color is a shift: there is no multiplier between a light
and the screen.

The converter's two outputs are also the tunnel's two coordinates, which is why programs 3 and
4 cost so little.

![](light_arch.png)

### The flash reader

The player asks for a place in the flash, and some two dozen pixels later the nibbles from
there on are to be had, one a pixel for as long as it takes them.  A queue of four nibbles sits
between the flash and the picture, and the SPI clock runs only while there is room in it: that
is how the stream waits through the blanking without losing anything.

![](flash_arch.png)

### The player

The player is a small state machine (wait for the flash, ask for the program's first 2 KB, load
them into the memory, show) and the paths that turn flash nibbles and memory words into things
the picture can use.  Each program uses some of them:

| Program | Slot A reads | Slot B reads | Gives the picture |
|:----------|:-------------------|:-----------------------|:------------------------|
| 1, 2 | nothing | the color of the flash's nibble | the backdrop |
| 3, 4 | the wall word the pixel falls in | the color of the texel picked from that word | the backdrop, dimmed by distance, bolts over it |
| 7 | the wall word the pixel falls in | the color of that texel in the pixel's zone of distance | the backdrop, and where it is faint enough for the sky to show |
| 5, 6 | the near plane's body word | the middle plane's body word | a body texel for each plane |

![](player_arch.png)

## Programs in detail

The program is the number on `ui_in[4:2]`, read once, as the chip comes out of reset.  There
are two tunnels (3 and 4) and two flocks with bodies (5 and 6), a directed show (2) and a
galaxy (7).  Each has its own megabyte of the flash, so its own pictures, colors, bodies and
script.

| Program | What it shows | Memory holds | Flash stream | Script |
|:-------------|:----------------------------------|:-------------------|:-------------------|:-----------|
| 0 | The chip's own show: the flock, the sky, rays, sprays, starbursts, shooting stars | nothing | none | none |
| 1 | The same flock and light over a stored picture (the pyramids at dusk) | 16 colors | one picture | none |
| 2 | A directed show: pictures behind the light, scenes, fades (fireworks over a city, a meteor shower over Paris) | up to 32 sets of 16 colors | up to four pictures | yes |
| 3 | A flight down a tunnel with a textured wall, the light at its far end, and bolts fired down it | 16 colors and a 64 x 32 wall | none | yes |
| 4 | The same flight with a finer wall in four colors (the Tiny Tapeout logo), and no bolts | 4 colors and a 64 x 64 wall | none | yes |
| 5 | The flock with bodies of its own between the prisms' wings (pigs, the logo, a cube), over the sky, with a shower of shooting stars | four 32 x 32 bodies | none (it could have pictures, as program 6) | yes |
| 6 | A second flock with bodies: as program 5, from its own megabyte (a heart, a star, a face, a ring; a livelier shower), over a picture in the bodies' fixed colors | four 32 x 32 bodies | up to four pictures | yes |
| 7 | A spiral galaxy around a black hole: the tunnel's lookup, slid and turned by the script, in the chip's own sky | 16 zones of 16 colors and a wall in either tunnel's format | none | yes |

A program other than 0 needs the flash.  Until the flash has answered and the memory is loaded
(a few milliseconds), and for good if there is no flash of ours, the chip's own show plays.

## Pins and the two clock rates

| Pin | Use |
|:------------------------------|:-------------------------------------------------|
| `ui_in[0]` | Freeze: hold the animation still while high |
| `ui_in[1]` | Starburst: make the next hit a flash toward the viewer.  Not in program 7 (below) |
| `ui_in[4:2]` | The program, 0 to 7, read at reset |
| `ui_in[5]` | Cycle: play each program for 1,024 frames, then the next.  Read at reset |
| `ui_in[7:6]` | Which of program 7's four galaxies, read at reset |
| `clk` | 50.35 MHz, twice the pixel rate, whatever is played (below) |
| `uo_out` | The Tiny VGA Pmod: `[0]` R1, `[1]` G1, `[2]` B1, `[3]` vertical sync (`vga_v`), `[4]` R0, `[5]` G0, `[6]` B0, `[7]` horizontal sync (`vga_h`) |
| `uio[0]` | Flash chip select (out) |
| `uio[1]`, `uio[2]`, `uio[4]`, `uio[5]` | Flash data 0, 1, 2, 3 (both ways) |
| `uio[3]` | Flash clock (out) |
| `uio[6]`, `uio[7]` | The QSPI Pmod's two RAM selects, held high (out) |

The picture needs one clock a pixel, 25.175 MHz.  The flash controller's SPI clock is a flop
that toggles, so it delivers a nibble for every two clocks of the chip: to get a nibble a pixel
the chip is run twice as fast, at 50.35 MHz (50.4 MHz also works).  A clock gate passes every
other pulse to the picture's logic; the flash reader and the memory run on the fast clock.

That is the chip's one clock, whatever it plays: program 0 reads nothing from the flash, but
it runs from the same clock as the rest.  With 25.175 MHz, the usual clock of a VGA project,
the picture comes out at half its rate, which a monitor does not show.

After every reset the chip looks for its image in the flash, whatever the program.  So the
three chip selects and the flash clock on the bidirectional pins are outputs from reset on,
and the four data pins are outputs while the chip sends a command or an address.  With no
Pmod there, or no image of ours in its flash, the chip's own show plays.

### The galaxy's number, and the starburst button

Program 7's megabyte holds four galaxies, and `ui_in[7:6]`, read at reset as the program's
pins are, say which one plays: the player puts the two bits into its flash addresses (see
"Program 7: the galaxy").

The starburst button works in every program but 7: a starburst the script did not ask for
would put the galaxy's events out of step with it.

### Cycling through the programs

With `ui_in[5]` high at reset the chip plays the program on `ui_in[4:2]` for 1,024 frames (17
seconds, half the time the flock's motion takes to repeat), then the next, and after 7 comes 0:
all eight in two and a quarter minutes.  A turn is a program's first 1,024 frames from reset:
of the directed show on the flash that is one whole round, the city and then Paris.

A change of program is a reset the chip gives itself, so that each program starts exactly as
it does from the reset pin.  It is done where a monitor cannot see it.  Reset parks the scan at
pixel 640 of the frame's last line, which is blank.  So the chip resets itself while the scan
is on that line, four pixels before that place, for just so many clocks that the scan leaves
its parking place at the moment it would have passed it anyway.  The sync pulses come when
they always do; the first frame of the new program is the chip's own show, while the memory
loads, and the program plays from the second.

Only the program number and the cycle bit are spared by that reset: the pin alone resets
those.  Without a flash of ours there is nothing to cycle through, and the chip's own show
plays on without a break.  Freeze holds the frame number, and with it the change.

## The flash

![](flash_map.png)

A QSPI NOR flash of the Winbond W25Q kind, on the Tiny Tapeout QSPI Pmod.  It is read with the
fast read, quad I/O command (EBh), one nibble a pixel.

| Address | What |
|:-------------|:-------------------------------------------------------------------|
| `000000h` | `MAGIC`: the eight bytes `5A A5 3C C3 0F F0 69 96` |
| `100000h` | Program 1's megabyte |
| `200000h` | Program 2's |
| `300000h` | Program 3's |
| `400000h` | Program 4's |
| `500000h` | Program 5's |
| `600000h` | Program 6's |
| `700000h` | Program 7's: four galaxies, a quarter of the megabyte each (`700000h`, `740000h`, `780000h`, `7C0000h`) |

The image `model/flash_image.py` writes is 8,355,840 bytes (to `7F7FFFh`): it fills an 8 MB flash.

**MAGIC and the read latency.**  The flash's answer takes about one fast clock to come back
through the pins, more or less by the board.  After reset the reader waits 2.6 ms for the flash
to power up, then reads the first 16 nibbles sampling 1, 2 and 3 fast clocks late in turn, until
they are MAGIC.  That setting is kept.  If none gives MAGIC there is no flash of ours: `present`
stays low and the chip shows its own show.

**A program's megabyte** is laid out the same way for every program:

| Offset | Size | What |
|:----------------------|:------------------------|:--------------------------------|
| `+000000h` | 2 KB | The memory's contents: 512 words of 32 bits, each most significant byte first |
| `+000800h` | 153,600 bytes | The stream: program 1's picture; the first picture of programs 2, 5 and 6 |
| `+030000h` | 32 KB | The script: 8 bytes for each of 4,096 frames (programs 2 to 7) |
| `+040800h`, `+080800h`, `+0C0800h` | 153,600 bytes each | The second, third and fourth pictures of programs 2, 5 and 6 |

(A first picture is 153,600 bytes from `+000800h`, which ends below the script.)

**`FLASH_BASE`** is a parameter of the chip's top level: where the image begins.  It is 0 on the
chip.  The Arty build sets it to `800000h`, so the image sits in the upper half of the Pmod's
16 MB flash and whatever is in the lower half is left alone.

## The memory

The IHP macro `RM_IHPSG13_1P_512x32_c2_bm_bist`: 512 words of 32 bits, one port.  When a
program starts the player copies its megabyte's first 2 KB into it, which takes 4,096 pixel
clocks, and from the next whole frame the program draws.

The memory runs on the fast clock, so it can be used twice in every pixel:

| Slot | When | Used for |
|:-------|:-------------------------------|:----------------------------------------|
| A | the fast clock the picture does not get | loading; the tunnel's wall word; the near plane's body word |
| B | the fast clock the picture gets too | a picture's color; the tunnel's color; the middle plane's body word |

Two uses a pixel is what limits the programs: a tunnel needs a texel and then its color; bodies
need a texel for each of two planes, which leaves no read for a color (hence a fixed palette)
and none for a third plane or a backdrop.

**A color** in the memory is 18 bits in the low end of a word: `{red[5:0], green[5:0],
blue[5:0]}`.  The pins have two bits a channel; an ordered 4 x 4 dither makes up the difference,
for every pixel of every program.

## Program 1: a picture

| | |
|:---------|:-----------------------------------------------------------------------|
| Memory | words 0 to 15: the picture's 16 colors |
| Stream | 480 rows of 640 pixels, a nibble each: which of the 16 colors.  Two pixels to a byte, the first in the high nibble.  153,600 bytes. |

The picture takes the place of the sky and the stars.  The flock and the light are drawn over
it as in the chip's own show.  There is no script: the sequencer throws its own dice.

On the flash the picture is the pyramids of Giza at dusk (`pyramids()` in
`model/flash_image.py`): three pyramids and three small ones against the afterglow, a crescent
moon and stars, dunes, palms and a caravan.  Its colors are chosen by what the output makes of
them.  A channel's six bits leave the chip as two, through a small ordered pattern: 17 to 25
of 63 comes out as level 1 everywhere and 38 to 46 as level 2, and a value between the two
ranges as a mix of both.  So a color whose channels sit in those ranges is flat on the
screen, and one that does not can change its hue as well as its texture: the stone's lit
face is (38, 20, 8), a brown; with less red and the same green it turns olive.

One read of the flash serves a whole frame: it is begun in the blanking before the first line,
and the reader's four-nibble queue holds the stream still between lines.

## Program 2: a directed show

| | |
|:---------|:-----------------------------------------------------------------------|
| Memory | up to 32 sets of 16 colors: set `s` is words `16 s` to `16 s + 15` |
| Stream | up to four pictures like program 1's, at `+000800h`, `+040800h`, `+080800h`, `+0C0800h` |
| Script | at `+030000h` (see "The script" below) |

Each frame the script names a picture and a set of colors.  A change of picture is a change of
scene; stepping through sets of the same colors made dimmer is a fade.  The script can also
leave the prisms out, leave the events' light out, slow the shooting stars, and say where the
light is centered.

**The show on the flash** (`fireworks()` in `model/flash_image.py`): a round of 1,024 frames
(17 seconds, a program's turn when the chip cycles), four times in the script.

| Frames of the round | Scene |
|:-------------------|:-------------------------------------------------------------|
| 0 to 23 | the city comes up from black (sets 7 to 0, three frames each) |
| 24 to 487 | the city; two rockets, each a starburst at a spot in the sky the script names, its ray coming up from below like a rocket's trail, and a fast shooting star crosses upward a little after each.  (The round's first event runs unseen: the first after reset cannot be a starburst, and two starbursts with it before them fill the city's time exactly) |
| 488 to 511 | the city goes down to black |
| 512 to 535 | Paris comes up (sets 15 to 8) |
| 536 to 999 | Paris; no fireworks (the events run unseen), and a shooting star a second at half speed, with a second one close behind every fourth second |
| 1000 to 1023 | Paris goes down to black |

Sets 0 to 7 are the city's colors from full brightness to black, 8 to 15 Paris's.  The other 16
sets are free.  The prisms are left out for the whole show.

## Programs 3 and 4: the tunnel

The light engine works out, for every pixel, its angle around the light's center (4,096 to a
turn) and the logarithm of its distance from it (128 to an octave).  Around a tunnel's axis
those are the wall's two coordinates, so the wall needs no arithmetic of its own:

    turned = angle + the script's turn          (12 bits, wraps)
    flown  = log distance - 2 x frame number    (11 bits, wraps)

`turned` is the way around and `flown` the way along; subtracting the frame number is the
flight (an octave in 64 frames).  The axis is the light's center, which the script moves.

| The wall | Program 3 | Program 4 |
|:---------------------|:-----------------------------|:-----------------------------|
| Colors | 16, in words 0 to 15 | 4, in words 0 to 3 |
| Wall | 32 rows along by 64 texels around | 64 rows along by 64 texels around |
| A texel | 4 bits; 32 angle units by 8 log units | 2 bits; 16 angle units by 4 log units |
| The wall covers | half a turn (it goes around twice) by two octaves | a quarter turn (four times around) by two octaves |
| A word holds | 8 texels, the first in the top nibble | 16 texels, the first in the top two bits |
| Word of a texel | `256 + 8 row + column / 8` | `256 + 4 row + column / 16` |
| Row, column | `flown[7:3]`, `turned[10:5]` | `flown[7:2]`, `turned[9:4]` |

Both walls are words 256 to 511.  Program 4 spends the same 256 words on detail in place of
colors: a picture 64 texels square takes the place on the screen that one 32 square takes in
program 3.

**Shading.**  Outside a radius of 256 pixels (log distance 1,024) the wall is at full
brightness; inside, it is one brightness level dimmer (about 0.71 times) for every 64 log
units, half an octave, down to black at the far end.

**Timing.**  The two lookups take two clocks more than the light engine, so the tunnel at a
pixel is the one worked out for the position two pixels to its left.

**Bolts.**  A pair of bolts flies down the tunnel, mirror images either side of straight down
(angle 1,024).  A pixel is on a bolt if its angle is within 14 units of the bolt's (the white
core) or 40 (the orange edge, `#ff5a1e`), and its log distance is within 160 units behind the
bolt's head.  So a bolt gets shorter and thinner as it recedes with no arithmetic for it.  The
script places it frame by frame (the last 12 bits of a script row); a row with those bits all
zero has no bolts.

**The shows on the flash** (`tunnel_show()`): the prisms are left out, the axis wanders in a slow figure of eight
(70 pixels across in 1,024 frames, 45 down in 512), the tunnel turns one way and back at up to
7 angle units a frame, and one event in three is a starburst.  In program 3 a pair of bolts
leaves every 150 frames and takes 124 to reach the far end.  Program 4's script is the same
one with no bolts (`tunnel_show(bolts=False)`), so nothing crosses its logo.

Program 3's wall is panels with lights and a striped strip (`panel_wall()`).  Program 4's is
the logo (`logo_wall()`), read from the picture `model/sprites/ttlogo.png`: 64 x 64 pixels, a
pixel a texel.  Where the picture is see-through the wall is its dark ground; the three colors
the picture uses most are the wall's other three; any other color counts as the nearest of
those.  So the logo can be redrawn in a paint program and the image built again.

The picture goes on the wall as it is, which wraps the logo around the tunnel: its level
lines are arcs on the monitor and its upright lines point at the axis.  A slanted straight
line in the picture is a spiral on the monitor.  For it to be straight there, its row at
each column has to be

    row = row0 + 32 x log2(1 / cos((column - column0) x pi / 128))

and it stays straight as the tunnel turns and the flight goes on, which only turn and scale
what is on the monitor.  The long stroke across the logo is drawn that way:
`model/sprites/straighten_logo.py` takes the logo as it was drawn flat (`ttlogo_flat.png`)
and draws that stroke again between its two ends, up to 11 rows above where it was.  The
logo is wrapped and the stroke is not, so the stroke leaves the logo twice on its way and
shows as three pieces in a line.

## Program 7: the galaxy

The tunnel's lookup again, with four things changed.  They turn a wall into a spiral galaxy
with a black hole in the middle, seen from a slant, in the chip's own sky.

![](screenshot_galaxy.png)

| | |
|:---------|:-----------------------------------------------------------------------|
| Memory | words 0 to 255: 16 zones of 16 colors.  Words 256 to 511: the wall, in the format of program 3 or of program 4, as the script says |
| Stream | none |
| Script | at `+030000h` (see "The script" below) |

    turned = angle + the script's turn            (12 bits, wraps: as the tunnel)
    flown  = log distance - the script's slide    (11 bits, wraps: the script's, not the frame number)

**Why it is a spiral.**  Nothing draws the curve.  In the wall on the flash, each row is the row
before moved two texels around: a diagonal stripe.  A diagonal in angle against the logarithm of
distance is a logarithmic spiral on the screen: here the arm goes a quarter of a turn around for
every octave out.  The turn spins it.

**The slide.**  A tunnel's wall slides outward two log units a frame, which is the flight.  The
galaxy's script says where its wall has slid to, frame by frame, in the eleven bits where a
tunnel's script has its bolts.  So the script decides which way things on the arms move, and
how fast.  (On a wall of diagonal stripes a slide is also a turn: sliding it one log unit turns
the arms 8 angle units.  The script's turn can add to that or cancel it.)

**The wall's format** is the script's choice too, bit 11 of the row:

| Bit 11 | The wall | A texel | Around | Arms |
|:---------|:-------------------------------|:----------------------------|:-----------|:----------|
| clear | 32 rows by 64 texels of 4 bits (program 3's) | 32 angle units by 8 log units, 16 kinds | half a turn | two, or four if two are drawn across the wall |
| set | 64 rows by 64 texels of 2 bits (program 4's) | 16 angle units by 4 log units, 4 kinds | a quarter turn | four |

The memory holds one wall, so a script names one format throughout.

**The colors.**  Each half octave of distance is a zone with 16 colors of its own: zone `z` is
log distances `64 z` to `64 z + 63` (it begins at a radius of 2^(z/2) pixels), and its color `k`
is word `16 z + k`.  Sixteen zones reach a radius of 256.  A texel's number is a kind (between
the arms, the arm's skirt, its ridge, a knot of young stars) and the zone says what color that
kind has there.  So the black hole (zones of black), the ring of light around it (a zone of
white), the bulge and the fading disk are all colors, and nothing in the chip is particular to
them.  With the finer wall a zone has four colors, in the first four of its words.

**Brightness.**  The chip dims the outer half of every zone by one level, to three quarters, so
the steps are a quarter octave apart.  From a radius of 256 (log distance 1,024) it draws nothing.

**The sky shows through.**  A pixel of the galaxy that comes out faint (red, green and blue all
under 8 of 63) is not drawn: the chip's sky and stars are there instead.  So between the arms,
and more of each arm's skirt as the disk dims outward, which tapers the arms.  Not within a
radius of 16 of the middle: the black hole is black.  (Faint and not only black: a dim pixel in
front of a bright cloud of the sky would be a dark mark on it.)

**The tilt** is the script's bit 24, and any program with a script can use it.  The light
engine's polar converter is given twice the pixel's vertical distance from the center, so a
circle about the center comes out an ellipse half as tall as it is wide: the galaxy, a tunnel,
and the events' light, which goes by angle and distance too.  Only the light's flares stay
round (they go by the two distances themselves).  With the tilt on, keep the center between
lines 82 and 397: the converter's distance has ten bits, and beyond 1,023 it wraps.

**Four galaxies.**  The megabyte is four quarters, each laid out as a tunnel's megabyte is: a
memory's 2 KB, and a script `030000h` further on.  The pins `ui_in[7:6]`, as they
were at reset, are the two address bits that name the quarter, in the read of the memory and
in every read of the script.  That is all the chip knows of it: a galaxy is its own wall, its
own colors and its own script, and what the four are is the flash's business.  In the image
`model/flash_image.py` writes:

| `ui_in[7]` | `ui_in[6]` | At | The galaxy |
|:--|:--|:---------|:-----------------------------------------------------------|
| 0 | 0 | `700000h` | Four arms on the finer wall, in four colors (`galaxy_fine_wall()`): the picture above |
| 0 | 1 | `740000h` | Two arms on the 16-color wall (`galaxy_wall()`), with young stars and glowing clouds along them |
| 1 | 0 | `780000h` | Four arms on the 16-color wall (`galaxy_four_arm_wall()`): each arm half as many texels wide |
| 1 | 1 | `7C0000h` | Two arms that thin out into scattered stars (`galaxy_star_wall()`, `galaxy_star_colors()`) |

The last one uses the zones for more than brightness.  Its wall's kinds are a brightness and
a reach, the last zone the texel is seen in, and a zone's colors are black for the kinds whose
reach it is beyond: black is faint, so the sky shows there.  In the two inner zones of the
disk the arm is whole; each zone further out has fewer of its texels, the bright ones lasting
longest, and what is left is drawn more and more in the colors of stars.

**The show** (`tunnel_show(galaxy=True)`; the four have the same script, but for the wall
format it names): the galaxy is seen tilted, and drifts a little about the middle of the
screen.  Its wall slides inward half a log unit a frame, so what is on an arm falls toward the
black hole, an octave nearer every 256 frames; the turn of 6 angle units a frame leaves the
arms going around once in 34 seconds with their outer ends trailing.  The sequencer's events
are centered on the black hole, and what falls into one does not come out: of every three, two
are swallowed.  Their ray comes in, and from the frame it arrives the script leaves the
events' light out (flag 2) until the next event.  The third is a starburst, and is shown.

## Programs 5 and 6: bodies between the wings

The near and the middle plane paint their wings as in the chip's own show and leave the pyramid
and its glints out; a body from the memory is laid over the wings where the pyramid was.  The
far plane is left out of the picture.  Behind it all are the chip's own sky and stars.

| | |
|:---------------------|:-----------------------------------------------------------|
| Memory | all 512 words: four bodies, each 32 x 32 texels of 4 bits |
| A word holds | 8 texels, the first in the top nibble |
| Word of a texel | `128 body + 4 row + column / 8` |
| A texel covers | 4 x 4 pixels of bird space: on the screen about 4 pixels on a near bird, 2 to 3 on a middle one |
| A body covers | bird space from -64 to 63 across and down, its middle at the bird's |
| Which body | the low two bits of the bird's number in the flock |

The planes still do all of the flying: a bird's place, size, sway, wing beat, and the few
degrees it rocks.  The body takes only the pixel's place in the bird's own space, so it is
scaled and tilted with the bird for nothing.  The wings are a mirrored pair seen from the
front, so a body is something seen head-on.

The flock has 18 birds: numbers 0 to 6 are the far plane (not drawn), 7 to 12 the middle plane,
13 to 17 the near one.  So the middle plane wears bodies 3, 0, 1, 2, 3, 0 and the near plane
1, 2, 3, 0, 1.

**The colors are fixed.**  A texel's four bits name a color directly (the table is
`body_color` in `src/fp_frame.v`): the PICO-8 palette, with color 0 "nothing here" as it is for
a sprite in PICO-8, and one change.  PICO-8's black is its color 0, which leaves a sprite no
black to paint with; so here color 5, PICO-8's dark gray (`#5f574f`), is black.

| Texel | Color | Hex | Texel | Color | Hex |
|:--------|:-----------------|:-------------|:---------|:------------|:-------------|
| 0 (`.`) | nothing here | | 8 | red | `#ff004d` |
| 1 | dark blue | `#1d2b53` | 9 | orange | `#ffa300` |
| 2 | dark purple | `#7e2553` | 10 (`a`) | yellow | `#ffec27` |
| 3 | dark green | `#008751` | 11 (`b`) | green | `#00e436` |
| 4 | brown | `#ab5236` | 12 (`c`) | blue | `#29adff` |
| 5 | black | `#000000` | 13 (`d`) | lavender | `#83769c` |
| 6 | light gray | `#c2c3c7` | 14 (`e`) | pink | `#ff77a8` |
| 7 | white | `#fff1e8` | 15 (`f`) | peach | `#ffccaa` |

(Each is rounded to six bits a channel and dithered to the pins like every other color, so what
the screen shows is close to the PICO-8 color and not it: dark blue comes out as `#103055`,
white as `#fffff4`.  `model/sprites/bodies.gpl` is a GIMP palette of the colors as displayed.)

**Timing.**  The lookups take a pixel clock more than the wings' painting does, so a body
stands one pixel to the right of where its wings have it.

**The show on the flash** (`pig_show()`): the events' light is left out for the whole script
(the sequencer aims at prisms, and the far plane's are not in the picture), and the script
sends a shooting star a second, with a second one close behind every fourth second, at half
speed, falling to the left or to the right.

**Body squares first.**  A plane gives each pixel to one bird, by a box test, and the boxes
were made for prisms: a box reaches 52 bird-space pixels below its bird where a body reaches
64, and where two birds fly close together their boxes are cut back to a line between them.
Drawn by the boxes alone, a body would lose its lowest rows whenever its bird swayed downward.
So a bird of the middle or the near plane has a second box, its *body square*: 64 pixels at
its size each way from its resting place, with room for its sway and its tilt.  While the birds
wear bodies, a pixel inside a body square is that bird's, whatever the boxes say; only a pixel
in no body square goes to the bird whose box covers it.  The square tests are constants in
`src/fp_bird_select.v` like the box tests (`body_squares()` in the model), looked at only in
programs 5 and 6: the prisms' own picture is not changed by them.

What it means on the screen: a body is whole wherever no other body of its plane is in the way,
and it lies over a neighbor's wing tip where the two are close (the neighbor's wing ends at the
square's edge).  Two body squares of one plane may not overlap either, and where two would,
they are cut back to a line between the birds.  That happens only between near-plane birds,
and costs a body a few texels in its corners at the times its bird sways that way.
`model/sprites/safe_area.txt` has, for each body, the texels that are shown in every frame on
every bird that wears it: all 1,024 of body 2, all but 6 and 9 corner texels of bodies 0 and 3,
and all but 61 of body 1, in its four corners.  `bodies_tool.py safe` works that out from the
model's flock, and `bodies_tool.py check` says how much of what is painted lies outside it.

**A picture behind the birds.**  Program 1's picture needs the memory, to turn each of its
nibbles into one of its 16 colors, and the bodies have all of the memory and both of its reads.
But the bodies' own colors are a fixed table in the logic, not in the memory.  So a sprite
program can have a picture from the flash behind its birds if the picture is in those same
fifteen colors: its nibble then goes through the fixed table, and the memory is not asked.

| What | How |
|:------------------------|:-----------------------------------------------------------|
| Where | Up to four pictures in the program's megabyte, where program 2 has its own: `+000800h`, `+040800h`, `+080800h`, `+0C0800h` |
| Format | 480 rows of 640 pixels, a nibble each: the number of one of the bodies' colors (the table above) |
| Nibble 0 | "Nothing here", as in a body: the chip's own sky, nebula and stars show through the picture |
| Chosen by | The script's field (see "The script"): bit 16 of the row puts a picture behind the birds in the frame that follows, bits 18 and 17 say which.  With bit 16 clear no stream is read and the sky is the chip's own |
| Not there | Fades: program 2 fades by stepping through sets of colors in the memory, and here there is one set, fixed |

The birds, their bodies and the shooting stars are drawn over the picture as they are over the
sky.  Program 5's script leaves the bit clear: its pigs fly in space.

**Limits.**  Bodies cannot fly through the tunnel, or over a picture in colors of its own:
those need the memory and its two reads.  Only programs 5 and 6 turn the bodies on.

**Program 6** is the same kind of program with its own megabyte: four more bodies
(`model/sprites/bodies6.txt`: a heart, a star, a smiling face and a ring with icing, drawn by
a few lines of arithmetic as something to start from, each filling its 32 x 32 texels), its
own script (`second_flock_show()`: the stars at their own speed, slow and fast, one every
three quarters of a second), and a picture behind the birds for the whole of it
(`model/sprites/backdrop6.png`: dusk over a line of hills with Jupiter large in the upper
left, see-through above the afterglow so that the chip's stars and nebula are its sky).

## The script

Programs 2 to 7 have a script at `+030000h` of their megabyte: 8 bytes, one row, for each of
4,096 frames (68.3 seconds).  After the last row the script begins again.

The row of frame `f` is read in the blanking after `f`'s last line.

| Bits of the row | Field | Meaning |
|:---------------------|:------------|:-----------------------------------------------|
| 63 to 48 | number | What the sequencer uses in place of its random number as it steps from frame `f` to `f + 1` |
| 47 to 44 | flags | See below |
| 43 to 34 | center x | 0 to 639 |
| 33 to 25 | center y | 0 to 479 |
| 24 | tilt | The view from a slant: the polar converter is given twice the vertical distance (see "Program 7: the galaxy") |
| 23 to 12 | field | Program 2: bits 23 to 19 the set of colors, bits 18 and 17 the picture.  Programs 3, 4 and 7: the turn of the tunnel or the galaxy, in 4,096ths of a turn.  Programs 5 and 6: bit 16 a picture is behind the birds, bits 18 and 17 which one |
| 11 to 0 | bolts | Programs 3 and 4: bit 11 a pair of bolts is there; bits 10 to 4 how far they have got (the log distance of their heads from the axis, in sixteenths: 16 log units a step); bits 3 to 0 how far to either side of straight down, in steps of 64 angle units.  Program 7: bit 11 the wall's format (set: the finer wall); bits 10 to 0 where the wall has slid to, in log units |

The row is stored most significant byte first: bytes 0 and 1 are the number, the high nibble of
byte 2 the flags, and so on down to the bolts in the last twelve bits.  (The chip takes it in as
sixteen nibbles, which is how `src/fp_player.v` and `script_bytes()` number its parts.)

**The flags:**

| Flag | Bit of the row | When set |
|:-------|:-------------------|:----------------------------------------------------|
| 0 | 44 | The light is centered at the row's center x and y, not on a prism |
| 1 | 45 | The prisms (in program 5, the wings and bodies) are left out of the picture |
| 2 | 46 | The events' light is left out.  The sequencer runs its events all the same, unseen; shooting stars still show |
| 3 | 47 | The shooting stars fly at half their speed |

**When a row takes effect.**  Its number decides what the sequencer does at the end of frame
`f`.  Its flags, center and the last two fields hold through frame `f + 1`: frame `f + 1` shows
the picture, colors, turn and bolts that row `f` names.

**The script repeats, and the sequencer does not start again when it does.**  So a script
should leave the sequencer, at its last row, as it found it at its first: about to choose an
event, with no shooting star in flight.  Then every pass is the same.  The scripts on the flash
do this by choosing each event's length so that the last one ends exactly with the script
(`lengths_to()` and `can_fill()` in `model/flash_image.py`).

## The sequencer, and how a script directs it

The picture has no memory of what is going on: it draws whatever setup it is given.  The
sequencer (`src/fp_sequencer.v`) is the memory.  It holds a little state, steps it once a
frame, and turns it into the setup: where the light is centered, which way the ray comes in,
how bright each part of the light is, and where the shooting stars are.

Every choice it makes reads one 16-bit number a frame.  Left to itself that number is a shift
register stepped 16 times a frame.  Under a script it is the row's number, so the script decides
everything the dice would have.

![](sequencer_arch.png)

### An event

A ray of light strikes a prism.  There is one event at a time, and it goes through five phases.
In each, this is what the frame's number decides:

- **`CHOOSE_A`** (1 frame).  All 16 bits are the event's seed (its sparks, spokes and streaks).  Bits 2 to 0 all zero make it a **starburst**; anything else a spray.  The first event after reset is never a starburst, and the starburst pin makes the next one a starburst whatever the number.
- **`CHOOSE_B`** (1 frame).  Bits 7 to 0: the side the **ray arrives from**, in 256ths of a turn (192 is straight up from below).  Bit 8: which way the spray bends from the ray's line.  Bits 14 to 9: how far, 192 + 5 x (0 to 63) angle units, 17 to 45 degrees.
- **`CHOOSE_C`** (1 frame).  Bits 15 to 10 (`six`): the event's **length**: it ends `104 + six - six / 4` frames after the hit, and 32 more for a starburst.  Bits 14 to 10 XOR bits 4 to 0: the **first prism the search tries** (18 to 31 become 4 to 17).  Bits 9 and 8: the spray's reach.  Bits 7 to 5: its spread (6 and 7 become 2 and 3).  Bits 4 and 3: the ray's length.  Bits 2 to 0: the ray's speed.
- **`SEARCH`** (1 frame or more).  Nothing.  One prism a frame is looked at until one is found whose center is at least 64 pixels inside every edge of the picture; the search goes round the flock from the first prism tried.
- **`RUN`** (26 frames, then the length).  Nothing.  The ray approaches for 26 frames (the age runs from -26 to -1), hits at age 0, and the spray, the glows, the flare, the sparks and, for a starburst, the spokes, rings and particles play out, each a table of the age.  When the age reaches the length, the next event's `CHOOSE_A` follows.

So an event takes 3 frames of choosing, the search, 26 of approach, and 104 to 152 after the
hit (136 to 184 for a starburst).

**Where the light is.**  The sequencer does not know where the prisms are.  It names one, the
plane that draws it flags the pixel at its center, and the raster position at that moment is
noted: the light is centered where the struck prism was one frame ago.  With flag 0 set the
center is the script's instead.  The search still runs, and still takes the time it takes.

### Shooting stars

Up to two at once.  In **any** frame, whatever the phase, a star enters if bits 15 to 10 of the
number are all zero, no star entered in the last 8 frames, and one of the two is free.  The low
nine bits are then its path:

| Bit | Meaning |
|:----------|:----------------------------------------------------------------------|
| 8 | fast (32 pixels a frame) or slow (24) |
| 7 | flying leftward |
| 6 | flying upward |
| 5 to 2 | the height at which it enters, in steps of 8 pixels |
| 1 and 0 | how steeply it descends: 1/8, 2/8, 3/8 or 4/8 of a pixel a pixel |

(If the other star is on that same path, bit 7 is turned over.)  With flag 3 a star moves half
as far a frame and lasts twice as long.

### What a script has to mind

- **One number serves both.**  In the three choosing frames the number is the event's choice
  and also the stars' test.  A choice with bits 15 to 10 zero sends a star; a star's number in
  a choosing frame is taken as the choice.  The scripts on the flash keep bits 15 to 10 of
  every choice from being all zero, and put a star's number off by a frame or two when the
  sequencer is choosing.
- **No star: any number with bits 15 to 10 not all zero**, in the frames that choose nothing.
- **The first event after reset cannot be a starburst.**  The fireworks script asks for a spray
  there and leaves its light out.
- **An event's length depends on the search**, which depends on where the prisms are in that
  frame.  The model's `Sequencer` class runs the same steps, so a script generator follows it
  frame by frame and looks at what it is about to decide (`fireworks()`, `tunnel_show()`,
  `pig_show()` are three examples).
- **The freeze pin** stops the sequencer and the frame counter, and with them the script.
  One thing still moves, once.  The player reads the frozen frame's own row in every blanking,
  so from its second showing a frozen frame `f` is drawn with what row `f` names (its flags,
  tilt, turn, bolts, colors and picture) where its first showing had row `f - 1`'s.  The
  light's center, the events and the shooting stars' ages hold.  (`check_rtl.py` of the web model,
  [prismania_websim](https://github.com/kdp1965/prismania_websim), compares frozen frames of four
  programs with the RTL.)

## Tools

All of these are run from the project's top directory with the project's Python
(`numpy` and `Pillow`).

### The flash image

    python model/flash_image.py OUT.bin [OUT.hex]

writes the whole image: MAGIC and the seven programs.  The `.hex` (a byte a line) is what the
benches' flash model reads.  Everything in the image is made by a function of that file, which
is the place to change a show:

| Function | Makes |
|:-----------------------------------|:--------------------------------------------|
| `pyramids()`, `skyline()`, `paris()` | The three pictures, drawn by the code (program 1's pyramids; program 2's city and Paris): 640 x 480 color numbers and a palette |
| `scenes()` | The pictures and sets of colors (the fades) of program 2 |
| `fireworks()` | The script of program 2 |
| `panel_wall()`, `logo_wall()` | The two tunnels' walls and colors.  The logo is the picture `model/sprites/ttlogo.png` |
| `sprites/straighten_logo.py` | Makes that picture from the flat drawing `ttlogo_flat.png`: the long stroke across the logo drawn again so that it is straight on the monitor |
| `tunnel_show()` | The tunnels' script (program 4's is made with `bolts=False`), and with `galaxy=True` the galaxy's |
| `galaxy_fine_wall()`, `galaxy_wall()`, `galaxy_four_arm_wall()`, `galaxy_star_wall()` | The four galaxies' walls (`GALAXY_NAMES` lists the galaxies) |
| `galaxy_colors()`, `galaxy_star_colors()`, `galaxy_memory()`, `galaxy_show()`, `program_galaxy()` | A galaxy's 16 zones of colors, its memory, its script, and program 7's megabyte of four |
| `sprite_sheet()`, `sprite_memory()` | The bodies of programs 5 and 6, from `model/sprites/bodies.txt` and `bodies6.txt` |
| `backdrop_sheet()`, `second_flock_pictures()` | The picture behind program 6's birds, from `model/sprites/backdrop6.png` |
| `pig_show()`, `second_flock_show()` | The scripts of programs 5 and 6 |
| `stream_bytes()`, `memory_bytes()`, `script_bytes()` | A picture, sets of colors and a script as the flash holds them |
| `image()` | The whole image |

Each script function returns the rows and, for every frame, the sequencer's setup, which is
what the model draws with.

### The birds' bodies

![](bodies.png)

`model/sprites/bodies.txt` is the source of program 5's bodies (the picture above) and
`bodies6.txt` of program 6's.  Each is edited by hand: four
bodies of 32 rows of 32 characters, a blank line between them, `#` for a comment line.  `.` is
nothing; `1` to `9` and `a` to `f` are the colors of the table under "Programs 5 and 6: bodies between the wings".

    python model/sprites/bodies_tool.py [--sheet bodies6] COMMAND ...

(`--sheet bodies6` works on program 6's file; without it, on program 5's.)

| Command | What it does |
|:-------------------|:------------------------------------------------------------|
| `check` | Read the file and say what is in it, and how much of each body lies where a neighbor's body square cuts it at times |
| `safe [OUT.png]` | Work out from the model's flock which texels of each body are always shown, and write `safe_area.txt` (a minute; it changes only if the flock does) |
| `palette [OUT.gpl]` | Write the colors as a GIMP palette, each as the screen shows it after the dither (default `model/sprites/bodies.gpl`).  Sixteen entries, an entry's place its color's number; entry 0 is black like entry 5 and imports as color 5.  A picture turned to indexed color with it imports as the same numbers |
| `preview [OUT.png]` | The four bodies side by side, enlarged (default `out/bodies.png`) |
| `export DIR` | Write `body0.png` to `body3.png`, 32 x 32, for a drawing program |
| `import DIR` | Read them back into `bodies.txt` |
| `mirror FROM TO` | Make body `TO` the mirror image of body `FROM` |

**Export** writes each body in the palette's colors, see-through where there is nothing.
**Import** goes by each pixel's color and its alpha, whether the PNG is saved as RGB or as
indexed color: a pixel more than half see-through becomes "nothing here", and any other the
nearest of the fifteen colors.  Black is one of them (color 5), so a picture's background has
to be see-through, not black: a black pixel is painted black.  In GIMP, give the layer an alpha
channel, erase where nothing is to be, and (if wanted) turn the picture to indexed color with
`bodies.gpl` as the palette; its entry 0 is black too, so nothing is pushed toward another
dark color, and both blacks come in as color 5.  A body with no file in the directory is left
as it is, and the file's comment lines are kept.

A row of the wrong length or a character that is not in the legend is reported by body and row.

### The picture behind program 6's birds

`model/sprites/backdrop6.png` is the source: a 640 x 480 PNG, read by `backdrop_sheet()` the
way a body's PNG is imported.  A pixel more than half see-through is "nothing here" (the chip's
sky shows); any other becomes the nearest of the fifteen colors, black among them.  It can be
RGB with an alpha channel or indexed color with `bodies.gpl` as its palette, which is how it is
written.  Edit it in a drawing program, or replace it with any picture of that size; then
`fpga/arty_a7/load_bodies.sh` puts it on the board.

`model/sprites/draw_backdrop6.py OUT.png` drew the one that is there, by arithmetic.  It will
not write over the PNG unless given `--replace`.

Two scripts made the first bodies and are kept for what they show:

| Script | What it did |
|:--------------------------------------------|:-------------------------------------------------|
| `model/sprites/pig_from_photo.py PHOTO OUT.txt [PREVIEW.png]` | Turned a photo of a felt pig into a body.  A photo's colors alone do not part a thing from its background, so where the pig is was read off the picture as ellipses, which belong to that one photo. |
| `model/sprites/draw_bodies.py OUT.txt [PREVIEW.png]` | Put the first four bodies together.  It will not write over `bodies.txt`. |

### Pictures of what the chip shows

`prismania.render()` in `model/prismania.py` returns a frame as the pins' levels (480 x 640 x 3, each
0 to 3), pixel for pixel what the chip puts out:

| Call | Draws |
|:-------------------------------------------|:------------------------------------|
| `prismania.render(frame)` | Program 0 |
| `prismania.render(frame, backdrop=colors)` | A picture behind the flock (`colors` is H x W x 3, six bits a channel) |
| `prismania.render(frame, setup=s, backdrop=b, planes_off=True, light_off=dark)` | A scripted program; `s` is the script function's setup for that frame |
| `prismania.render(frame, setup=s, sprites=memory, light_off=True)` | Program 5; `memory` is its 512 words |
| `prismania.render(frame, setup=s, sprites=memory, light_off=True, backdrop_texels=t)` | Program 6; `t` is its picture as color numbers, H x W, 0 where the sky shows |
| `prismania.tunnel_backdrop(frame, s, before, memory, turn, bolt, fine)` | The tunnel, to pass as the backdrop |

Multiply the levels by 85 for an 8-bit picture.

### On the Arty board

In `fpga/arty_a7/` (see `fpga/README.md` for the board, the build and the frame checker):

| Command | What |
|:------------------------|:----------------------------------------------------------|
| `make flash-image` | `build/flash.bin` and `build/flash.hex` from the model |
| `make expected PROGRAM=n` | Simulate program `n` with a model of the flash: what the board should report |
| `make check PROGRAM=n` | Choose program `n` over the serial port and compare the board's frames with that |
| `make fpga` | Load the bitstream |
| `./load_bodies.sh` | The bodies as they are in `bodies.txt` and `bodies6.txt`, onto the board: builds the image, writes the parts of programs 1, 4, 5, 6 and 7 on the flash that have changed (pictures, walls, bodies and scripts), starts the board again.  No new bitstream: they are data. |

## Checks

In `rtl/`.  Each compares the Verilog with the model, pixel for pixel or frame for frame.

| Command | What it compares |
|:---------------------------|:-----------------------------------------------------|
| `make check` | Every pixel of the picture and of each block, for a dozen frames |
| `make check_seq` | Every output of the sequencer, frame by frame, for 4,200 frames from reset |
| `make check_top` | Whole frames through the top level's pins from reset, and the sync timing on every clock |
| `make check_buttons` | The freeze and starburst pins |
| `make check_tt` | The same through the Tiny Tapeout wrapper's pins, at two clocks a pixel, and the chip's own show again with cycling asked for and no flash to cycle through |
| `make check_flash` | The flash reader alone against a model of the flash, at every read latency |
| `make check_player` | Programs 1 to 7 through the wrapper's pins from the fast clock, with the flash model on them: whole frames against the model, at three read latencies for program 1, each of program 7's four galaxies, program 7 with the starburst button held down (it is not one there), and program 0 alone with the flash there, `ui[7:6]` high and the button held down from reset (it is one there) |
| `make check_cycle` | Cycling (`ui[5]`), with a program's turn cut to 8 frames: four changes of program, each program's frames against the model's from reset, and the sync pulses on every clock across the changes; and a start on program 0, the one change from a program that loads nothing to one that loads |
| `make check_turn` | Cycling with the turn the chip is built with, 1,024 frames, through the first change of program: the directed show's first frame and its last two, then the tunnel's frames 2 and 6, against the model, and the sync pulses on every clock |
| `make check_gates NETLIST=...` | `check_top` and `check_buttons` on a hardened netlist, with plain models of its cells |
| `make check_player_gates NETLIST=...` | `check_player` on a hardened netlist (fewer frames: it is slow) |
| `make check_turn_gates NETLIST=...` | `check_turn` on a hardened netlist: the one gate-level check that reaches the restart the chip gives itself at the end of a turn (a few hours) |

`make tables` regenerates the tables in `src/`, `src/fp_core.v` and the bench top from the model
and from the ports of `src/fp_frame.v`.

The harden recipe is `src/config.json`.  The reason for each setting, and the record of every
run and of the trials behind the settings, are in `docs/hardening_notes.md`.

## How to test

**Without a flash.**  Connect a Tiny VGA Pmod to the output port and a VGA monitor to it,
select the design, leave all inputs low, and give it a 50.35 MHz clock (50.4 MHz also works)
and a reset.  The flock appears at once; the first ray arrives within a second and the first
starburst about six seconds after reset.

**With the flash.**  Add a Tiny Tapeout QSPI Pmod to the bidirectional port, with the image
from `model/flash_image.py` written at address 0 of its flash (8.0 MB).  Set the program on
`ui[4:2]` (or `ui[5]` high to see them all in turn) and reset, with the same 50.35 MHz clock.
The program starts within a few milliseconds.  To change the program, change the pins and
reset again.

**The clock is 50.35 MHz, twice the pixel rate, whatever is played.**  With 25.175 MHz, the
usual clock of a VGA project, the picture comes out at half its rate and a monitor does not
show it.

| Input | Effect |
|:-------------|:-------------------------------------------------------------------|
| `ui[0]` | Freeze the animation while high (the picture stays on screen). |
| `ui[1]` | Make the next hit a starburst. Held high, every hit is one. (Not in program 7.) |
| `ui[4:2]` | The program, 0 to 7, read at reset. |
| `ui[5]` | Cycle: play every program in turn, 17 seconds each, starting with the one on `ui[4:2]`. Read at reset. |
| `ui[7:6]` | Read at reset: which of program 7's four galaxies. 0 four arms, fine; 1 two arms; 2 four arms, coarser and in more colors; 3 two arms thinning into stars. |

With no flash, or a flash without the image, the chip plays its own show whatever the program
pins say (from the clock those pins ask for).

## External hardware

- [Tiny VGA Pmod](https://github.com/mole99/tiny-vga) on the output port.
- For programs 1 to 7: the [Tiny Tapeout QSPI Pmod](https://github.com/mole99/qspi-pmod) on the
  bidirectional port.  Only its flash is used; its two RAMs are held deselected.

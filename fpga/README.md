# Flying Prismania, with the player, on an FPGA

`arty_a7/` puts the chip (the Verilog in `src/`, unchanged) on a Digilent Arty A7-35T
(XC7A35T) with Vivado, with a Tiny VGA Pmod on JB and a QSPI Pmod (flash) on JC.

| | |
|---|---|
| JB | `uo_out`: the Tiny VGA Pmod |
| JC | `uio`: the QSPI Pmod.  The chip drives chip select, clock and the four data lines; the Pmod's two RAM selects are held high |
| SW1, SW3, SW2 | the program (`ui_in[4:2]`), SW1 the high bit: all down 0 the chip's own show; SW2 up 1 a picture; SW3 up 2 the directed show (fireworks over the city, a meteor shower over Paris); SW3 and SW2 up 3 the tunnel; SW1 up 4 the tunnel with the finer wall (the Tiny Tapeout logo); SW1 and SW2 up 5 the winged bodies; SW1 and SW3 up 6 the second flock; all up 7 the galaxy.  Moving any of the three resets the chip, which starts the new program, and takes the choice back from the host |
| BTN2 | cycle (`ui_in[5]`): each press turns cycling through the programs on or off (34 seconds each, starting with the one on the switches) and resets the chip.  Off at power-up |
| SW0, BTN0 | freeze (`ui_in[0]`) |
| BTN1 | starburst (`ui_in[1]`) |
| BTN3 | the galaxy (`ui_in[7:6]` at reset): each press goes to the next of program 7's four galaxies and resets the chip.  Galaxy 0 at power-up |
| RESET | reset |
| USB serial | 115200 baud.  Out: one line per frame from the frame checker.  In: a byte A0h..A7h chooses program 0..7 in place of the switches and resets the chip (until a program switch moves, or RESET); a break holds freeze and starburst at 0.  A byte B0h or B1h turns cycling off or on, and resets the chip.  A byte C0h..C3h chooses galaxy 0..3, and resets the chip |
| LD4 | the clock is locked |
| LD5 | the chip is in reset |
| LD6 | freeze |
| LD7 | toggles every 32 frames (about once a second) |

The chip runs from its fast clock for every program: the board's 100 MHz
through an MMCM, 100 x 9 / 17.875 = 50.3497 MHz, and the chip's own clock gate
passes every other pulse to the picture logic.  (The chip itself tells its
clock's rate from its pins, 25.175 MHz for program 0 alone and 50.35 MHz for
anything else.  The board has one clock, so its chip is built with the
wrapper's `ALWAYS_FAST` parameter set and plays program 0 from 50.35 MHz too.)  On the FPGA the gate is a
clock buffer with an enable (`BUFGCE`, under `FP_XILINX` in
`src/fp_clock_gate.v`), and `prismania_arty.xdc` declares the gated clock as the
fast one divided by two, as `src/prismania.sdc` does for the chip.  The player's
512 x 32 memory becomes half a block RAM.

Build of 2026-12-14 (Vivado 2024.1, XC7A35T-1L): 10,883 LUTs (52%), 1,284
flops, 40 DSP blocks, half a block RAM.  The fast clock's logic (the flash
reader, the memory) has 12 ns to spare.  The picture logic misses by 0.48 ns
at the slow corner, on the path that is the longest in the chip's own show
too: the light engine after its polar converter, on through the compositor
and the dither to the output register (about 56 logic levels in 39.7 ns).
The board runs correctly all the same (below); placement directives move that
path by a nanosecond from build to build, and none tried so far closes it.
`build.tcl`'s last optimization after routing is selectable
(`PRISMANIA_POST_ROUTE`): with `AggressiveExplore` Vivado 2024.1 dies of a
segmentation fault there on some builds.

## The flash

`model/flash_image.py` writes the player's image (8.0 MB: it reaches the end of the Pmod's 16 MB flash, FF7FFFh): each program has
its own megabyte ([docs/info.md](../docs/info.md) has the layout and the
formats).  The board's chip looks for it at `FLASH_BASE`, a parameter
of the chip's top level that is 0 on the real chip and 800000h here, the upper
half of the Pmod's 16 MB flash, so that whatever sits in the lower half is
left alone.

The image is written through another design: the PRISM project's Arty
bitstream has an Ethernet bridge to the same Pmod, and its `prism_eth.py`
erases, programs and verifies.

    make -C fpga/arty_a7 flash-image                               # build/flash.bin
    (load the PRISM bitstream into the Arty)
    python3 prism_eth.py flash write build/flash.bin 800000        # a minute for every 1.7 MB, and as long to verify
    make -C fpga/arty_a7 fpga                                      # back to this design

A change to one program's script alone is one 64 KB block (program 2's is at
A30000h) and takes two seconds.  Program `n`'s memory contents are the block at
`800000h + n x 100000h` and its script the one `30000h` above that.

### The birds' bodies, and the picture behind them

The bodies of programs 5 and 6 are data on the flash, and so is the picture
behind program 6's birds, so changing them needs no new bitstream.  Edit
`model/sprites/bodies.txt` (program 5's) or `bodies6.txt` (program 6's), by hand
or as pictures with `model/sprites/bodies_tool.py`, or the picture
`model/sprites/backdrop6.png` in a drawing program, then:

    fpga/arty_a7/load_bodies.sh

It draws the previews (`out/bodies.png`, `out/bodies6.png`), builds the image,
and if the bodies, the picture or the script of program 5 or 6 differ from what
it last wrote, loads the PRISM bitstream, writes those blocks (from D00000h and
D30000h for program 5, E00000h, E10000h and E30000h for program 6), and loads
this design again.  It does the same for program 1's picture and colors
(`pyramids()` in `model/flash_image.py`: the three blocks from 900000h), for
program 4's wall and script (the logo is the picture `model/sprites/ttlogo.png`,
to edit in a drawing program: the blocks at C00000h and C30000h) and
for program 7's galaxies.  The
board shows nothing for about half a minute.  What it wrote is kept in
`build/on_board_p*.bin`, which is how it knows the next time.  `PRISM` and
`BASE` in the environment say where the PRISM project is and where the image
begins, if not the defaults at the head of the script.

## Building and loading

Vivado runs on another machine (`HOST` in the Makefile, reached with ssh); the
Arty is on this one's USB and is loaded with OpenOCD.

    make -C fpga/arty_a7 lint          # Verilator, no Vivado
    make -C fpga/arty_a7 remote-bit    # copy, synthesize, place, route, fetch build/prismania_arty.bit
    make -C fpga/arty_a7 fpga          # load it into the Arty (volatile: a power cycle clears it)

## Checking the board without looking at the monitor

`frame_check.v` watches the eight video pins inside the FPGA and, for every
frame, counts the lines, times them, and takes a 16-bit CRC of the color at
every clock.  `frame_uart.v` prints that on the USB serial port, one line a
frame:

    FFFF SSSS LLL NNN XXX II     frame number, signature, lines, shortest and longest line
                                 in (fast) clocks, inputs: all hexadecimal

The inputs, from the left: the program (three bits), whether the host chose
it, the galaxy (two bits), then starburst and freeze as the chip gets them
(with an odd galaxy the starburst bit is high: the galaxy's low bit is on that
pin).

The same checker runs in the simulation from the same reset, with a model of
the flash (`rtl/flash_model.v`) holding the same image, so a good board prints
the simulation's lines:

    make -C fpga/arty_a7 expected PROGRAM=2    # simulate 700 frames: build/expected_p2.txt
    make -C fpga/arty_a7 check PROGRAM=2       # choose program 2, listen for 12 seconds and compare
    make -C fpga/arty_a7 check PROGRAM=7 GALAXY=3    # the same for one of program 7's four galaxies
    make -C fpga/arty_a7 check_uart            # the serial reporter alone, in simulation

The check resets the Arty through the serial port (its JP2 jumper ties the
port's DTR line to RESET), sends the program's byte, and holds the port's
transmit line low while it listens: the board takes that as "hands off" and
gives the chip no buttons.  Moving a program switch during a check takes the
choice back from the host; the check says so instead of reporting a failure.

2026-12-14, with the image in a Winbond W25Q128 on the Pmod: programs 0, 1, 2
and 3, about 600 consecutive frames each (10 seconds from reset), every frame
525 lines of 1,600 fast clocks and every signature the simulation's.  That is
the flash reader finding its own read latency, the memory loaded from the
flash, the picture streamed at a nibble a pixel, and the script read every
frame, on the real parts.

2026-12-15, with program 4 (the tunnel with the finer wall) in the chip and on
the flash at C00000h: programs 0, 1, 2, 3 and 4, 700 consecutive frames each,
none differing from the simulation.  That build missed Vivado's timing by
1.33 ns on six paths from the light engine to the color pins (the one before
by 0.48 ns): it is a slow-corner figure, and the board at room temperature
shows every frame right, but it is a poorer draw of the same design, not a
margin to rely on.

2026-12-15, the `sprite-wings` build (program 5 is the bodies between the
prisms' wings, four of 32 x 32 texels in the fixed palette): programs 0, 3, 4
and 5, 700 consecutive frames each (699 for program 4), none differing from
the simulation.  Vivado's timing missed by 0.65 ns at the slow corner on the
same kind of path.  The bodies on the flash were then changed three times
with `load_bodies.sh`, and the board's frames matched the simulation's after
each.

2026-12-16, with programs 6 and 7 and cycling in the chip (10,972 LUTs; Vivado's
timing missed by 0.36 ns) and their megabytes on the flash at E00000h and
F00000h: programs 6 and 7, 700 consecutive frames each, none differing from the
simulation.  Cycling from program 6 (`make check-cycle PROGRAM=6`): 2,705
consecutive frames with the sync timing right in every one, across the change
of program at frame 2,048; program 6's first 700 frames and program 7's frames
1 to 656 after the change, none differing.  (A later program's frame 0 is not
compared: the checker has not been reset with the chip, so that frame is a
whole one to it where the simulation's from reset is a short one.)

2026-12-18, with program 7 the galaxy (11,092 LUTs; Vivado's timing missed by
0.54 ns on six paths) and the galaxy's colors, wall and script on the flash at
F00000h and F30000h, written with `load_bodies.sh`: programs 0, 2, 3, 4, 5, 6
and 7, 700 consecutive frames each (699 for programs 3 and 4), none differing
from the simulation.  Program
7's 700 frames take in a streak the black hole swallows (nothing comes out)
and a starburst.  Cycling from program 6 into the galaxy and from the galaxy
into program 0 (`make check-cycle PROGRAM=6` and `PROGRAM=7`): 2,706
consecutive frames each with the sync timing right in every one; the first
700 frames and the 657 after the change of program, none differing.

2026-12-18, with program 7's four galaxies chosen by `{ui_in[6], ui_in[1]}` at
reset (11,106 LUTs; Vivado's timing missed by 0.74 ns on six paths) and
galaxies 1, 2 and 3 on the flash at F40000h, F80000h and FC0000h beside galaxy
0: program 7 with each of the four galaxies, 700 consecutive frames each (699
for galaxy 0), none differing from the simulation, whose signatures differ
from one galaxy to the next in 699 of the 700 frames.  Programs 0, 3 and 6:
none differing.  Program 0 with the galaxy's low bit held high on the
starburst button's pin from reset: 700 frames, none differing, and the
simulation's frames are the ones it gives without the bit (the pin is a
setting until the next reset).  Cycling with that bit held, from program 6
into the galaxy and from the galaxy into program 0: the sync timing right in
every frame; the first 700 frames and the 660 and 659 after the change of
program, none differing.

2026-12-19, with the flash reader's MAGIC table a case statement in place of
a function (11,106 LUTs and 0.74 ns missed on six paths, as before): program
7 with each of the four galaxies and programs 0, 2, 3, 4, 5 and 6, 700
consecutive frames each (699 for programs 0 and 5), none differing from the
simulation.  Program 0 with the galaxy's low bit held: 699 frames, none
differing.  Cycling with that bit held, from program 6 into the galaxy and
from the galaxy into program 0: the sync timing right in every frame; the
first 700 frames and the 660 and 659 after the change of program, none
differing.  The simulation's frames, made again from the changed sources, are
the ones it gave before the change in all twelve files.

2026-12-19, with the pyramids as program 1's picture (`pyramids()`; its colors
and picture written at 900000h with `load_bodies.sh`): program 1, 700
consecutive frames, none differing from the simulation.

2026-12-19, with program 4's wall a new drawing of the logo
(`model/sprites/ttlogo.png`) and its script without the bolts (written at
C00000h and C30000h with `load_bodies.sh`): program 4, 699 consecutive frames,
none differing from the simulation.  Then with the long stroke across the logo
drawn again so that it is straight on the monitor (`straighten_logo.py`; the
wall written at C00000h): 700 frames, none differing.

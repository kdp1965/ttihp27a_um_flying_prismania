# Flying Prisms (fancy), with the player, on an FPGA

`arty_a7/` puts the chip (the Verilog in `src/`, unchanged) on a Digilent Arty A7-35T
(XC7A35T) with Vivado, with a Tiny VGA Pmod on JB and a QSPI Pmod (flash) on JC.

| | |
|---|---|
| JB | `uo_out`: the Tiny VGA Pmod |
| JC | `uio`: the QSPI Pmod.  The chip drives chip select, clock and the four data lines; the Pmod's two RAM selects are held high |
| SW1, SW3, SW2 | the program (`ui_in[4:2]`).  SW3 and SW2 count 0 to 3: 0 the chip's own show, 1 a picture, 2 the directed show (fireworks over the city, a meteor shower over Paris), 3 the tunnel.  SW1 adds four: with SW3 and SW2 down it is program 4, the tunnel with the finer wall (the Tiny Tapeout logo).  Moving any of the three resets the chip, which starts the new program |
| SW0, BTN0 | freeze (`ui_in[0]`) |
| BTN1 | starburst (`ui_in[1]`) |
| RESET | reset |
| USB serial | 115200 baud.  Out: one line per frame from the frame checker.  In: a byte A0h..A7h chooses program 0..7 in place of the switches and resets the chip (until a program switch moves, or RESET); a break holds freeze and starburst at 0 |
| LD4 | the clock is locked |
| LD5 | the chip is in reset |
| LD6 | freeze |
| LD7 | toggles every 32 frames (about once a second) |

The chip runs in its fast-clock mode (`ui_in[7]` high): the board's 100 MHz
through an MMCM, 100 x 9 / 17.875 = 50.3497 MHz, and the chip's own clock gate
passes every other pulse to the picture logic.  On the FPGA the gate is a
clock buffer with an enable (`BUFGCE`, under `FP_XILINX` in
`src/fp_clock_gate.v`), and `fancy_arty.xdc` declares the gated clock as the
fast one divided by two, as `src/fancy.sdc` does for the chip.  The player's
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
(`FANCY_POST_ROUTE`): with `AggressiveExplore` Vivado 2024.1 dies of a
segmentation fault there on some builds.

## The flash

`model/flash_image.py` writes the player's image (3.4 MB): each program has
its own megabyte.  The board's chip looks for it at `FLASH_BASE`, a parameter
of the chip's top level that is 0 on the real chip and 800000h here, the upper
half of the Pmod's 16 MB flash, so that whatever sits in the lower half is
left alone.

The image is written through another design: the PRISM project's Arty
bitstream has an Ethernet bridge to the same Pmod, and its `prism_eth.py`
erases, programs and verifies.

    make -C fpga/arty_a7 flash-image                               # build/flash.bin
    (load the PRISM bitstream into the Arty)
    python3 prism_eth.py flash write build/flash.bin 800000        # 2 minutes, and 2 to verify
    make -C fpga/arty_a7 fpga                                      # back to this design

A change to one program's script alone is one 64 KB block (program 2's is at
A30000h) and takes two seconds.

## Building and loading

Vivado runs on another machine (`HOST` in the Makefile, reached with ssh); the
Arty is on this one's USB and is loaded with OpenOCD.

    make -C fpga/arty_a7 lint          # Verilator, no Vivado
    make -C fpga/arty_a7 remote-bit    # copy, synthesize, place, route, fetch build/fancy_arty.bit
    make -C fpga/arty_a7 fpga          # load it into the Arty (volatile: a power cycle clears it)

## Checking the board without looking at the monitor

`frame_check.v` watches the eight video pins inside the FPGA and, for every
frame, counts the lines, times them, and takes a 16-bit CRC of the color at
every clock.  `frame_uart.v` prints that on the USB serial port, one line a
frame:

    FFFF SSSS LLL NNN XXX II     frame number, signature, lines, shortest and longest line
                                 in (fast) clocks, inputs: all hexadecimal

The inputs, from the left: the program (three bits), whether the host chose
it, SW3 and SW2, then starburst and freeze as the chip gets them.

The same checker runs in the simulation from the same reset, with a model of
the flash (`rtl/flash_model.v`) holding the same image, so a good board prints
the simulation's lines:

    make -C fpga/arty_a7 expected PROGRAM=2    # simulate 700 frames: build/expected_p2.txt
    make -C fpga/arty_a7 check PROGRAM=2       # choose program 2, listen for 12 seconds and compare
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

# Flying Prisms (fancy) on an FPGA

`arty_a7/` puts the chip (the Verilog in `src/`, unchanged) on a Digilent Arty A7-35T
(XC7A35T) with Vivado, with a Tiny VGA Pmod on JB.

| | |
|---|---|
| JB | `uo_out`: the Tiny VGA Pmod |
| SW0, BTN0 | freeze (`ui_in[0]`) |
| BTN1, SW1 | starburst (`ui_in[1]`) |
| JA | `ui_in`, as on the Tiny Tapeout demo board (pulled down; pins 0 and 1 are ORed with the switches and buttons) |
| RESET | reset |
| USB serial | one line per frame from the frame checker, 115200 baud; a break from the host holds the chip's inputs at 0 |
| LD4 | the pixel clock is locked |
| LD5 | the chip is in reset |
| LD6 | freeze |
| LD7 | toggles every 32 frames (about once a second) |

JC is not used: its pins are inputs with pull-ups.

The pixel clock is the board's 100 MHz through an MMCM: 100 x 9 / 35.75 =
25.1748 MHz.

Build of 2026-12-14 (Vivado 2024.1, XC7A35T-1L): 10,409 LUTs (50%), 892
flops, 40 DSP blocks, no block RAM.  Timing is met with 0.004 ns to spare at
the slow corner, and only with the timing-driven settings in `build.tcl`: the
default settings missed by 2.7 ns, and placement directives differ by a
nanosecond from build to build.  The longest path is the light engine after
its polar converter, on through the compositor and the dither to the output
register (about 53 logic levels).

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
                                 in clocks, inputs: all hexadecimal

The inputs are JA[1:0], SW[1:0], BTN[1:0], then starburst and freeze as the
chip gets them, two bits each from the left.

The same checker runs in the simulation from the same reset, so a good board
prints the simulation's lines:

    make -C fpga/arty_a7 expected      # simulate 1200 frames: build/expected_frames.txt (2 minutes)
    make -C fpga/arty_a7 check         # listen for 12 seconds and compare
    make -C fpga/arty_a7 check_uart    # the serial reporter alone, in simulation

The check resets the Arty through the serial port (its JP2 jumper ties the
port's DTR line to RESET), so the frames start again from 0, and holds the
port's transmit line low while it listens.  The board takes that as "hands
off" and gives the chip no buttons, whatever the switches and JA say: a frozen
or steered animation is not the one the simulation ran.

2026-12-14: 2,400 consecutive frames (40 seconds from reset, `make check SECONDS=40`
after `make expected FRAMES=2400`), every one 525 lines of 800 clocks and every
signature the simulation's.  That run goes through frame 2,048, where the prisms'
loop wraps and the star field has to drift straight on.

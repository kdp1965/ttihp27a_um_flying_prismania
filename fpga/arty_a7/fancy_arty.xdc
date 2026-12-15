## Flying Prisms (fancy) with the player on the Arty A7-35T (fancy_arty.v); pins from Digilent's
## Arty-A7-35-Master.xdc.

## 100 MHz oscillator
set_property -dict { PACKAGE_PIN E3    IOSTANDARD LVCMOS33 } [get_ports { CLK100MHZ }];
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports { CLK100MHZ }];

## RESET button (active low, pulled up on the board)
set_property -dict { PACKAGE_PIN C2    IOSTANDARD LVCMOS33 } [get_ports { ck_rst }];

## Buttons BTN0-BTN3 and switches SW0-SW3 (high when pressed / up)
set_property -dict { PACKAGE_PIN D9    IOSTANDARD LVCMOS33 } [get_ports { btn[0] }];
set_property -dict { PACKAGE_PIN C9    IOSTANDARD LVCMOS33 } [get_ports { btn[1] }];
set_property -dict { PACKAGE_PIN B9    IOSTANDARD LVCMOS33 } [get_ports { btn[2] }];
set_property -dict { PACKAGE_PIN B8    IOSTANDARD LVCMOS33 } [get_ports { btn[3] }];
set_property -dict { PACKAGE_PIN A8    IOSTANDARD LVCMOS33 } [get_ports { sw[0] }];
set_property -dict { PACKAGE_PIN C11   IOSTANDARD LVCMOS33 } [get_ports { sw[1] }];
set_property -dict { PACKAGE_PIN C10   IOSTANDARD LVCMOS33 } [get_ports { sw[2] }];
set_property -dict { PACKAGE_PIN A10   IOSTANDARD LVCMOS33 } [get_ports { sw[3] }];

## LEDs LD4-LD7
set_property -dict { PACKAGE_PIN H5    IOSTANDARD LVCMOS33 } [get_ports { led[0] }];
set_property -dict { PACKAGE_PIN J5    IOSTANDARD LVCMOS33 } [get_ports { led[1] }];
set_property -dict { PACKAGE_PIN T9    IOSTANDARD LVCMOS33 } [get_ports { led[2] }];
set_property -dict { PACKAGE_PIN T10   IOSTANDARD LVCMOS33 } [get_ports { led[3] }];

## Pmod JB: uo_out (the Tiny VGA Pmod: R1 G1 B1 vsync on pins 1-4, R0 G0 B0 hsync on 7-10)
set_property -dict { PACKAGE_PIN E15   IOSTANDARD LVCMOS33 } [get_ports { jb[0] }];
set_property -dict { PACKAGE_PIN E16   IOSTANDARD LVCMOS33 } [get_ports { jb[1] }];
set_property -dict { PACKAGE_PIN D15   IOSTANDARD LVCMOS33 } [get_ports { jb[2] }];
set_property -dict { PACKAGE_PIN C15   IOSTANDARD LVCMOS33 } [get_ports { jb[3] }];
set_property -dict { PACKAGE_PIN J17   IOSTANDARD LVCMOS33 } [get_ports { jb[4] }];
set_property -dict { PACKAGE_PIN J18   IOSTANDARD LVCMOS33 } [get_ports { jb[5] }];
set_property -dict { PACKAGE_PIN K15   IOSTANDARD LVCMOS33 } [get_ports { jb[6] }];
set_property -dict { PACKAGE_PIN J15   IOSTANDARD LVCMOS33 } [get_ports { jb[7] }];

## Pmod JC: uio, the Tiny Tapeout QSPI Pmod (uio0 flash CS, uio1 SD0, uio2 SD1, uio3 SCK, uio4 SD2,
## uio5 SD3, uio6 RAM A CS, uio7 RAM B CS).  Pulled up where a floating pin would select a
## memory or hold the flash (the chip drives nothing in reset).
set_property -dict { PACKAGE_PIN U12   IOSTANDARD LVCMOS33 } [get_ports { jc[0] }];
set_property -dict { PACKAGE_PIN V12   IOSTANDARD LVCMOS33 } [get_ports { jc[1] }];
set_property -dict { PACKAGE_PIN V10   IOSTANDARD LVCMOS33 } [get_ports { jc[2] }];
set_property -dict { PACKAGE_PIN V11   IOSTANDARD LVCMOS33 } [get_ports { jc[3] }];
set_property -dict { PACKAGE_PIN U14   IOSTANDARD LVCMOS33 } [get_ports { jc[4] }];
set_property -dict { PACKAGE_PIN V14   IOSTANDARD LVCMOS33 } [get_ports { jc[5] }];
set_property -dict { PACKAGE_PIN T13   IOSTANDARD LVCMOS33 } [get_ports { jc[6] }];
set_property -dict { PACKAGE_PIN U13   IOSTANDARD LVCMOS33 } [get_ports { jc[7] }];
set_property PULLUP true [get_ports { jc[0] jc[4] jc[5] jc[6] jc[7] }];

## USB serial port (FTDI): uart_rxd_out is the design's transmit, uart_txd_in the host's
set_property -dict { PACKAGE_PIN D10   IOSTANDARD LVCMOS33 } [get_ports { uart_rxd_out }];
set_property -dict { PACKAGE_PIN A9    IOSTANDARD LVCMOS33 } [get_ports { uart_txd_in }];

## The picture's clock: the chip's clock gate (project.v) is a BUFGCE here, passing every other
## pulse of the 50.35 MHz clock.  Told so, the timer checks the picture's paths against 39.72 ns.
create_generated_clock -name pixel_clk -divide_by 2 \
    -source [get_pins board/chip/pixel_gate/gate/I] [get_pins board/chip/pixel_gate/gate/O];

## Everything off chip is asynchronous to the clock, apart from the flash.  The eight video pins
## change on the same clock edge, from flops in the pads' own cells (build.tcl).  The flash's
## pins are left unconstrained: the chip finds the delay of the flash's answers itself.
set_false_path -from [get_ports { ck_rst btn[*] sw[*] jc[*] uart_txd_in }];

# The program chosen over the serial port changes only while the chip is held in reset (the byte
# that sets it also resets the chip), so it is steady whenever the picture logic reads it.
set_false_path -from [get_cells { host_chose_reg host_program_reg[*] }];
set_false_path -to   [get_ports { led[*] jb[*] jc[*] uart_rxd_out }];

## Configuration
set_property CFGBVS VCCO [current_design];
set_property CONFIG_VOLTAGE 3.3 [current_design];

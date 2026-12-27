# SPDX-FileCopyrightText: © 2026 Ken Pettit
# SPDX-License-Identifier: Apache-2.0
#
# The first frame after reset, through the pins: the sync pulses are where 640 x 480 at 60 Hz
# puts them, the pins are black outside the picture, and the picture is the one the Python model
# (model/prismania.py) computes, compared by checksum.
#
# The chip's clock is twice the pixel rate (50.35 MHz; a clock gate inside passes every other
# pulse to the picture's logic), so the pins are looked at on every other clock.
#
# The RTL run looks at the whole frame.  The gate-level run (make GATES=yes, as the gds
# workflow does) looks at the first 48 lines only: Icarus simulates some 300 clocks of the
# 30,000-gate netlist a second, and a frame is 840,000 clocks.  The thorough checks (many
# frames, both buttons, every program, RTL and netlist) are the ones in rtl/, which use Verilator.

import os
import zlib

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge

CLK_NS = 20                                 # two clocks a pixel
GATES = os.environ.get("GATES") == "yes"

# zlib.crc32 of the model's frame 0, one byte (00rrggbb) per pixel, row by row:
#   levels = prismania.render(0); (levels[..., 0] << 4 | levels[..., 1] << 2 | levels[..., 2]).astype(uint8)
TOP_LINES = 48
CRC_TOP_LINES = 0x06787003                  # the first 48 lines
CRC_FRAME = 0xA85A0ED1                      # all 480


@cocotb.test()
async def test_first_frame(dut):
    cocotb.start_soon(Clock(dut.clk, CLK_NS, unit="ns").start())
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1

    # Reset parks the scan in the blanking before the first picture, on line 524.  That line's
    # sync pulse ends at pixel 752, so from its rising edge on the pins follow the raster.
    # The pins change just after a clock the picture's logic gets, so the clocks pair up from
    # here: the pins are looked at in the middle of the first of each pair.
    await RisingEdge(dut.hsync)
    # The QSPI Pmod's pins: the three chip selects and the SPI clock are outputs whatever is
    # played, and the four data lines are outputs only while the flash reader sends.
    oe = int(dut.uio_oe.value)
    assert oe & 0b11001001 == 0b11001001, f"uio_oe is {oe:#010b}: the chip selects and the SPI clock are not all outputs"
    x, y = 752, 524
    last_line = TOP_LINES if GATES else 524
    picture = bytearray()
    bad_hsync = bad_vsync = not_black = 0
    while True:
        await FallingEdge(dut.clk)          # the middle of the pixel's first clock: the pins are steady
        pins = int(dut.uo_out.value)
        hsync, vsync = pins >> 7 & 1, pins >> 3 & 1
        rgb = ((pins & 1) << 5 | (pins >> 4 & 1) << 4 | (pins >> 1 & 1) << 3
               | (pins >> 5 & 1) << 2 | (pins >> 2 & 1) << 1 | (pins >> 6 & 1))
        bad_hsync += hsync != (0 if 656 <= x < 752 else 1)
        bad_vsync += vsync != (0 if 490 <= y < 492 else 1)
        if x < 640 and y < 480:
            picture.append(rgb)
        else:
            not_black += rgb != 0
        x += 1
        if x == 800:
            x, y = 0, (y + 1) % 525
        if (y == last_line and x == 0) if GATES else (y == 524 and x == 752):
            break
        await FallingEdge(dut.clk)          # the pixel's second clock

    lines = len(picture) // 640
    dut._log.info(f"{lines} picture lines seen; clocks with hsync wrong {bad_hsync}, vsync wrong {bad_vsync}, "
                  f"color outside the picture {not_black}")
    assert bad_hsync == 0 and bad_vsync == 0, "the sync pulses are not where 640 x 480 at 60 Hz puts them"
    assert not_black == 0, "the pins are not black outside the picture"
    assert lines >= TOP_LINES
    top = zlib.crc32(bytes(picture[:TOP_LINES * 640]))
    assert top == CRC_TOP_LINES, f"the first {TOP_LINES} lines differ from the model: crc32 {top:#010x}"
    if not GATES:
        assert lines == 480
        whole = zlib.crc32(bytes(picture))
        assert whole == CRC_FRAME, f"the frame differs from the model: crc32 {whole:#010x}"

# The cocotb testbench

One test, `test_first_frame` in [test.py](test.py): the first frame after reset through the
pins. The sync pulses must be where 640 x 480 at 60 Hz puts them, the pins black outside the
picture, and the picture the one the Python model computes (compared by checksum).

```sh
make -B              # RTL: the whole frame
make -B GATES=yes    # a hardened netlist copied to gate_level_netlist.v: the first 48 lines
```

The gate-level run is short on purpose. Icarus Verilog simulates about 300 clocks of the
30,000-gate netlist a second, and one frame is 840,000 clocks (the chip's clock is twice the
pixel rate).

This is the smoke test the GitHub workflows run. The thorough checks are in [`rtl/`](../rtl):
every pixel of many frames against the model, the sequencer over thousands of frames, both
buttons, and the same on a hardened netlist (`make check_gates`), all with Verilator.

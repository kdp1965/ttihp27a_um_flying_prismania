# Timing constraints: the flow's own, plus the picture's clock.
#
# The chip's clock is 50.35 MHz (CLOCK_PERIOD in config.json).  Everything that draws the
# picture runs from a clock gate that passes every other pulse (project.v), and the timing
# tool has to be told so: seen as a plain gate, its output would be the same 50.35 MHz clock
# and every path of the picture, which takes up to about 36 ns, would be checked against
# 19.86 ns.  Declared as a divide-by-two clock, those paths are checked against 39.72 ns, and
# paths between the two clocks against the 19.86 ns that separate their edges.
#
# With ui_in[7] low the chip runs from 25.175 MHz with the gate open; that case needs no
# constraints of its own, since each of its paths has at least the time it has here.
read_sdc $::env(SCRIPTS_DIR)/base.sdc
create_generated_clock -name pixel_clk -source [get_ports $::env(CLOCK_PORT)] -divide_by 2 [get_pins pixel_gate.gate/GCLK]

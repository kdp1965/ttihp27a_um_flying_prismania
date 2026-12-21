# Timing constraints: the flow's own, plus the picture's clock.
#
# The chip's clock is 50.35 MHz (CLOCK_PERIOD in config.json).  Everything that draws the
# picture runs from a clock gate that passes every other pulse (project.v), and the timing
# tool has to be told so: seen as a plain gate, its output would be the same 50.35 MHz clock
# and every path of the picture, which takes up to about 36 ns, would be checked against
# 19.86 ns.  Declared as a divide-by-two clock, those paths are checked against 39.72 ns, and
# paths between the two clocks against the 19.86 ns that separate their edges.
#
# For program 0 alone the chip runs from 25.175 MHz with the gate open; that case needs no
# constraints of its own, since each of its paths has at least the time it has here.
read_sdc $::env(SCRIPTS_DIR)/base.sdc
create_generated_clock -name pixel_clk -source [get_ports $::env(CLOCK_PORT)] -divide_by 2 [get_pins pixel_gate.gate/GCLK]

# The sequencer steps once a frame, and the picture has four clocks to take the step in.
#
# fp_sequencer.v changes its state on one clock of the frame, the one when the raster is at
# pixel 798 of line 524, in the blanking.  The picture's setup is that state through a good
# deal of logic (tables by the event's age, the light's levels), and then through the light
# engine's last stage, the compositor and the dither to the registers of the six color pins
# (fp_top.v's 'rgb').  That is the longest path of the chip, by far.
#
# Those registers take a color that matters only for a pixel of the picture; outside it the
# color is forced to black at the end of the path, whatever comes down it (fp_frame.v's
# 'visible').  The pins are three clocks behind the raster.  So after the step, the registers
# take in turn the pixels 797, 798 and 799 of line 524, all blanked, and on the fourth clock
# the first pixel of the picture.  A path from the sequencer's state to those registers
# therefore has four clocks.  It is given two here.
#
# Only those paths.  The state's other paths (to the polar converter's registers, to the
# sequencer's own) are checked against one clock as before, and so are the two registers of
# the sequencer that can change on any clock (seen_x and seen_y, the starburst button's
# burst_pending).
#
# IF THE STEP IS MOVED (the 'tick' of fp_sequencer.v), OR THE PINS' DELAY BEHIND THE RASTER,
# THIS HAS TO BE WORKED OUT AGAIN.
#
# The hardened netlist is flat and its flops have no names of their own, so the registers are
# found by what they drive: the sequencer's by the nets that carry its registers' names (some
# appear under another name for the same net: 'speed' is found as 'ray_step'), the pins' as
# the start of everything that reaches each pin.  Registers of the sequencer whose net went
# by a name from outside it (the seed, the light's center, the shooting stars' ages and paths)
# are not found and stay checked against one clock.  If the registers cannot be found, nothing
# is relaxed.
set fp_step_names {
    age_now[*] angle[*] bend[*] bend_sign burst candidate[*] first head[*] lfsr[*] period[*] phase[*]
    ray_length_choice[*] ray_step[*] speed[*] reach[*] spread[*] star_gap[*] star_turn target[*]
}
set fp_step_nets {}
foreach fp_name $fp_step_names {
    foreach fp_net [get_nets -quiet top.core.sequencer.$fp_name] {
        lappend fp_step_nets $fp_net
    }
}
set fp_color_registers {}
foreach fp_bit {0 1 2 4 5 6} {
    foreach fp_cell [get_fanin -to [get_ports "uo_out\[$fp_bit\]"] -startpoints_only -only_cells -flat] {
        lappend fp_color_registers $fp_cell
    }
}
if { [llength $fp_step_nets] >= 9 && [llength $fp_color_registers] == 6 } {
    puts "\[INFO] The sequencer's step: [llength $fp_step_nets] register bits have two clocks to the [llength $fp_color_registers] color registers."
    set_multicycle_path -setup 2 -through $fp_step_nets -to $fp_color_registers
    set_multicycle_path -hold 1 -through $fp_step_nets -to $fp_color_registers
} else {
    puts "\[WARNING] The sequencer's step: found [llength $fp_step_nets] register bits and [llength $fp_color_registers] color registers; its paths are checked against one clock."
}

# Flying Prisms (fancy) on the Arty A7-35T: the Vivado non-project flow.
#   vivado -mode batch -source build.tcl -tclargs <part> <synth|bit>
# "synth" stops after synthesis with a utilization report and a timing estimate
# (build/util_synth.rpt, timing_synth.rpt); "bit" goes on to place, route and
# build/fancy_arty.bit.
set part [expr {$argc > 0 ? [lindex $argv 0] : "xc7a35ticsg324-1L"}]
set mode [expr {$argc > 1 ? [lindex $argv 1] : "synth"}]
set here [file dirname [file normalize [info script]]]
set src  [file normalize $here/../../src]
set out  $here/build
file mkdir $out

# The chip's source files, as the shuttle gets them (their tables are headers they include),
# and the board's own files.
read_verilog [glob $src/*.v]
read_verilog [list $here/frame_check.v $here/frame_uart.v $here/fancy_board.v $here/fancy_arty_clk.v $here/fancy_arty.v]
read_xdc $here/fancy_arty.xdc

# Trial knobs (environment): FANCY_SYNTH extra synth_design arguments, FANCY_PLACE / FANCY_ROUTE directives.
proc envor {name fallback} { expr {[info exists ::env($name)] ? $::env($name) : $fallback} }
synth_design -top fancy_arty -part $part -include_dirs $src {*}[envor FANCY_SYNTH "-directive PerformanceOptimized"]
write_checkpoint -force $out/post_synth.dcp
report_utilization -file $out/util_synth.rpt
report_utilization -hierarchical -hierarchical_depth 5 -file $out/util_synth_hier.rpt
report_timing_summary -file $out/timing_synth.rpt
set slack [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
puts "fancy_arty: post-synthesis estimate: worst setup slack $slack ns"
if {$mode eq "synth"} { exit }

# The eight video pins' last flops (fancy_arty.v) into the pads' own cells, so they leave together.
set_property IOB TRUE [get_ports { jb[*] }]

opt_design -directive ExploreWithRemap
# (ExtraTimingOpt met timing by 0.001 ns on the build with the 15-bit frame counter; ExtraNetDelay_high,
# which had met it by 0.015 ns before that change, missed by 1.04 ns.)
place_design -directive [envor FANCY_PLACE ExtraTimingOpt]
phys_opt_design -directive AggressiveExplore
route_design -directive [envor FANCY_ROUTE Explore]
# A last optimization of the routed design.  (FANCY_POST_ROUTE: its directive, or "none" to leave it
# out.  With AggressiveExplore Vivado 2024.1 died of a segmentation fault here on the build that
# added the reset synchronizer; Explore is the default since.)
set post_route [envor FANCY_POST_ROUTE Explore]
if {$post_route ne "none"} { phys_opt_design -directive $post_route }
write_checkpoint -force $out/post_route.dcp
report_timing_summary -file $out/timing.rpt
report_timing -max_paths 10 -nworst 1 -file $out/timing_paths.rpt
report_utilization -file $out/util.rpt
report_utilization -hierarchical -hierarchical_depth 5 -file $out/util_hier.rpt
report_drc -file $out/drc.rpt
write_bitstream -force $out/fancy_arty.bit
set setup [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
set hold  [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -hold]]
puts "fancy_arty: worst setup slack $setup ns, worst hold slack $hold ns, bitstream $out/fancy_arty.bit"

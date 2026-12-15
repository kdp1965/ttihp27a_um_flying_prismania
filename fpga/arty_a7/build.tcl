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
synth_design -top fancy_arty -part $part -include_dirs $src -verilog_define FP_SRAM_MODEL {*}[envor FANCY_SYNTH "-directive PerformanceOptimized"]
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
place_design -directive [envor FANCY_PLACE ExtraNetDelay_high]
phys_opt_design -directive AggressiveExplore
route_design -directive [envor FANCY_ROUTE Explore]
phys_opt_design -directive AggressiveExplore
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

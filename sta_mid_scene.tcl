# The flow's timing report in the middle of place and route (its own sta/corner.tcl, sourced below),
# with one thing mended.
#
# That script ends each report with a plain report_power.  When the place-and-route steps look at
# more than one corner (PNR_CORNERS: the typical and the slow one here), the timing engine holds
# several scenes at once and refuses the command unless it is told which one:
#
#   [STA-0103] -scene keyword required with multi-scene analysis.
#
# and the flow stops there, at the first of these reports, before the clock tree.  (LibreLane
# 3.1.0rc1 as released, which is what Tiny Tapeout's GDS action runs.)  The script has the scene's
# name in corner_name by then; this gives it to report_power when the caller has not.
#
# Used by Project.STAMidPNR (librelane_plugin_prism_pdn.py) in place of OpenROAD.STAMidPNR.
rename report_power fp_flow_report_power

proc report_power { args } {
    if { [lsearch -exact $args -scene] < 0 && [info exists ::corner_name] } {
        lappend args -scene $::corner_name
    }
    fp_flow_report_power {*}$args
}

source $::env(SCRIPTS_DIR)/openroad/sta/corner.tcl

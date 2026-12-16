# Global placement as the flow does it (its own gpl.tcl, sourced below), with one thing more: a cap
# on how tightly the placer's routability mode may pack the block.
#
# That mode makes room where routing is crowded by swelling the cells there, and takes the room from
# everywhere else by raising the density it places to, as far as 99%.  On this block it gets there:
# large parts end up full to the brim, and every cell a later step puts into such a part (a buffer on
# a slow net, a delay cell for hold, a clock buffer) is thrown hundreds of microns away by the
# legalizer, with a long slow wire behind it.  OpenROAD's global_placement takes the cap as
# -routability_max_density; the flow's script has no setting for it.
#
#   PL_ROUTABILITY_MAX_DENSITY_PCT    the cap, in percent (unset: OpenROAD's own 99)
#
# The flow's script calls global_placement once; this wraps that command to add the option, so the
# rest of that script is used as it is.
rename global_placement fp_flow_global_placement

proc global_placement { args } {
    if { [info exists ::env(PL_ROUTABILITY_MAX_DENSITY_PCT)] && [lsearch -exact $args -routability_driven] >= 0 } {
        lappend args -routability_max_density [expr $::env(PL_ROUTABILITY_MAX_DENSITY_PCT) / 100.0]
    }
    fp_flow_global_placement {*}$args
}

source $::env(SCRIPTS_DIR)/openroad/gpl.tcl

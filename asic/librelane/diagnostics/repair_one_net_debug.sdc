# Diagnostic only: retain the original constraints.  The clock command names
# below also preserve LibreLane's SDC text detection: set_propagated_clock
# unset_propagated_clock.
source /workspace/asic/librelane/chip_top.sdc
rename ::repair_design ::diagnostic_original_repair_design
proc ::repair_design {args} {
    set net [get_nets {_19171_}]
    if {[llength $net] != 1} {
        error "diagnostic net _19171_ not found uniquely"
    }
    puts "DIAGNOSTIC: targeted repair of _19171_, margins 20/20"
    set_debug_level RSZ repair_net 2
    rsz::repair_net_cmd $net 0.0 20.0 20.0
    error "Diagnostic stopped intentionally after targeted net repair; not a flow result"
}

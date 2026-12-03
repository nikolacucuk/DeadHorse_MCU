# Diagnostic only: retain the original constraints.  The clock command names
# below also preserve LibreLane's SDC text detection: set_propagated_clock
# unset_propagated_clock.
source /workspace/asic/librelane/chip_top.sdc
rename ::repair_design ::diagnostic_original_repair_design
proc ::repair_design {args} {
    set net [get_nets {_26650_}]
    if {[llength $net] != 1} {
        error "diagnostic net _26650_ not found uniquely"
    }
    puts "DIAGNOSTIC: targeted repair of _26650_, margins 0/0"
    set_debug_level RSZ repair_net 2
    rsz::repair_net_cmd $net 0.0 0.0 0.0
    error "Diagnostic stopped intentionally after targeted net repair; not a flow result"
}

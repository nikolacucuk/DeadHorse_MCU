# Diagnostic only: this does not perform whole-design repair.
# Preserve LibreLane's SDC text detection: set_propagated_clock
# unset_propagated_clock
source /workspace/asic/librelane/chip_top.sdc
rename ::repair_design ::diagnostic_original_repair_design
proc ::repair_design {args} {
    set net [get_nets {_10946_}]
    if {[llength $net] != 1} {
        error "diagnostic net _10946_ not found uniquely"
    }
    puts "DIAGNOSTIC: repair only _10946_ with original 20/20 margins"
    set_debug_level RSZ repair_net 2
    rsz::repair_net_cmd $net 0.0 20.0 20.0
    puts "DIAGNOSTIC: whole-design repair intentionally not executed"
}

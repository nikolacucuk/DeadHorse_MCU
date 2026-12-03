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
    puts "DIAGNOSTIC: exclude dlyb_1 during repair of _10946_ only"
    set_dont_use {gf180mcu_fd_sc_mcu7t5v0__dlyb_1}
    set_debug_level RSZ repair_net 2
    rsz::repair_net_cmd $net 0.0 20.0 20.0
    unset_dont_use {gf180mcu_fd_sc_mcu7t5v0__dlyb_1}
    puts "DIAGNOSTIC: whole-design repair intentionally not executed"
}

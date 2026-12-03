# Stage-local recovery. Preserve the source constraints; the clock command
# names also preserve LibreLane's SDC text detection: set_propagated_clock
# unset_propagated_clock.
source /workspace/asic/librelane/chip_top.sdc
rename ::repair_design ::original_repair_design
proc ::repair_design {args} {
    set net [get_nets {_19171_}]
    if {[llength $net] != 1} {
        error "recovery net _19171_ not found uniquely"
    }
    puts "RECOVERY: pre-repair _19171_ with slew/cap margins 0/20"
    rsz::repair_net_cmd $net 0.0 0.0 20.0
    puts "RECOVERY: run original whole-design repair with unchanged arguments"
    set_debug_level RSZ repair_net 1
    return [::original_repair_design {*}$args]
}

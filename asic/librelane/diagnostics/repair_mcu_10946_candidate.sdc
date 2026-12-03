# Checkpoint-specific experiment; not a generally portable synthesis fix.
# Preserve LibreLane's SDC text detection: set_propagated_clock
# unset_propagated_clock
source /workspace/asic/librelane/chip_top.sdc
rename ::repair_design ::candidate_original_repair_design
proc ::repair_design {args} {
    set block [ord::get_db_block]
    set critical [$block findNet _10946_]
    if {$critical eq "NULL"} {
        error "candidate anchor _10946_ missing"
    }
    set pins {}
    foreach iterm [$critical getITerms] {
        lappend pins "[[$iterm getInst] getName]/[[$iterm getMTerm] getName]"
    }
    if {[llength $pins] != 2 || [lsearch -exact $pins _34574_/ZN] < 0 ||
        [lsearch -exact $pins _34585_/I0] < 0} {
        error "candidate anchor _10946_ changed: $pins"
    }
    set runaway [get_nets {_19171_}]
    if {[llength $runaway] != 1} {
        error "OOM-prebuffer anchor _19171_ missing or ambiguous"
    }
    puts "CANDIDATE: pre-repair OOM anchor _19171_ with slew/cap margins 0/20"
    rsz::repair_net_cmd $runaway 0.0 0.0 20.0
    puts "CANDIDATE: pre-repair _10946_ excluding GF180 delay masters"
    set_dont_use {gf180mcu_fd_sc_mcu7t5v0__dly*}
    set_debug_level RSZ repair_net 2
    rsz::repair_net_cmd [get_nets {_10946_}] 0.0 20.0 20.0
    unset_dont_use {gf180mcu_fd_sc_mcu7t5v0__dly*}
    puts "CANDIDATE: restore delay masters and run original full repair"
    set_debug_level RSZ repair_net 1
    return [::candidate_original_repair_design {*}$args]
}

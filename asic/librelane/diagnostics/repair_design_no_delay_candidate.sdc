# Checkpoint experiment; not yet a production configuration.
# Preserve LibreLane's SDC text detection: set_propagated_clock
# unset_propagated_clock
source /workspace/asic/librelane/chip_top.sdc
rename ::repair_design ::candidate_original_repair_design
proc ::repair_design {args} {
    set runaway [get_nets {_19171_}]
    if {[llength $runaway] != 1} {
        error "OOM-prebuffer anchor _19171_ missing or ambiguous"
    }
    puts "CANDIDATE: pre-repair OOM anchor _19171_ with slew/cap margins 0/20"
    rsz::repair_net_cmd $runaway 0.0 0.0 20.0
    puts "CANDIDATE: exclude GF180 delay masters during design repair only"
    set_dont_use {gf180mcu_fd_sc_mcu7t5v0__dly*}
    set_debug_level RSZ repair_net 1
    set rc [catch {::candidate_original_repair_design {*}$args} result options]
    unset_dont_use {gf180mcu_fd_sc_mcu7t5v0__dly*}
    puts "CANDIDATE: restored delay masters for subsequent stages"
    return -options $options $result
}

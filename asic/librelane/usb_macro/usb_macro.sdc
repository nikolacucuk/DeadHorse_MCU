# Native Usb hard-macro constraints (shared by every application profile).
#
# The including profile file must set ::usb_macro_app_profile and
# ::usb_macro_app_period_ns before sourcing this file. Budgets below are
# block-pin allocations derived from the actual parent contract; they guide
# implementation only. Parent STA with the characterized macro view is the
# interface check of record.
#
#   board/clock pad --(parent)--> macro pin --(macro CTS)--> flops
#
# Parent references, all from RUN_2026-11-24_16-46-27_FULL_GDS
# 73-openroad-stapostpnr and asic/librelane/chip_top.sdc:
#   USB external I/O budget: IO_DELAY_CONSTRAINT 20% x 20.833333 = 4.166667 ns
#   clock pad inputs[8] (in_c) PAD->Y:   SS 3.065..3.388  TT 1.597..1.765  FF 0.965..1.066
#   D+/D- pad bi_24t PAD->Y:            SS 2.474..2.820  TT 1.291..1.427  FF 0.719..0.903
#   pull-up pad bi_24t A->PAD (SS max):  5.783 (only corner present in reports)
# Allocated parent interconnect (to be verified in parent STA, assumes the
# macro is placed toward the north-west where the USB/clock pads sit):
#   1.0 ns data route each way, 1.0 ns clock route/buffering to usbClock pin.
# Envelopes pair pad delays from the SAME corner and take the worst result,
# so each per-corner analysis is at least as strict as its true value.

current_design $::env(DESIGN_NAME)
set_units -time ns

foreach required {usb_macro_app_profile usb_macro_app_period_ns} {
    if {![info exists ::$required]} {
        error "usb_macro.sdc must be sourced from a profile file defining ::$required"
    }
}

# ---- Clocks (ideal at macro pins; propagated after CTS) -------------------
set usb_period 20.833333
set aon_period 30517.578125
set app_period $::usb_macro_app_period_ns
puts "\[INFO] Usb macro profile $::usb_macro_app_profile: app ${app_period} ns, usb ${usb_period} ns, aon ${aon_period} ns"

create_clock -name usb -period $usb_period [get_ports usbClock]
create_clock -name app -period $app_period [get_ports appClock]
create_clock -name aon -period $aon_period [get_ports aonClock]

# Parent must deliver a buffered clock edge to each macro clock pin.
set_input_transition 0.5 [get_ports {usbClock appClock aonClock}]

# ---- USB pad-facing pins (usb clock) ----------------------------------------
set usb_ext 4.166667
set parent_data_route 1.0
set parent_clock_route 1.0
# dpRx/dnRx land directly on first-stage synchronizer flops (phy_rx dp_q/dn_q,
# UsbResume CdcSync_2). The parent still times them against usb_ext_48m;
# keep that relationship rather than cutting it.
#   max: ext + max(padY_max - clkY_min) + data route   (TT -0.170, SS -0.245, FF -0.062)
#   min: 0 + min(padY_min - clkY_max) - clock route    (TT -0.474, SS -0.914, FF -0.347)
set usb_in_max [expr {$usb_ext + (0.903 - 0.965) + $parent_data_route}]
set usb_in_min [expr {(2.474 - 3.388) - $parent_clock_route}]
set usb_rx [get_ports {dpRx dnRx}]
set_input_delay -max $usb_in_max -clock usb $usb_rx
set_input_delay -min $usb_in_min -clock usb $usb_rx

# dpTx/dnTx/txEnable/pullupEnable drive pads 33..35 (txEnable gates OE).
#   max: ext + SS(pad A->PAD 5.783 + clock pad 3.388) + data + clock routes
#   min: ext - SS clock pad max - clock route (pad delay omitted: conservative)
set usb_out_max [expr {$usb_ext + 5.783 + 3.388 + $parent_data_route + $parent_clock_route}]
set usb_out_min [expr {$usb_ext - 3.388 - $parent_clock_route}]
set usb_tx [get_ports {dpTx dnTx txEnable pullupEnable}]
set_output_delay -max $usb_out_max -clock usb $usb_tx
set_output_delay -min $usb_out_min -clock usb $usb_tx

# Multicycle: dpTx/dnTx/txEnable/pullupEnable have two kinds of launch registers.
#  * Bit-rate data: phy_tx tx_state_q/data_q/nrzi_q and phy_rx dp_pu_q are enabled by
#    clk_gate_i = UsbBitEnable.enable, a free-running mod-4 pulse (BIT_SAMPLES=4: 12 Mb/s
#    on a 48 MHz clock), so their Q pins change at most once per 4 usb periods.
#  * Control events: the ResetRelease/enable-synchronizer flops that feed the UsbPadSafety
#    gate change only at reset release or software enable/disable, and VBUS is timed
#    separately below. Nothing samples these outputs synchronously; the contract is only
#    that they settle within the 4-cycle (83 ns) window, far inside any USB requirement
#    (bit time 83 ns, attach/detach in ms).
# Output delays, pad arcs, corners and clock periods are unchanged. Hold stays at the
# launch edge (-hold N-1). A change to the bit-enable cadence invalidates this exception.
# Both the reset-event assumption and the 4-cycle window are design contracts that parent
# STA repeats on the same endpoints (chip_top.sdc).
set_multicycle_path 4 -setup -to $usb_tx
set_multicycle_path 3 -hold -to $usb_tx

# ---- Native bus and interrupt (application clock) --------------------------
# Every bus output and irq is registered (BusRegAdapter_17, UsbRegisters);
# inputs reach the adapter flops through address decode only. The parent
# fabric/gateway path is deeper and crosses the die, so it receives 60% of
# the period on both sides; the macro keeps 40%. 0.5 ns covers skew between
# parent and macro clock networks for hold.
set app_share 0.6
set app_skew 0.5
set app_in [get_ports {bus_req bus_bits_*}]
set app_out [get_ports {bus_gnt bus_rvalid bus_rdata* bus_err irq}]
set_input_delay -max [expr {$app_period * $app_share}] -clock app $app_in
set_input_delay -min [expr {-$app_skew}] -clock app $app_in
set_output_delay -max [expr {$app_period * $app_share}] -clock app $app_out
set_output_delay -min [expr {-$app_skew}] -clock app $app_out

# ---- Always-on outputs ------------------------------------------------------
# wake and usbClockRequest are CdcSync outputs registered in the aon domain.
set aon_out [get_ports {wake usbClockRequest}]
set_output_delay -max [expr {$aon_period * $app_share}] -clock aon $aon_out
set_output_delay -min [expr {-$app_skew}] -clock aon $aon_out

# ---- Asynchronous inputs ----------------------------------------------------
# appReset_n/usbReset_n reach only ResetRelease appUp_r/usbUp_r (via
# commonReset) and aonReset_n only aonUp_r: two-flop reset synchronizers with
# asynchronous assertion. VBUS is the parent's asynchronous board input; it
# also gates release_0 and UsbPadSafety. The parent cuts the same inputs.
# Internal recovery/removal from synchronized resets remains timed.
set_false_path -from [get_ports {appReset_n usbReset_n aonReset_n}]
# VBUS is asynchronous at the reset synchronizers (cut there), but it is also a
# combinational safety gate into txEnable/pullupEnable (UsbPadSafety). Keep that arc
# timed and visible in the abstract: VBUS loss must disable the pad drivers and the
# pull-up within one USB clock period of reaching the macro pin.
set_false_path -from [get_ports vbus] -to [all_registers -async_pins]
set_max_delay $usb_period -from [get_ports vbus] -to [get_ports {txEnable pullupEnable}]

# ---- Clock-domain crossings -------------------------------------------------
# No blanket asynchronous clock group: it would hide FIFO Gray-pointer skew
# and data-path delay. Every crossing (CdcFifo_5/7 Gray pointers and data,
# CdcSync single-bit/toggle synchronizers) is bounded datapath-only to one
# USB period, the fastest clock on either side. Hold across unrelated clocks
# is meaningless and is cut.
set cdc_bound $usb_period
foreach from {app usb aon} {
    foreach to {app usb aon} {
        if {$from eq $to} { continue }
        set_max_delay -ignore_clock_latency -from [get_clocks $from] -to [get_clocks $to] $cdc_bound
        set_false_path -hold -from [get_clocks $from] -to [get_clocks $to]
    }
}

# ---- Electrical and environment (same values as the parent) ----------------
set_driving_cell -lib_cell gf180mcu_fd_sc_mcu7t5v0__inv_1 -pin ZN \
    [get_ports {bus_req bus_bits_* dpRx dnRx vbus appReset_n usbReset_n aonReset_n}]
set_load [expr {$::env(OUTPUT_CAP_LOAD) / 1000.0}] [all_outputs]
set_max_fanout $::env(MAX_FANOUT_CONSTRAINT) [current_design]
if {[info exists ::env(MAX_TRANSITION_CONSTRAINT)]} {
    set_max_transition $::env(MAX_TRANSITION_CONSTRAINT) [current_design]
}
if {[info exists ::env(MAX_CAPACITANCE_CONSTRAINT)]} {
    set_max_capacitance $::env(MAX_CAPACITANCE_CONSTRAINT) [current_design]
}
set_clock_uncertainty $::env(CLOCK_UNCERTAINTY_CONSTRAINT) [all_clocks]
set_clock_transition $::env(CLOCK_TRANSITION_CONSTRAINT) [all_clocks]
set_timing_derate -early [expr {1 - $::env(TIME_DERATING_CONSTRAINT) / 100.0}]
set_timing_derate -late [expr {1 + $::env(TIME_DERATING_CONSTRAINT) / 100.0}]

if {[info exists ::env(OPENLANE_SDC_IDEAL_CLOCKS)] && $::env(OPENLANE_SDC_IDEAL_CLOCKS)} {
    unset_propagated_clock [all_clocks]
} else {
    set_propagated_clock [all_clocks]
}

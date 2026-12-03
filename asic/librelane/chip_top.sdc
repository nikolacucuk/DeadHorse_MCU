current_design $::env(DESIGN_NAME)
set_units -time ns

set clock_port __VIRTUAL_CLK__
if { [info exists ::env(CLOCK_PORT)] } {
    set port_count [llength $::env(CLOCK_PORT)]

    if { $port_count == "0" } {
        puts "\[WARNING] No CLOCK_PORT found. A dummy clock will be used."
    } elseif { $port_count != "1" } {
        puts "\[WARNING] Multi-clock files are not currently supported by the base SDC file. Only the first clock will be constrained."
    }

    if { $port_count > "0" } {
        set ::clock_port [lindex $::env(CLOCK_PORT) 0]
    }
}

if { $::env(CLOCK_PORT) == $::env(CLOCK_NET) } {
    set port_args [get_ports $clock_port]
} else {
    # This should actually use CLOCK_PIN?
    set port_args [get_pins [lindex $::env(CLOCK_NET) 0]]
}

puts "\[INFO] Using clock $clock_port…"
create_clock {*}$port_args -name $clock_port -period $::env(CLOCK_PERIOD)

# External clocks are independent. These are provisional profile constraints,
# not CDC/RDC, pad electrical, or timing sign-off.
#   clk_PAD       -> main CPU/fabric diagnostic, 2 MHz (native timebase still 8 MHz)
#   input_PAD[7]  -> AON/recovery target, 32.768 kHz
#   input_PAD[8]  -> USB engine, 48 MHz
# Keep this pin mapping synchronized with soc_pad_adapter.sv and pad_map.md.
set usb_clock_period_ns 20.833333
set usb_clock_port [get_ports {input_PAD[8]}]
set aon_clock_port [get_ports {input_PAD[7]}]
if {[llength $usb_clock_port] > 0} {
    create_clock -name usb_ext_48m -period $usb_clock_period_ns $usb_clock_port
}
if {[llength $aon_clock_port] > 0} {
    create_clock -name aon_ext_32k -period 30517.578125 $aon_clock_port
}
set_clock_groups -asynchronous \
    -group [get_clocks $clock_port] \
    -group [get_clocks usb_ext_48m] \
    -group [get_clocks aon_ext_32k]

set input_delay_value [expr $::env(CLOCK_PERIOD) * $::env(IO_DELAY_CONSTRAINT) / 100]
set output_delay_value [expr $::env(CLOCK_PERIOD) * $::env(IO_DELAY_CONSTRAINT) / 100]
set usb_input_delay_value [expr $usb_clock_period_ns * $::env(IO_DELAY_CONSTRAINT) / 100]
set usb_output_delay_value [expr $usb_clock_period_ns * $::env(IO_DELAY_CONSTRAINT) / 100]
puts "\[INFO] Setting output delay to: $output_delay_value"
puts "\[INFO] Setting input delay to: $input_delay_value"

set_max_fanout $::env(MAX_FANOUT_CONSTRAINT) [current_design]
if { [info exists ::env(MAX_TRANSITION_CONSTRAINT)] } {
    set_max_transition $::env(MAX_TRANSITION_CONSTRAINT) [current_design]
}
if { [info exists ::env(MAX_CAPACITANCE_CONSTRAINT)] } {
    set_max_capacitance $::env(MAX_CAPACITANCE_CONSTRAINT) [current_design]
}

set clocks [get_clocks $clock_port]

# Provisional main-domain output and synchronous SPI input constraints.
# QSPI DQ appears in both directions because the native host releases lanes
# for reads. A TX-only timing collection would miss the external return path.
# These generic budgets still need the actual board/flash timing reviewed.
set system_io_output_ports [get_ports {
    bidir_PAD[0] bidir_PAD[1] bidir_PAD[2] bidir_PAD[3]
    bidir_PAD[4] bidir_PAD[5] bidir_PAD[6]
    bidir_PAD[10] bidir_PAD[11] bidir_PAD[12] bidir_PAD[13]
    bidir_PAD[14] bidir_PAD[15] bidir_PAD[16] bidir_PAD[17]
    bidir_PAD[18] bidir_PAD[19] bidir_PAD[20] bidir_PAD[21]
    bidir_PAD[22] bidir_PAD[23] bidir_PAD[24] bidir_PAD[25]
    bidir_PAD[26] bidir_PAD[27] bidir_PAD[28] bidir_PAD[29]
    bidir_PAD[30] bidir_PAD[31] bidir_PAD[32]
}]
set spi_miso_port [get_ports {input_PAD[3]}]
set qspi_data_ports [get_ports {
    bidir_PAD[10] bidir_PAD[11] bidir_PAD[12] bidir_PAD[13]
}]
set_output_delay $output_delay_value -clock $clocks $system_io_output_ports
set_input_delay -min 0 -clock $clocks $spi_miso_port
set_input_delay -max $input_delay_value -clock $clocks $spi_miso_port
set_input_delay -min 0 -clock $clocks $qspi_data_ports
set_input_delay -max $input_delay_value -clock $clocks $qspi_data_ports

# USB D+/D- and external pull-up control belong to the independent 48-MHz
# clock domain, not the system-clock pad collection above.
set usb_io_ports [get_ports {
    bidir_PAD[33] bidir_PAD[34] bidir_PAD[35]
}]
set usb_clocks [get_clocks usb_ext_48m]
set_input_delay -min 0 -clock $usb_clocks $usb_io_ports
set_input_delay -max $usb_input_delay_value -clock $usb_clocks $usb_io_ports
set_output_delay $usb_output_delay_value -clock $usb_clocks $usb_io_ports

# D+/D-/pull-up pad outputs are launched either by registers enabled by UsbBitEnable
# (one pulse per four 48-MHz periods: phy_tx tx_state/data/nrzi, phy_rx dp_pu) or by the
# reset-release/enable flops of the UsbPadSafety gate, which change only at reset release
# or software enable/disable. Nothing samples these pads synchronously, so the contract is a
# four-period (83 ns) settling window. Same exception, justification and invalidation
# condition as asic/librelane/usb_macro/usb_macro.sdc; pad arcs, I/O budget and corners
# are unchanged. The A->PAD / OE->PAD arcs are timed because soc_pad_adapter drives IE
# low while transmitting.
set_multicycle_path 4 -setup -to $usb_io_ports
set_multicycle_path 3 -hold -to $usb_io_ports

# txEnable also drives the D+/D- pad receiver enables (IE = ~txEnable) and the adapter's TX
# loopback mux select, and dpTx/dnTx feed that mux. While the SIE transmits the mux masks the
# pad receivers, and the loopback levels are consumed only for SE0 (bus-reset) qualification
# of >= 32 consecutive samples, so the receive path (mux -> dpRx/dnRx first-stage
# synchronizers, which also carries the hold-repair delay cells of the external PAD -> Y path)
# has no cycle-level deadline: it is not consumed before rx_en re-arms (at most one bit time
# after txEnable falls, long before the host's >= 2-bit-time response). Every path launched
# through the txEnable and TX-data nets therefore gets the same four-period window as the pad
# outputs; the external PAD -> Y input paths do not pass through these nets and are unaffected.
set usb_txen_nets [get_nets {bidir_CORE2PAD_OE[33] bidir_CORE2PAD_OE[34] bidir_CORE2PAD[33] bidir_CORE2PAD[34]}]
set_multicycle_path 4 -setup -through $usb_txen_nets
set_multicycle_path 3 -hold -through $usb_txen_nets
# These are genuine asynchronous board inputs. Do not impose system-clock
# input delays on the USB clock itself or on first-stage synchronizer inputs.
# Cutting these external paths avoids a fictitious synchronous relationship;
# it does not waive synchronizer, reset recovery/removal or board-interface
# review. SRAM wrappers also contain half-cycle staging paths that must be
# checked against real macro setup/hold in a separately authorized flow.
set async_board_inputs [get_ports {
    rst_n_PAD
    input_PAD[0] input_PAD[1] input_PAD[2] input_PAD[4]
    input_PAD[5]
    input_PAD[9] input_PAD[10] input_PAD[11]
    bidir_PAD[7] bidir_PAD[8] bidir_PAD[9]
    bidir_PAD[26] bidir_PAD[27] bidir_PAD[28] bidir_PAD[29]
    bidir_PAD[30] bidir_PAD[31] bidir_PAD[32] bidir_PAD[36] bidir_PAD[37]
}]
set_false_path -from $async_board_inputs

# VBUS (input_PAD[6]) is asynchronous at the Usb reset synchronizer (cut there) but is
# also a combinational safety gate into the D+/D-/pull-up pad enables (UsbPadSafety).
# Keep that path timed: VBUS loss must reach those pads within one USB clock period.
set usb_vbus_port [get_ports {input_PAD[6]}]
set_false_path -from $usb_vbus_port -to [all_registers -async_pins]
set_max_delay $usb_clock_period_ns -from $usb_vbus_port -to $usb_io_ports

# Output load
set cap_load [expr $::env(OUTPUT_CAP_LOAD) / 1000.0]
puts "\[INFO] Setting load to: $cap_load"
set_load $cap_load [all_outputs]

puts "\[INFO] Setting clock uncertainty to: $::env(CLOCK_UNCERTAINTY_CONSTRAINT)"
set_clock_uncertainty $::env(CLOCK_UNCERTAINTY_CONSTRAINT) [all_clocks]

puts "\[INFO] Setting clock transition to: $::env(CLOCK_TRANSITION_CONSTRAINT)"
set_clock_transition $::env(CLOCK_TRANSITION_CONSTRAINT) [all_clocks]

puts "\[INFO] Setting timing derate to: $::env(TIME_DERATING_CONSTRAINT)%"
set_timing_derate -early [expr 1-[expr $::env(TIME_DERATING_CONSTRAINT) / 100]]
set_timing_derate -late [expr 1+[expr $::env(TIME_DERATING_CONSTRAINT) / 100]]

if { [info exists ::env(OPENLANE_SDC_IDEAL_CLOCKS)] && $::env(OPENLANE_SDC_IDEAL_CLOCKS) } {
    unset_propagated_clock [all_clocks]
} else {
    set_propagated_clock [all_clocks]
}


# PnR-only constraints: chip_top.sdc plus extra hold margin at the OCD SRAM
# clock pins. Sign-off keeps chip_top.sdc unchanged (SIGNOFF_SDC_FILE).
#
# RUN_USB_PARENT_FULL_2026-11-28_C: after post-CTS repair the estimated hold
# slack of flop -> SRAM D/A/WEN paths was +0.81 ns, but routed RCX sign-off
# gave -0.31 ns (TT) / -0.40 ns (FF) on 188 SRAM input endpoints, because the
# placement/GRT wire estimate overstates these data paths by ~1.1 ns. A global
# 1.5 ns GRT_RESIZER_HOLD_SLACK_MARGIN hit 15625 endpoints, 21824 buffers and
# 86% utilization, so the over-constraint is limited to SRAM capture pins.
source [file join [file dirname [info script]] chip_top.sdc]

set sram_hold_uncertainty 1.6
set sram_clk_pins {}
foreach sram [get_cells -hierarchical -filter "ref_name =~ gf180mcu_ocd_ip_sram__*"] {
    foreach pin [get_pins -of_objects $sram -filter "direction == input"] {
        if {[get_property $pin lib_pin_name] eq "CLK"} {
            lappend sram_clk_pins $pin
        }
    }
}
if {[llength $sram_clk_pins] > 0} {
    puts "\[INFO] PnR-only SRAM CLK hold uncertainty $sram_hold_uncertainty ns on [llength $sram_clk_pins] pins"
    set_clock_uncertainty -hold $sram_hold_uncertainty $sram_clk_pins
}

# DIAGNOSTIC application profile only: 2-MHz (500 ns) main clock used by the
# current chip_top physical diagnostic. Native timers/emission remain
# calibrated for 8 MHz; results under this profile are not functional closure.
set ::usb_macro_app_profile diagnostic_500ns
set ::usb_macro_app_period_ns 500.0
source [file join [file dirname [file normalize [info script]]] usb_macro.sdc]

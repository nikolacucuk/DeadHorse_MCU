# Functional application profile: 8-MHz main/system clock (125 ns), the
# native timebase in asic/docs/pad_map.md and asic/README.md.
set ::usb_macro_app_profile functional_8mhz
set ::usb_macro_app_period_ns 125.0
source [file join [file dirname [file normalize [info script]]] usb_macro.sdc]

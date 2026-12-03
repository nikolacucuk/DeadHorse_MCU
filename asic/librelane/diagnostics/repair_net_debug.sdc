# Diagnostic only: retain the original constraints and log each repaired net.
# The referenced file also contains set_propagated_clock / unset_propagated_clock.
source /workspace/asic/librelane/chip_top.sdc
set_debug_level RSZ repair_net 1

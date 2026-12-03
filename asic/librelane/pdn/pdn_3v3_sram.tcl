# Dedicated macro PDN grids for thirty-six GF180 OCD 1024x8 SRAM lanes.
# The instance paths must match macros_3v3.yaml and the flattened RTL names;
# each grid is attached to one macro and uses its POWER/GROUND pins.
# This script describes the intended straps, not completed IR-drop or
# electrical sign-off.
#
# The loop mirrors the logical bank/byte-lane organization:
#   u_memory.u_imem x bank0..3 x lane0..3 -> 16-KiB instruction memory
#   u_memory.u_dmem x bank0..3 x lane0..3 -> 16-KiB data memory
#   u_retained.u_retained x lane0..3      -> unchanged 3-KiB retained bank
# One grid per instance keeps a bank/lane omission visible when comparing
# against macros_3v3.yaml. Never substitute the former two-macro hierarchy.

set core_sram_instances [list]
set platform i_chip_core.u_soc.u_ibex_platform.u_platform
foreach bank {
    u_memory.u_imem.bank0 u_memory.u_imem.bank1 u_memory.u_imem.bank2 u_memory.u_imem.bank3
    u_memory.u_dmem.bank0 u_memory.u_dmem.bank1 u_memory.u_dmem.bank2 u_memory.u_dmem.bank3
    u_retained.u_retained
} {
    foreach lane {lane0 lane1 lane2 lane3} {
        lappend core_sram_instances ${platform}.${bank}.${lane}
    }
}

set core_sram_index 0
foreach core_sram_instance $core_sram_instances {
    set core_sram_grid "core_sram_${core_sram_index}"

    define_pdn_grid \
        -macro \
        -instances $core_sram_instance \
        -name $core_sram_grid \
        -starts_with POWER \
        -halo "$::env(PDN_HORIZONTAL_HALO) $::env(PDN_VERTICAL_HALO)"

    add_pdn_connect \
        -grid $core_sram_grid \
        -layers "$::env(PDN_VERTICAL_LAYER) $::env(PDN_HORIZONTAL_LAYER)"

    add_pdn_connect \
        -grid $core_sram_grid \
        -layers "$::env(PDN_VERTICAL_LAYER) Metal3"

    # Edge straps connect to the macro's POWER/GROUND pins. These pitches are
    # a placement/start configuration and still require physical-flow review.
    add_pdn_stripe \
        -grid $core_sram_grid \
        -layer Metal4 \
        -width 1.36 \
        -offset 0.68 \
        -spacing 0.28 \
        -pitch 298.30 \
        -starts_with POWER \
        -number_of_straps 2

    add_pdn_stripe \
        -grid $core_sram_grid \
        -layer Metal4 \
        -width 4.00 \
        -offset 50.80 \
        -spacing 0.28 \
        -pitch 48.86 \
        -starts_with GROUND \
        -number_of_straps 5

    incr core_sram_index
}

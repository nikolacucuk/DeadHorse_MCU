# Paths are workspace-root relative. -F resolves each generated manifest's
# contents relative to its own directory; neither generated hierarchy is copied.
-F hw/ip/deadhorse_mcu/build/asic/asic/filelist.f
-F hw/ip/deadhorse_mcu/build/asic/lower-update/filelist.f
hw/ip/deadhorse_mcu/build/asic/boot_rom.sv
asic/cocotb/chip_core_sim_cells.sv
asic/src/soc_pad_adapter.sv
hw/soc/src/soc_sram_bank.sv
hw/soc/src/soc_sram_array.sv
hw/soc/src/soc_split_sram.sv
hw/soc/src/soc_retained_sram.sv
hw/soc/src/soc_native_platform.sv
hw/soc/src/soc_ibex_interconnect.sv
hw/soc/src/soc_boot_control.sv
hw/soc/src/soc_exec_update.sv
hw/soc/src/soc_staged_validator.sv
hw/soc/src/soc_update_control.sv
hw/soc/src/soc_ibex_platform.sv
hw/soc/src/soc_top.sv

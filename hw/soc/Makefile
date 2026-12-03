# Deadhorse integer MCU structural checks. No target performs synthesis/PnR.
# Why the targets are layered:
#   source-check -> source presence, not freshness
#   fingerprint  -> byte identity of a conservative input superset
#   lint[-chip]  -> elaboration, not executed traffic
#   sim-*        -> focused functional obligations with real native services
#   sim-all      -> those obligations, then an explicit open-acceptance gate
# Keep the final gate nonzero while the authenticated native USB sampling
# witness is absent; the pad peer cannot replace that internal obligation.
PYTHON ?= python3
PDK ?= gf180mcuD
PDK_ROOT ?= asic/gf180mcu/$(PDK)
export PDK_ROOT
PDK_SRAM := $(PDK_ROOT)/libs.ref/gf180mcu_ocd_ip_sram/verilog/gf180mcu_ocd_ip_sram__sram1024x8m8wm1.v
PDK_IO := $(PDK_ROOT)/libs.ref/gf180mcu_fd_io/verilog/gf180mcu_fd_io__blackbox_pp.v
BUILD := hw/soc/test/sim_build_split

.PHONY: help source-check fingerprint lint lint-chip sim sim-focused sim-structural sim-ibex-flash sim-production-boot sim-update sim-pads-partial sim-all
help:
	@echo "source-check: resolve in-place emitted manifests (not freshness)"
	@echo "fingerprint: hash a conservative source/fixture/config superset"
	@echo "lint: elaborate native SoC with PDK SRAM simulation model"
	@echo "lint-chip: additionally elaborate unchanged physical pad top"
	@echo "sim-focused: split SRAM, boot-control, update sequencer and staged validator tests"
	@echo "sim-structural: real-top lite bootstrap and QSPI handoff"
	@echo "sim-ibex-flash: intermediate platform serial-flash and trap tests; requires packed fixture"
	@echo "sim-production-boot: real soc_top boot and core/main/AON reset cases"
	@echo "sim-update: real-top arm, UART DMA, validation, reset and stalled abort"
	@echo "sim-pads-partial: real-chip digital traffic and timer compare/capture"
	@echo "sim-all: focused tests, then BLOCKED until integrated acceptance exists"

source-check:
	@$(PYTHON) -c "from pathlib import Path; root = Path('../..').resolve(); fl = root / 'hw/soc/src/soc_top.f'; lines = [] if not fl.is_file() else [s.strip() for s in fl.read_text().splitlines() if s.strip() and not s.lstrip().startswith('#')]; missing = [] if fl.is_file() else [str(fl)]; missing += [s for s in lines if not (root / (s[3:] if s.startswith('-F ') else s)).is_file()]; manifests = [root / s[3:] for s in lines if s.startswith('-F ') and (root / s[3:]).is_file()]; missing += [str(m.parent / e.strip()) for m in manifests for e in m.read_text().splitlines() if e.strip() and not e.lstrip().startswith('#') and not (m.parent / e.strip()).is_file()]; print(('BLOCKED: missing sources: ' + ', '.join(missing)) if missing else 'PRESENT (not compiled or freshness-checked).'); raise SystemExit(2 if missing else 0)"
	@$(PYTHON) -c "from pathlib import Path; root = Path('../..').resolve(); missing = [p for p in ('$(PDK_SRAM)', '$(PDK_IO)') if not (root / p).is_file()]; print('BLOCKED: missing PDK models: ' + ', '.join(missing) if missing else 'PDK models present (not qualified).'); raise SystemExit(2 if missing else 0)"

fingerprint: source-check
	@$(PYTHON) source_fingerprint.py

lint: source-check
	cd ../.. && verilator --lint-only --timing --top-module soc_top -Wno-fatal -Wno-TIMESCALEMOD -f hw/soc/src/soc_top.f $(PDK_SRAM)

lint-chip: source-check
	cd ../.. && verilator --lint-only --timing -Wno-fatal -Wno-TIMESCALEMOD --top-module chip_top +define+USE_POWER_PINS +incdir+asic/src -f hw/soc/src/soc_top.f $(PDK_SRAM) asic/src/chip_core.sv asic/src/chip_top.sv $(PDK_IO) asic/ip/gf180mcu_ws_ip__qrcode_id/vh/gf180mcu_ws_ip__qrcode_id.v asic/ip/gf180mcu_ws_ip__shuttle_id/vh/gf180mcu_ws_ip__shuttle_id.v asic/ip/gf180mcu_ws_ip__project_id/vh/gf180mcu_ws_ip__project_id.v asic/ip/gf180mcu_ws_ip__marker/vh/gf180mcu_ws_ip__marker.v asic/ip/gf180mcu_ws_ip__logo/vh/gf180mcu_ws_ip__logo.v

sim sim-focused: source-check
	cd ../.. && mkdir -p $(BUILD) && iverilog -g2012 -s tb_soc_split_sram -o $(BUILD)/pdk_split.vvp hw/soc/src/soc_sram_bank.sv hw/soc/src/soc_sram_array.sv hw/soc/src/soc_split_sram.sv hw/soc/test/tb_soc_split_sram.sv $(PDK_SRAM) && vvp $(BUILD)/pdk_split.vvp
	cd ../.. && iverilog -g2012 -s tb_soc_boot_control -o $(BUILD)/boot_ctrl.vvp hw/soc/src/soc_boot_control.sv hw/soc/test/tb_soc_boot_control.sv && vvp $(BUILD)/boot_ctrl.vvp
	cd ../.. && iverilog -g2012 -s tb_soc_exec_update -o $(BUILD)/exec_update.vvp hw/soc/src/soc_exec_update.sv hw/soc/test/tb_soc_exec_update.sv && vvp $(BUILD)/exec_update.vvp
	cd ../.. && iverilog -g2012 -s tb_soc_update_control -o $(BUILD)/update_control.vvp hw/soc/src/soc_exec_update.sv hw/soc/src/soc_staged_validator.sv hw/soc/src/soc_update_control.sv hw/soc/test/tb_soc_update_control.sv && vvp $(BUILD)/update_control.vvp
	cd ../.. && iverilog -g2012 -s tb_soc_staged_validator -o $(BUILD)/staged_validator.vvp hw/soc/src/soc_staged_validator.sv hw/soc/test/tb_soc_staged_validator.sv && vvp $(BUILD)/staged_validator.vvp
	cd ../.. && iverilog -g2012 -s tb_soc_validator_sram -o $(BUILD)/validator_sram.vvp hw/soc/src/soc_sram_bank.sv hw/soc/src/soc_sram_array.sv hw/soc/src/soc_split_sram.sv hw/soc/src/soc_staged_validator.sv hw/soc/test/tb_soc_validator_sram.sv $(PDK_SRAM) && vvp $(BUILD)/validator_sram.vvp

sim-structural: source-check
	cd ../.. && verilator --binary --timing -j 4 -Wno-fatal -Wno-TIMESCALEMOD --top-module tb_soc_structural_boot --Mdir $(BUILD)/obj_structural -o Vstructural -f hw/soc/src/soc_top.f $(PDK_SRAM) hw/soc/test/tb_soc_structural_boot.sv && $(BUILD)/obj_structural/Vstructural +BOOT=hw/ip/deadhorse_mcu/build/asic/lite_boot.vmem +WORDS=$$($(PYTHON) -c 'from pathlib import Path; print(Path("hw/ip/deadhorse_mcu/build/asic/lite_boot.bin").stat().st_size//4)')

sim-ibex-flash: source-check
	cd ../.. && test -f hw/ip/deadhorse_mcu/build/asic/integer-link/image.bin && verilator --binary --timing -j 4 -Wno-fatal -Wno-TIMESCALEMOD --top-module tb_soc_ibex_flash_boot --Mdir $(BUILD)/obj_flash_boot -o Vflash_boot -f hw/soc/src/soc_top.f $(PDK_SRAM) hw/soc/test/tb_soc_ibex_flash_boot.sv && for args in "" "+SLOT=1 +CORRUPT_A" "+SLOT=2 +CORRUPT_A" "+SLOT=1 +OVERSIZE_A" "+ALL_BAD" "+TRAP" "+REHANDOFF"; do $(BUILD)/obj_flash_boot/Vflash_boot +IMAGE=hw/ip/deadhorse_mcu/build/asic/integer-link/image.bin +MAX_CYCLES=500000 $$args || exit $$?; done

sim-production-boot: source-check
	cd ../.. && test -f hw/ip/deadhorse_mcu/build/asic/integer-link/image.bin && verilator --binary --timing -j 4 -Wno-fatal -Wno-TIMESCALEMOD --top-module tb_soc_production_boot --Mdir $(BUILD)/obj_production_boot -o Vproduction_boot -f hw/soc/src/soc_top.f $(PDK_SRAM) hw/soc/test/tb_soc_production_boot.sv && for args in "" "+MIDFLIGHT" "+CORE_RESTART" "+CORE_MIDFLIGHT" "+AON_RESTART"; do $(BUILD)/obj_production_boot/Vproduction_boot +IMAGE=hw/ip/deadhorse_mcu/build/asic/integer-link/image.bin $$args || exit $$?; done

sim-update: source-check
	cd ../.. && test -f hw/ip/deadhorse_mcu/build/asic/update-fixture/image.bin && verilator --binary --timing -j 4 -Wno-fatal -Wno-TIMESCALEMOD --top-module tb_soc_production_boot --Mdir $(BUILD)/obj_production_boot -o Vproduction_boot -f hw/soc/src/soc_top.f $(PDK_SRAM) hw/soc/test/tb_soc_production_boot.sv && for args in "" "+CORRUPT" "+UPDATE_RESET" "+UPDATE_SERVICE_RESET" "+UPDATE_WARM_RESET" "+ABORT_STALL"; do $(BUILD)/obj_production_boot/Vproduction_boot +UPDATE +IMAGE=hw/ip/deadhorse_mcu/build/asic/update-fixture/image.bin $$args || exit $$?; done

sim-pads-partial: source-check
	cd ../.. && test -f hw/ip/deadhorse_mcu/build/asic/pad-fixture/image.bin && verilator --binary --timing -j 4 -Wno-fatal -Wno-TIMESCALEMOD --top-module tb_chip_native_pads --Mdir $(BUILD)/obj_chip_pads -o Vchip_pads -f hw/soc/src/soc_top.f $(PDK_SRAM) asic/src/chip_core.sv hw/soc/test/usb_pad_peer.sv hw/soc/test/tb_chip_native_pads.sv && $(BUILD)/obj_chip_pads/Vchip_pads +IMAGE=hw/ip/deadhorse_mcu/build/asic/pad-fixture/image.bin
# A passing set of directed digital tests does not close the missing native
# sampling witness, the broader acceptance matrix or physical qualification.
sim-all: sim-focused sim-structural sim-ibex-flash sim-production-boot sim-update sim-pads-partial
	@echo "BLOCKED: native USB sampling witness and complete acceptance remain unqualified."
	@false

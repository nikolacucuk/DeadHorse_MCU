MAKEFILE_DIR := $(shell dirname $(realpath $(firstword $(MAKEFILE_LIST))))
export PYTHONPATH := $(MAKEFILE_DIR)/plugins$(if $(PYTHONPATH),:$(PYTHONPATH),)

LIBRELANE_RUNS_DIR = $(MAKEFILE_DIR)/librelane/runs
LIBRELANE_FINAL_DIR = $(MAKEFILE_DIR)/final
RUN_TAG ?=
STAGE_CATALOG ?=
ATTEMPT_LEDGER ?=
EXPORT_DIRECTORY ?=
KEEP_RUN ?= 0
# Stopped investigations: KEEP_RUN=1; stop owned parents/children before export.
# Include cancelled attempts and run-control diagnostics; do not promote final.
FRESH_RUN_TAG := $(if $(strip $(RUN_TAG)),$(RUN_TAG),$(shell date +RUN_%Y-%m-%d_%H-%M-%S))
LIBRELANE_RUN_SELECTOR = --run-tag "$(RUN_TAG)"
TOP = chip_top

PDK_ROOT ?= $(MAKEFILE_DIR)/gf180mcu
PDK ?= gf180mcuD
# wafer.space project template 1.6.1 / precheck 1.8.1 PDK.
PDK_COMMIT ?= 2fdf40d5736413bb321c31418462aefc17b919b8

# Available SCL libraries:
# gf180mcu_as_sc_mcu7t3v3
# gf180mcu_fd_sc_mcu7t5v0
# gf180mcu_fd_sc_mcu9t5v0
# gf180mcu_ocd_sc_rt12t3v3
# gf180mcu_osu_sc_gp9t3v3 (broken)
# gf180mcu_osu_sc_gp12t3v3 (broken)

ifeq ($(SCL),default)
    SCL = gf180mcu_fd_sc_mcu7t5v0
endif
SCL ?= gf180mcu_fd_sc_mcu7t5v0

# Available PAD libraries:
# gf180mcu_fd_io
# gf180mcu_ocd_io

ifeq ($(PAD),default)
    PAD = gf180mcu_fd_io
endif
PAD ?= gf180mcu_fd_io

ifeq ($(SRAM),default)
    SRAM = gf180mcu_ocd_ip_sram
endif
SRAM ?= gf180mcu_ocd_ip_sram

# The primary Ibex uses 3.3 V OCD 1024x8 macros: 16 for the 16-KiB IMEM and
# 16 for the 16-KiB DMEM (32 KiB), plus 4 for the unchanged retained SRAM.
# Other SRAM families are not wired here.
ifneq ($(SRAM),gf180mcu_ocd_ip_sram)
    $(error This integration requires SRAM=gf180mcu_ocd_ip_sram)
endif
MACROS = 3v3

# The 1x1 slot fixes the active 12/40/2 signal-pad counts and edge placement.
AVAILABLE_SLOTS = 1x1 0p5x1 1x0p5 0p5x0p5
DEFAULT_SLOT = 1x1

# Slot can be any of AVAILABLE_SLOTS
SLOT ?= $(DEFAULT_SLOT)

ifeq ($(SLOT),default)
    SLOT = $(DEFAULT_SLOT)
endif

ifeq ($(filter $(SLOT),$(AVAILABLE_SLOTS)),)
    $(error $(SLOT) does not exist in AVAILABLE_SLOTS: $(AVAILABLE_SLOTS))
endif

SLOT_DEFINE = SLOT_$(shell echo $(SLOT) | tr '[:lower:]' '[:upper:]')
SRAM_DEFINE = SRAM_$(SRAM)

LIBRELANE_OPTS = --pdk ${PDK} --pdk-root ${PDK_ROOT} --manual-pdk --scl ${SCL} --pad ${PAD}
# -j controls the executor, not OpenROAD or concurrent STA corners.
# Installed dev3 parses dictionary overrides as flat key/value lists.
JOBS ?= 4
OPENROAD_THREADS ?= $(JOBS)
STA_THREADS ?= 1
DRC_THREADS ?= 1
DRC_WORKERS ?= 1
$(foreach setting,JOBS OPENROAD_THREADS STA_THREADS DRC_THREADS DRC_WORKERS,$(if $(shell printf '%s\n' '$($(setting))' | grep -E '^[1-9][0-9]*$$'),,$(error $(setting) must be a positive integer)))
LIBRELANE_OPTS += -j $(JOBS) -c 'OPENROAD_THREADS=$(OPENROAD_THREADS)' -c 'STA_THREADS=$(STA_THREADS)'
LIBRELANE_OPTS += -c 'KLAYOUT_DRC_THREADS=$(DRC_THREADS)' -c 'KLAYOUT_DENSITY_THREADS=$(DRC_THREADS)'
LIBRELANE_OPTS += -c 'KLAYOUT_DRC_DEFINES=decks all,-antenna,-density variant $(PDK) workers $(DRC_WORKERS) threads $(DRC_THREADS)'
LIBRELANE_OPTS += -c 'KLAYOUT_DENSITY_DEFINES=decks density variant $(PDK) workers $(DRC_WORKERS) threads $(DRC_THREADS)'
LIBRELANE_OPTS += -c 'KLAYOUT_ANTENNA_DEFINES=decks antenna variant $(PDK) workers $(DRC_WORKERS) threads $(DRC_THREADS)'
LIBRELANE_CONFIGS = librelane/slots/slot_${SLOT}.yaml librelane/macros/macros_${MACROS}.yaml librelane/config.yaml

.DEFAULT_GOAL := help

help: ## Show this help message
	@echo 'Usage: make [target]'
	@echo ''
	@echo 'Available targets:'
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-20s %s\n", $$1, $$2}'
	@echo ''
	@echo 'Recovery: passing synthesis -> floorplan/placement/routing first; RTL changes need approval.'
	@echo 'Stop: terminate owned flow/EDA descendants in both lanes, then export ALL collateral with KEEP_RUN=1.'
	@echo 'Diagnostics: full-flow resume may autosave native RUN_TAG/final; isolate steps and fingerprint final views.'
.PHONY: help

all: librelane ## Build the project (runs LibreLane)
.PHONY: all

# These gates deliberately consume the same local SoC entrypoint rather than
# reviving the old processor-only source list. Presence is weaker than compile:
#   source-check -> manifest entries exist
#   compile      -> SoC + unchanged physical pad top elaborate
# Neither launches synthesis or establishes physical macro/pad timing.
source-check: ## Check the local SoC source closure; not compilation or simulation
	$(MAKE) -C "$(MAKEFILE_DIR)/../hw/soc" source-check
.PHONY: source-check

compile: ## Compile/lint and elaborate the local SoC without synthesis/PnR
	$(MAKE) -C "$(MAKEFILE_DIR)/../hw/soc" lint lint-chip
.PHONY: compile

$(PDK_ROOT)/ciel/gf180mcu/versions/$(PDK_COMMIT)/$(PDK):
	ciel enable $(PDK_COMMIT) --pdk-root $(PDK_ROOT) --pdk $(PDK) --include-libraries all

clone-pdk: $(PDK_ROOT)/ciel/gf180mcu/versions/$(PDK_COMMIT)/$(PDK) ## Clone the gf180mcu PDK
.PHONY: clone-pdk

# Keep make -n non-mutating and avoid rewriting unchanged generated defines.
defines:
	@echo "Writing src/generated_defines.svh"
	@python3 -c 'from pathlib import Path; import sys; p=Path("src/generated_defines.svh"); data=("\n".join(["// Generated by the defines target; do not edit by hand", "// SLOT_* selects pad counts and placement; SRAM_* selects the PDK memory view", "`define "+sys.argv[1], "`define "+sys.argv[2]])+"\n").encode(); p.write_bytes(data) if not p.exists() or p.read_bytes()!=data else None' "${SLOT_DEFINE}" "${SRAM_DEFINE}"
.PHONY: defines

librelane-new-run:
	@printf '%s\n' "$(FRESH_RUN_TAG)" | grep -Eq '^RUN_[A-Za-z0-9_.-]+$$' || { echo "Invalid RUN_TAG"; exit 2; }
	@test ! -e "$(LIBRELANE_RUNS_DIR)/$(FRESH_RUN_TAG)" || { echo "Run already exists; use librelane-resume or a new RUN_TAG"; exit 2; }
	@printf 'LibreLane RUN_TAG=%s\n' "$(FRESH_RUN_TAG)"
.PHONY: librelane-new-run

LIBRELANE_NEW_RUN = --run-tag "$(FRESH_RUN_TAG)"

# Missing native outputs must fail visibly before a synthesis result is used.
# This prerequisite is a presence guard, not a generation/freshness receipt or
# permission to run a physical flow during documentation/integration work.
librelane-synth: source-check librelane-new-run clone-pdk defines ## Run synthesis/netlist checks only; no PnR or final export
	cd "$(MAKEFILE_DIR)" && SRAM_DEFINE=${SRAM_DEFINE} librelane ${LIBRELANE_CONFIGS} ${LIBRELANE_OPTS} $(LIBRELANE_NEW_RUN) --to Checker.NetlistAssignStatements
.PHONY: librelane-synth

librelane-timing: librelane-new-run clone-pdk defines ## Run synthesis and production-PDK pre-PnR STA; no placement or final export
	cd "$(MAKEFILE_DIR)" && SRAM_DEFINE=${SRAM_DEFINE} librelane ${LIBRELANE_CONFIGS} ${LIBRELANE_OPTS} $(LIBRELANE_NEW_RUN) --to OpenROAD.STAPrePNR
.PHONY: librelane-timing

librelane-export-command: ## Print grouped Windows export command; stopped investigations use KEEP_RUN=1
	@test -n "$(RUN_TAG)" || { echo "Set RUN_TAG=<run>"; exit 2; }
	@test -d "$(LIBRELANE_RUNS_DIR)/$(RUN_TAG)" || { echo "Unknown RUN_TAG=$(RUN_TAG) in $(LIBRELANE_RUNS_DIR)"; exit 2; }
	@test -n "$(STAGE_CATALOG)" || { echo "Set STAGE_CATALOG=<configured-flow-stage-catalog.csv>"; exit 2; }
	@test -n "$(ATTEMPT_LEDGER)" || { echo "Set ATTEMPT_LEDGER=<run-attempt-audit.csv>"; exit 2; }
	@test -f "$(STAGE_CATALOG)" || { echo "Missing stage catalog: $(STAGE_CATALOG)"; exit 2; }
	@test -f "$(ATTEMPT_LEDGER)" || { echo "Missing attempt ledger: $(ATTEMPT_LEDGER)"; exit 2; }
	@printf '%s\n' '.\tools\dev\wafer_shell.ps1 -Performance -ExportRun $(RUN_TAG) -StageCatalogPath .\asic\$(subst /,\,$(STAGE_CATALOG)) -AttemptLedgerPath .\asic\$(subst /,\,$(ATTEMPT_LEDGER)) -GroupExistingArchive$(if $(filter 1 yes true,$(KEEP_RUN)), -KeepRun,)$(if $(EXPORT_DIRECTORY), -ExportDirectory .\$(subst /,\,$(EXPORT_DIRECTORY)),)'
.PHONY: librelane-export-command

librelane-export-attempt-command: ## Print host command for one exited attempt, including failed/cancelled retries
	@test -n "$(RUN_TAG)" || { echo "Set RUN_TAG=<run>"; exit 2; }
	@test -n "$(STAGE_CATALOG)" || { echo "Set STAGE_CATALOG=<configured-flow-stage-catalog.csv>"; exit 2; }
	@test -n "$(ATTEMPT_LEDGER)" || { echo "Set ATTEMPT_LEDGER=<run-attempt-audit.csv>"; exit 2; }
	@test -f "$(STAGE_CATALOG)" || { echo "Missing stage catalog: $(STAGE_CATALOG)"; exit 2; }
	@test -f "$(ATTEMPT_LEDGER)" || { echo "Missing attempt ledger: $(ATTEMPT_LEDGER)"; exit 2; }
	@test -n "$(STEP_ID)" || { echo "Set STEP_ID=<exact-configured-step-id>"; exit 2; }
	@test -n "$(ATTEMPT_DIR)" || { echo "Set ATTEMPT_DIR=<raw-numbered-attempt-directory>"; exit 2; }
	@test -n "$(ATTEMPT_STATUS)" || { echo "Set ATTEMPT_STATUS=<observed-status>"; exit 2; }
	@test -n "$(ATTEMPT_RUNTIME)" || { echo "Set ATTEMPT_RUNTIME=<runtime-or-unknown>"; exit 2; }
	@printf '%s\n' '.\tools\dev\wafer_shell.ps1 -Performance -ExportRun $(RUN_TAG) -StageCatalogPath .\asic\$(subst /,\,$(STAGE_CATALOG)) -AttemptLedgerPath .\asic\$(subst /,\,$(ATTEMPT_LEDGER)) -ExportAttempt $(ATTEMPT_DIR) -StageId "$(STEP_ID)" -AttemptStatus $(ATTEMPT_STATUS) -AttemptRuntime $(ATTEMPT_RUNTIME) -KeepRun$(if $(EXPORT_DIRECTORY), -ExportDirectory .\$(subst /,\,$(EXPORT_DIRECTORY)),)'
.PHONY: librelane-export-attempt-command

# Full-flow resume can also autosave native RUN_TAG/final. An alternate
# LIBRELANE_FINAL_DIR does not make this a read-only/isolated experiment.
librelane-resume: ## Resume explicit RUN_TAG=<run> from FROM=<step> (optional TO and INITIAL_STATE)
	@test -n "$(FROM)" || { echo "Set FROM=<step-id> to resume a saved LibreLane run"; exit 2; }
	@test -n "$(RUN_TAG)" || { echo "Set RUN_TAG=<run> to resume in place"; exit 2; }
	@test -d "$(LIBRELANE_RUNS_DIR)/$(RUN_TAG)" || { echo "Unknown RUN_TAG=$(RUN_TAG) in $(LIBRELANE_RUNS_DIR)"; exit 2; }
	@test ! -f "$(LIBRELANE_RUNS_DIR)/$(RUN_TAG)/archive-index.json" || { echo "This grouped archive is not a native resume directory"; exit 2; }
	cd "$(MAKEFILE_DIR)" && SRAM_DEFINE=${SRAM_DEFINE} librelane ${LIBRELANE_CONFIGS} ${LIBRELANE_OPTS} ${LIBRELANE_RUN_SELECTOR} --from "$(FROM)" $(if $(TO),--to "$(TO)",) $(if $(INITIAL_STATE),--with-initial-state "$(INITIAL_STATE)",) --save-views-to $(LIBRELANE_FINAL_DIR)
.PHONY: librelane-resume

librelane: librelane-new-run clone-pdk defines ## Run LibreLane flow (synthesis, PnR, verification)
	cd "$(MAKEFILE_DIR)" && SRAM_DEFINE=${SRAM_DEFINE} librelane ${LIBRELANE_CONFIGS} ${LIBRELANE_OPTS} $(LIBRELANE_NEW_RUN) --save-views-to $(LIBRELANE_FINAL_DIR)
.PHONY: librelane

librelane-condensed: librelane-new-run clone-pdk defines ## Run LibreLane flow (synthesis, PnR, verification)
	cd "$(MAKEFILE_DIR)" && SRAM_DEFINE=${SRAM_DEFINE} librelane --condensed ${LIBRELANE_CONFIGS} ${LIBRELANE_OPTS} $(LIBRELANE_NEW_RUN) --save-views-to $(LIBRELANE_FINAL_DIR)
.PHONY: librelane-condensed

librelane-nodrc: librelane-new-run clone-pdk defines ## Run LibreLane flow without DRC checks
	cd "$(MAKEFILE_DIR)" && SRAM_DEFINE=${SRAM_DEFINE} librelane ${LIBRELANE_CONFIGS} ${LIBRELANE_OPTS} $(LIBRELANE_NEW_RUN) --save-views-to $(LIBRELANE_FINAL_DIR) --skip KLayout.Antenna --skip KLayout.DRC --skip Magic.DRC
.PHONY: librelane-nodrc

librelane-klayoutdrc: librelane-new-run clone-pdk defines ## Run LibreLane flow without magic DRC checks
	cd "$(MAKEFILE_DIR)" && SRAM_DEFINE=${SRAM_DEFINE} librelane ${LIBRELANE_CONFIGS} ${LIBRELANE_OPTS} $(LIBRELANE_NEW_RUN) --save-views-to $(LIBRELANE_FINAL_DIR) --skip Magic.DRC
.PHONY: librelane-klayoutdrc

librelane-magicdrc: librelane-new-run clone-pdk defines ## Run LibreLane flow without KLayout DRC checks
	cd "$(MAKEFILE_DIR)" && SRAM_DEFINE=${SRAM_DEFINE} librelane ${LIBRELANE_CONFIGS} ${LIBRELANE_OPTS} $(LIBRELANE_NEW_RUN) --save-views-to $(LIBRELANE_FINAL_DIR) --skip KLayout.DRC
.PHONY: librelane-magicdrc

# ---------------------------------------------------------------------------
# Independent native Usb hard macro (does not touch chip_top runs or finals).
# USB_MACRO_PROFILE selects the application-clock profile:
#   functional = 8-MHz / 125-ns native timebase (closure of record)
#   diagnostic = 500-ns main clock of the current chip_top diagnostic only
# RUN_TAG is mandatory and must start with RUN_USB_MACRO_. Runs share the
# native-volume runs directory; views are saved per run to final/usb_macro/.
USB_MACRO_PROFILE ?= functional
USB_MACRO_DIR = $(MAKEFILE_DIR)/librelane/usb_macro
USB_MACRO_CONFIGS = librelane/usb_macro/config.yaml librelane/usb_macro/profile_$(USB_MACRO_PROFILE).yaml
USB_MACRO_FINAL_DIR = $(LIBRELANE_FINAL_DIR)/usb_macro/$(RUN_TAG)
USB_MACRO_RUN_CONTROL = $(MAKEFILE_DIR)/librelane/run-control/$(RUN_TAG)
USB_MACRO_LIBRELANE = cd "$(MAKEFILE_DIR)" && librelane --design-dir librelane $(USB_MACRO_CONFIGS) ${LIBRELANE_OPTS} --run-tag "$(RUN_TAG)"

usb-macro-args:
	@printf '%s\n' "$(USB_MACRO_PROFILE)" | grep -Eqx 'functional|diagnostic' || { echo "USB_MACRO_PROFILE must be functional or diagnostic"; exit 2; }
	@printf '%s\n' "$(RUN_TAG)" | grep -Eqx 'RUN_USB_MACRO_[A-Za-z0-9_.-]+' || { echo "Set RUN_TAG=RUN_USB_MACRO_<tag>"; exit 2; }
.PHONY: usb-macro-args

# Fresh runs only: refuse an existing run or saved-view directory, then freeze
# the exact RTL/config/SDC/Liberty/PDK inputs before any EDA step starts.
usb-macro-new-run: usb-macro-args clone-pdk
	@test ! -e "$(LIBRELANE_RUNS_DIR)/$(RUN_TAG)" || { echo "Run already exists; use usb-macro-resume or a new RUN_TAG"; exit 2; }
	@test ! -e "$(USB_MACRO_FINAL_DIR)" || { echo "Saved views already exist: $(USB_MACRO_FINAL_DIR)"; exit 2; }
	@test ! -e "$(USB_MACRO_RUN_CONTROL)/usb_macro_inputs.sha256" || { echo "Input manifest already exists for $(RUN_TAG)"; exit 2; }
	@mkdir -p "$(USB_MACRO_RUN_CONTROL)"
	python3 "$(MAKEFILE_DIR)/scripts/usb_macro_input_manifest.py" \
	  --design-dir "$(MAKEFILE_DIR)/librelane" --config usb_macro/config.yaml \
	  --input usb_macro/profile_$(USB_MACRO_PROFILE).yaml --input usb_macro/pin_order.cfg \
	  --input usb_macro/usb_macro.sdc --input usb_macro/usb_macro_$(USB_MACRO_PROFILE).sdc --input usb_macro/usb_generated.vlt \
	  $(foreach corner,tt_025C_3v30 ff_n40C_3v60 ss_125C_3v00,--liberty "$(PDK_ROOT)/$(PDK)/libs.ref/$(SCL)/lib/$(SCL)__$(corner).lib") \
	  --run-tag "$(RUN_TAG)" --profile "$(USB_MACRO_PROFILE)" --pdk "$(PDK)" --pdk-commit "$(PDK_COMMIT)" --scl "$(SCL)" \
	  --output "$(USB_MACRO_RUN_CONTROL)/usb_macro_inputs.sha256"
	@printf 'Usb macro RUN_TAG=%s profile=%s manifest=%s\n' "$(RUN_TAG)" "$(USB_MACRO_PROFILE)" "$(USB_MACRO_RUN_CONTROL)/usb_macro_inputs.sha256"
.PHONY: usb-macro-new-run

usb-macro-synth: usb-macro-new-run ## Usb macro synthesis/netlist checks only: RUN_TAG=RUN_USB_MACRO_<tag> [USB_MACRO_PROFILE]
	$(USB_MACRO_LIBRELANE) --to Checker.NetlistAssignStatements
.PHONY: usb-macro-synth

usb-macro-timing: usb-macro-new-run ## Usb macro synthesis plus pre-PnR STA: RUN_TAG=RUN_USB_MACRO_<tag> [USB_MACRO_PROFILE]
	$(USB_MACRO_LIBRELANE) --to OpenROAD.STAPrePNR
.PHONY: usb-macro-timing

usb-macro: usb-macro-new-run ## Harden the Usb macro (Classic flow) into final/usb_macro/<RUN_TAG>
	$(USB_MACRO_LIBRELANE) --save-views-to "$(USB_MACRO_FINAL_DIR)"
.PHONY: usb-macro

# Resume in place; FROM is required. Saved views are written only when the
# run-qualified view directory does not exist yet (never overwritten).
usb-macro-resume: usb-macro-args ## Resume Usb macro RUN_TAG from FROM=<step> (optional TO, INITIAL_STATE)
	@test -n "$(FROM)" || { echo "Set FROM=<step id>"; exit 2; }
	@test -d "$(LIBRELANE_RUNS_DIR)/$(RUN_TAG)" || { echo "Unknown RUN_TAG=$(RUN_TAG) in $(LIBRELANE_RUNS_DIR)"; exit 2; }
	@test ! -f "$(LIBRELANE_RUNS_DIR)/$(RUN_TAG)/archive-index.json" || { echo "This grouped archive is not a native resume directory"; exit 2; }
	@test -f "$(USB_MACRO_RUN_CONTROL)/usb_macro_inputs.sha256" || { echo "Missing input manifest for $(RUN_TAG)"; exit 2; }
	@grep -q "USB_MACRO_PROFILE=$(USB_MACRO_PROFILE) " "$(USB_MACRO_RUN_CONTROL)/usb_macro_inputs.sha256" || { echo "USB_MACRO_PROFILE differs from the run's manifest"; exit 2; }
	@cd "$(MAKEFILE_DIR)/librelane" && grep -v '^#' "$(USB_MACRO_RUN_CONTROL)/usb_macro_inputs.sha256" | sha256sum --quiet -c - || { echo "Inputs changed since $(RUN_TAG) started; start a new RUN_TAG"; exit 2; }
	$(USB_MACRO_LIBRELANE) --from "$(FROM)" $(if $(TO),--to "$(TO)",) $(if $(INITIAL_STATE),--with-initial-state "$(INITIAL_STATE)",) $(if $(wildcard $(USB_MACRO_FINAL_DIR)),,--save-views-to "$(USB_MACRO_FINAL_DIR)")
.PHONY: usb-macro-resume
# ---------------------------------------------------------------------------
# DIAGNOSTIC chip_top + E6 Usb hard macro (PARTIAL, never promoted).
# Canonical chip_top configs plus usb_parent_diag/overlay.yaml (generated by
# scripts/usb_parent_diag_overlay.py): Usb.sv becomes the E6 black box placed
# by MACROS; STA uses the E6 netlist + RCX SPEF. Stops at USB_PARENT_DIAG_TO
# and never passes --save-views-to, so asic/final is never written.
USB_PARENT_DIAG_TO ?= OpenROAD.STAPostPNR
USB_PARENT_DIAG_RUN_CONTROL = $(MAKEFILE_DIR)/librelane/run-control/$(RUN_TAG)
USB_PARENT_DIAG_MANIFEST = $(USB_PARENT_DIAG_RUN_CONTROL)/usb_parent_diag_inputs.sha256
USB_PARENT_DIAG_E6 = runs/RUN_USB_MACRO_2026-11-27_FUNC_E6
# Optional per-resume legalizer/CTS overrides (allowlisted, recorded in run-control).
USB_PARENT_DIAG_OVERRIDE_KEYS = PL_MAX_DISPLACEMENT_X PL_MAX_DISPLACEMENT_Y CTS_OBSTRUCTION_AWARE
USB_PARENT_DIAG_OVERRIDES ?=
USB_PARENT_DIAG_LIBRELANE = cd "$(MAKEFILE_DIR)" && SRAM_DEFINE=${SRAM_DEFINE} librelane --design-dir librelane $(LIBRELANE_CONFIGS) librelane/usb_parent_diag/overlay.yaml ${LIBRELANE_OPTS} --run-tag "$(RUN_TAG)"

usb-parent-diag-args:
	@printf '%s\n' "$(RUN_TAG)" | grep -Eqx 'RUN_USB_PARENT_DIAG_[A-Za-z0-9_.-]+' || { echo "Set RUN_TAG=RUN_USB_PARENT_DIAG_<tag>"; exit 2; }
	@test "$(SLOT)" = 1x1 -a "$(MACROS)" = 3v3 || { echo "usb-parent-diag requires SLOT=1x1 MACROS=3v3"; exit 2; }
	@cd "$(MAKEFILE_DIR)" && python3 scripts/usb_parent_diag_overlay.py --design-dir librelane --check
.PHONY: usb-parent-diag-args

usb-parent-diag: usb-parent-diag-args clone-pdk defines ## DIAGNOSTIC chip_top + E6 Usb macro to USB_PARENT_DIAG_TO: RUN_TAG=RUN_USB_PARENT_DIAG_<tag>
	@test ! -e "$(LIBRELANE_RUNS_DIR)/$(RUN_TAG)" || { echo "Run already exists; use usb-parent-diag-resume or a new RUN_TAG"; exit 2; }
	@test ! -e "$(USB_PARENT_DIAG_MANIFEST)" || { echo "Input manifest already exists for $(RUN_TAG)"; exit 2; }
	@mkdir -p "$(USB_PARENT_DIAG_RUN_CONTROL)"
	python3 "$(MAKEFILE_DIR)/scripts/usb_macro_input_manifest.py" \
	  --design-dir "$(MAKEFILE_DIR)/librelane" --config usb_parent_diag/overlay.yaml \
	  --input slots/slot_$(SLOT).yaml --input macros/macros_$(MACROS).yaml --input config.yaml \
	  --input chip_top.sdc --input pdn/pdn_cfg.tcl --input pdn/pdn_3v3_sram.tcl \
	  $(foreach v,60-klayout-streamout/Usb.gds 62-magic-writelef/Usb.lef 29-odb-writeverilogheader/Usb.vh 54-openroad-fillinsertion/Usb.nl.v,--input $(USB_PARENT_DIAG_E6)/$(v)) \
	  $(foreach p,min nom max,--input $(USB_PARENT_DIAG_E6)/56-openroad-rcx/$(p)/Usb.$(p).spef) \
	  $(foreach p,nom min max,$(foreach c,tt_025C_3v30 ff_n40C_3v60 ss_125C_3v00,--input $(USB_PARENT_DIAG_E6)/57-openroad-stapostpnr/$(p)_$(c)/Usb__$(p)_$(c).lib)) \
	  $(foreach corner,tt_025C_3v30 ff_n40C_3v60 ss_125C_3v00,--liberty "$(PDK_ROOT)/$(PDK)/libs.ref/$(SCL)/lib/$(SCL)__$(corner).lib") \
	  --run-tag "$(RUN_TAG)" --profile parent-diagnostic-500ns --pdk "$(PDK)" --pdk-commit "$(PDK_COMMIT)" --scl "$(SCL)" \
	  --output "$(USB_PARENT_DIAG_MANIFEST)"
	$(USB_PARENT_DIAG_LIBRELANE) --to "$(USB_PARENT_DIAG_TO)"
.PHONY: usb-parent-diag

usb-parent-diag-resume: usb-parent-diag-args clone-pdk defines ## Resume DIAGNOSTIC RUN_TAG from FROM=<step> (optional TO, INITIAL_STATE); no saved views
	@test -n "$(FROM)" || { echo "Set FROM=<step id>"; exit 2; }
	@test -d "$(LIBRELANE_RUNS_DIR)/$(RUN_TAG)" || { echo "Unknown RUN_TAG=$(RUN_TAG) in $(LIBRELANE_RUNS_DIR)"; exit 2; }
	@test ! -f "$(LIBRELANE_RUNS_DIR)/$(RUN_TAG)/archive-index.json" || { echo "This grouped archive is not a native resume directory"; exit 2; }
	@test -f "$(USB_PARENT_DIAG_MANIFEST)" || { echo "Missing input manifest for $(RUN_TAG)"; exit 2; }
	@cd "$(MAKEFILE_DIR)/librelane" && grep -v '^#' "$(USB_PARENT_DIAG_MANIFEST)" | sha256sum --quiet -c - || { echo "Inputs changed since $(RUN_TAG) started; start a new RUN_TAG"; exit 2; }
	@for o in $(USB_PARENT_DIAG_OVERRIDES); do k=$${o%%=*}; case " $(USB_PARENT_DIAG_OVERRIDE_KEYS) " in *" $$k "*) ;; *) echo "Override $$k not allowlisted for diagnostic resume"; exit 2;; esac; test "$$o" != "$$k" || { echo "Override $$o must be KEY=VALUE"; exit 2; }; done
	@printf '%s FROM=%s TO=%s OVERRIDES=%s\n' "$$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(FROM)" "$(if $(TO),$(TO),$(USB_PARENT_DIAG_TO))" "$(USB_PARENT_DIAG_OVERRIDES)" >> "$(USB_PARENT_DIAG_RUN_CONTROL)/resume_overrides.log"
	$(USB_PARENT_DIAG_LIBRELANE) $(foreach o,$(USB_PARENT_DIAG_OVERRIDES),-c $(o)) --from "$(FROM)" --to "$(if $(TO),$(TO),$(USB_PARENT_DIAG_TO))" $(if $(INITIAL_STATE),--with-initial-state "$(INITIAL_STATE)",)
.PHONY: usb-parent-diag-resume

# ---------------------------------------------------------------------------
# Full chip_top flow with the hardened Usb macro. Views go to
# final/usb_parent/<RUN_TAG>; the canonical final directory is never written.
# Default: the published E14 hard macro in ip/deadhorse_usb_macro (verbatim,
# SHA-256 checked against its Usb.sha256 before every run). Setting
# USB_PARENT_MACRO_RUN=runs/RUN_USB_MACRO_<tag> instead references a native
# run directory (historical runs B-F used runs/RUN_USB_MACRO_2026-11-27_FUNC_E14).
# Either way the per-run manifest freezes the referenced views.
USB_PARENT_MACRO_DIR ?= ../ip/deadhorse_usb_macro
USB_PARENT_MACRO_RUN ?=
ifneq ($(strip $(USB_PARENT_MACRO_RUN)),)
USB_PARENT_OVERLAY_ARGS = --macro-run "$(USB_PARENT_MACRO_RUN)"
USB_PARENT_MACRO_INPUTS = \
	  $(foreach v,60-klayout-streamout/Usb.gds 62-magic-writelef/Usb.lef 29-odb-writeverilogheader/Usb.vh 54-openroad-fillinsertion/Usb.nl.v,--input $(USB_PARENT_MACRO_RUN)/$(v)) \
	  $(foreach p,min nom max,--input $(USB_PARENT_MACRO_RUN)/56-openroad-rcx/$(p)/Usb.$(p).spef) \
	  $(foreach p,nom min max,$(foreach c,tt_025C_3v30 ff_n40C_3v60 ss_125C_3v00,--input $(USB_PARENT_MACRO_RUN)/57-openroad-stapostpnr/$(p)_$(c)/Usb__$(p)_$(c).lib))
else
USB_PARENT_OVERLAY_ARGS = --macro-dir "$(USB_PARENT_MACRO_DIR)"
USB_PARENT_MACRO_INPUTS = \
	  $(foreach v,gds/Usb.gds lef/Usb.lef vh/Usb.vh nl/Usb.nl.v,--input $(USB_PARENT_MACRO_DIR)/$(v)) \
	  $(foreach p,min nom max,--input $(USB_PARENT_MACRO_DIR)/spef/Usb.$(p).spef) \
	  $(foreach p,nom min max,$(foreach c,tt_025C_3v30 ff_n40C_3v60 ss_125C_3v00,--input $(USB_PARENT_MACRO_DIR)/lib/Usb__$(p)_$(c).lib))
endif
USB_PARENT_RUN_CONTROL = $(MAKEFILE_DIR)/librelane/run-control/$(RUN_TAG)
USB_PARENT_MANIFEST = $(USB_PARENT_RUN_CONTROL)/usb_parent_inputs.sha256
USB_PARENT_FINAL_DIR = $(LIBRELANE_FINAL_DIR)/usb_parent/$(RUN_TAG)
USB_PARENT_LIBRELANE = cd "$(MAKEFILE_DIR)" && SRAM_DEFINE=${SRAM_DEFINE} librelane --design-dir librelane $(LIBRELANE_CONFIGS) librelane/usb_parent/overlay.yaml ${LIBRELANE_OPTS} --run-tag "$(RUN_TAG)"

define usb_parent_manifest
	python3 "$(MAKEFILE_DIR)/scripts/usb_macro_input_manifest.py" \
	  --design-dir "$(MAKEFILE_DIR)/librelane" --config usb_parent/overlay.yaml \
	  --input slots/slot_$(SLOT).yaml --input macros/macros_$(MACROS).yaml --input config.yaml \
	  --input chip_top.sdc --input chip_top_pnr.sdc --input pdn/pdn_cfg.tcl --input pdn/pdn_3v3_sram.tcl \
	  $(USB_PARENT_MACRO_INPUTS) \
	  $(foreach corner,tt_025C_3v30 ff_n40C_3v60 ss_125C_3v00,--liberty "$(PDK_ROOT)/$(PDK)/libs.ref/$(SCL)/lib/$(SCL)__$(corner).lib") \
	  --run-tag "$(RUN_TAG)" --profile $(1) --pdk "$(PDK)" --pdk-commit "$(PDK_COMMIT)" --scl "$(SCL)" \
	  --output "$(USB_PARENT_MANIFEST)"
endef

usb-parent-args:
	@printf '%s\n' "$(RUN_TAG)" | grep -Eqx 'RUN_USB_PARENT_FULL_[A-Za-z0-9_.-]+' || { echo "Set RUN_TAG=RUN_USB_PARENT_FULL_<tag>"; exit 2; }
	@test "$(SLOT)" = 1x1 -a "$(MACROS)" = 3v3 || { echo "usb-parent requires SLOT=1x1 MACROS=3v3"; exit 2; }
	$(if $(strip $(USB_PARENT_MACRO_RUN)),,@cd "$(MAKEFILE_DIR)/librelane/$(USB_PARENT_MACRO_DIR)" && sha256sum --quiet -c Usb.sha256 || { echo "Published Usb hard macro is missing or modified: $(USB_PARENT_MACRO_DIR)"; exit 2; })
	$(if $(strip $(USB_PARENT_MACRO_RUN)),,@cd "$(MAKEFILE_DIR)/librelane" && grep -v '^#' "$(USB_PARENT_MACRO_DIR)/e14_inputs.sha256" | sha256sum --quiet -c - || { echo "Usb RTL/config/SDC differ from the inputs that hardened $(USB_PARENT_MACRO_DIR); re-harden with make usb-macro and republish"; exit 2; })
	@cd "$(MAKEFILE_DIR)" && python3 scripts/usb_parent_diag_overlay.py --design-dir librelane $(USB_PARENT_OVERLAY_ARGS) --check-release
.PHONY: usb-parent-args

usb-parent: usb-parent-args clone-pdk defines ## Full chip_top + hardened Usb macro: RUN_TAG=RUN_USB_PARENT_FULL_<tag> [USB_PARENT_MACRO_DIR|USB_PARENT_MACRO_RUN]
	@test ! -e "$(LIBRELANE_RUNS_DIR)/$(RUN_TAG)" || { echo "Run already exists; use usb-parent-resume or a new RUN_TAG"; exit 2; }
	@test ! -e "$(USB_PARENT_FINAL_DIR)" || { echo "Saved views already exist: $(USB_PARENT_FINAL_DIR)"; exit 2; }
	@test ! -e "$(USB_PARENT_MANIFEST)" || { echo "Input manifest already exists for $(RUN_TAG)"; exit 2; }
	@mkdir -p "$(USB_PARENT_RUN_CONTROL)"
	$(call usb_parent_manifest,parent-full)
	$(USB_PARENT_LIBRELANE) --save-views-to "$(USB_PARENT_FINAL_DIR)"
.PHONY: usb-parent

usb-parent-synth: usb-parent-args clone-pdk defines ## Synthesis/netlist checks only for chip_top + hardened Usb macro: RUN_TAG=RUN_USB_PARENT_FULL_<tag>; no PnR or saved views
	@test ! -e "$(LIBRELANE_RUNS_DIR)/$(RUN_TAG)" || { echo "Run already exists; use usb-parent-resume or a new RUN_TAG"; exit 2; }
	@test ! -e "$(USB_PARENT_MANIFEST)" || { echo "Input manifest already exists for $(RUN_TAG)"; exit 2; }
	@mkdir -p "$(USB_PARENT_RUN_CONTROL)"
	$(call usb_parent_manifest,parent-synth)
	$(USB_PARENT_LIBRELANE) --to Checker.NetlistAssignStatements
.PHONY: usb-parent-synth

usb-parent-resume: usb-parent-args clone-pdk defines ## Resume RUN_TAG from FROM=<step> (optional TO, INITIAL_STATE, USB_PARENT_OVERRIDES)
	@test -n "$(FROM)" || { echo "Set FROM=<step id>"; exit 2; }
	@test -d "$(LIBRELANE_RUNS_DIR)/$(RUN_TAG)" || { echo "Unknown RUN_TAG=$(RUN_TAG) in $(LIBRELANE_RUNS_DIR)"; exit 2; }
	@test ! -f "$(LIBRELANE_RUNS_DIR)/$(RUN_TAG)/archive-index.json" || { echo "This grouped archive is not a native resume directory"; exit 2; }
	@test -f "$(USB_PARENT_MANIFEST)" || { echo "Missing input manifest for $(RUN_TAG)"; exit 2; }
	@cd "$(MAKEFILE_DIR)/librelane" && grep -v '^#' "$(USB_PARENT_MANIFEST)" | sha256sum --quiet -c - || { echo "Inputs changed since $(RUN_TAG) started; start a new RUN_TAG"; exit 2; }
	@for o in $(USB_PARENT_OVERRIDES); do k=$${o%%=*}; case " $(USB_PARENT_DIAG_OVERRIDE_KEYS) " in *" $$k "*) ;; *) echo "Override $$k not allowlisted for resume"; exit 2;; esac; test "$$o" != "$$k" || { echo "Override $$o must be KEY=VALUE"; exit 2; }; done
	@printf '%s FROM=%s TO=%s OVERRIDES=%s\n' "$$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(FROM)" "$(TO)" "$(USB_PARENT_OVERRIDES)" >> "$(USB_PARENT_RUN_CONTROL)/resume_overrides.log"
	$(USB_PARENT_LIBRELANE) $(foreach o,$(USB_PARENT_OVERRIDES),-c $(o)) --from "$(FROM)" $(if $(TO),--to "$(TO)",) $(if $(INITIAL_STATE),--with-initial-state "$(INITIAL_STATE)",) $(if $(wildcard $(USB_PARENT_FINAL_DIR)),,--save-views-to "$(USB_PARENT_FINAL_DIR)")
.PHONY: usb-parent-resume
pad-cup3-classify: ## Isolated pad-only CUP.3 classification of a raw DRC report: RUN_TAG=<run> REPORT=<lyrdb> GDS=<gds>
	@test -n "$(RUN_TAG)" -a -f "$(REPORT)" -a -f "$(GDS)" || { echo "Set RUN_TAG, REPORT=<drc.klayout.lyrdb> and GDS=<checked gds>"; exit 2; }
	python3 "$(MAKEFILE_DIR)/plugins/librelane_plugin_deadhorse_cup/pad_cup3.py" classify --report "$(REPORT)" --gds "$(GDS)" --pdk-root "$(PDK_ROOT)" --out-dir "$(MAKEFILE_DIR)/librelane/run-control/$(RUN_TAG)/pad-cup3-waiver"
.PHONY: pad-cup3-classify

pad-cup3-baseline: ## Regenerate the pinned standalone pad CUP.3 baseline from the PDK (review the diff)
	python3 "$(MAKEFILE_DIR)/plugins/librelane_plugin_deadhorse_cup/pad_cup3.py" build-baseline --pdk-root "$(PDK_ROOT)" --pdk gf180mcuD --pdk-commit "$$(git -C "$(PDK_ROOT)" rev-parse HEAD 2>/dev/null || echo $(PDK_COMMIT))" --out-dir "$(MAKEFILE_DIR)/plugins/librelane_plugin_deadhorse_cup/baseline_standalone"
.PHONY: pad-cup3-baseline

librelane-openroad: clone-pdk defines ## Open the last run in OpenROAD
	SRAM_DEFINE=${SRAM_DEFINE} librelane ${LIBRELANE_CONFIGS} ${LIBRELANE_OPTS} --last-run --flow OpenInOpenROAD
.PHONY: librelane-openroad

librelane-klayout: clone-pdk defines ## Open the last run in KLayout
	SRAM_DEFINE=${SRAM_DEFINE} librelane ${LIBRELANE_CONFIGS} ${LIBRELANE_OPTS} --last-run --flow OpenInKLayout
.PHONY: librelane-klayout

librelane-padring: clone-pdk defines ## Only create the padring
	python3 scripts/padring.py ${LIBRELANE_CONFIGS} ${LIBRELANE_OPTS}
.PHONY: librelane-padring

sim: clone-pdk defines ## Run RTL simulation with cocotb
	cd cocotb; PDK_ROOT=${PDK_ROOT} PDK=${PDK} SLOT=${SLOT} PAD=${PAD} SCL=${SCL} SRAM=${SRAM} python3 chip_top_tb.py
.PHONY: sim

sim-gl: clone-pdk defines ## Run gate-level simulation with cocotb (after copy-final)
	cd cocotb; GL=1 SIM=icarus PDK_ROOT=${PDK_ROOT} PDK=${PDK} SLOT=${SLOT} PAD=${PAD} SCL=${SCL} SRAM=${SRAM} python3 chip_top_tb.py
.PHONY: sim-gl

sim-view: ## View simulation waveforms in GTKWave
	gtkwave cocotb/sim_build/chip_top.fst
.PHONY: sim-view

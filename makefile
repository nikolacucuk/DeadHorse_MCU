
.PHONY: help

# ── LibreLane pass-through targets ───────────────────────────────────────────
# ws make runs from /workspace (repo root). These targets delegate to asic/Makefile.
# Run checkpoints stay in asic/librelane/runs; full-flow exports go to asic/final.
# Once synthesis passes, prefer physical floorplan/locality/routing fixes.
# Stop owned flow/EDA descendants before export; retain stopped native runs
# with KEEP_RUN=1 and include cancelled attempts plus isolated diagnostics.
# Usage examples:
#   ws make librelane_short_tile
#   ws make librelane_short_neuron_compute_core
#   SLOT=0p5x1 ws make librelane_tile

.PHONY: librelane-synth librelane-resume librelane-export-command librelane-export-attempt-command compile-soc sim-soc

# Keep source/functional checks separate from physical implementation:
#   compile-soc -> SoC elaboration only
#   sim-soc     -> directed cases + explicit incomplete-acceptance gate
# A green compile cannot stand in for native pad traffic or boot/update tests.
compile-soc:
	$(MAKE) -C hw/soc lint

sim-soc:
	$(MAKE) -C hw/soc sim-all

librelane-synth:
	$(MAKE) -C asic librelane-synth SLOT=$(or $(SLOT),1x1)

librelane-resume:
	$(MAKE) -C asic librelane-resume SLOT=$(or $(SLOT),1x1) $(if $(RUN_TAG),RUN_TAG="$(RUN_TAG)",) FROM="$(FROM)" $(if $(TO),TO="$(TO)",) $(if $(INITIAL_STATE),INITIAL_STATE="$(INITIAL_STATE)",)

librelane-export-command:
	$(MAKE) -C asic librelane-export-command $(if $(RUN_TAG),RUN_TAG="$(RUN_TAG)",) \
		$(if $(STAGE_CATALOG),STAGE_CATALOG="$(STAGE_CATALOG)",) \
		$(if $(ATTEMPT_LEDGER),ATTEMPT_LEDGER="$(ATTEMPT_LEDGER)",) \
		$(if $(KEEP_RUN),KEEP_RUN="$(KEEP_RUN)",) \
		$(if $(EXPORT_DIRECTORY),EXPORT_DIRECTORY="$(EXPORT_DIRECTORY)",)

librelane-export-attempt-command:
	$(MAKE) -C asic librelane-export-attempt-command $(if $(RUN_TAG),RUN_TAG="$(RUN_TAG)",) \
		$(if $(STAGE_CATALOG),STAGE_CATALOG="$(STAGE_CATALOG)",) \
		$(if $(ATTEMPT_LEDGER),ATTEMPT_LEDGER="$(ATTEMPT_LEDGER)",) \
		$(if $(EXPORT_DIRECTORY),EXPORT_DIRECTORY="$(EXPORT_DIRECTORY)",) \
		$(if $(STEP_ID),STEP_ID="$(STEP_ID)",) \
		$(if $(ATTEMPT_DIR),ATTEMPT_DIR="$(ATTEMPT_DIR)",) \
		$(if $(ATTEMPT_STATUS),ATTEMPT_STATUS="$(ATTEMPT_STATUS)",) \
		$(if $(ATTEMPT_RUNTIME),ATTEMPT_RUNTIME="$(ATTEMPT_RUNTIME)",)

librelane librelane_short librelane_medium \
librelane_neuron_compute_core librelane_short_neuron_compute_core \
librelane_tile librelane_short_tile \
libralane libralane_short libralane_medium \
libralane_neuron_compute_core libralane_short_neuron_compute_core \
libralane_tile libralane_short_tile:
	$(MAKE) -C asic $@ SLOT=$(or $(SLOT),1x1)

help:
	@echo "Targets:"
	@echo "  make librelane-synth   # ASIC synthesis/netlist checks only"
	@echo "  make compile-soc      # Local native SoC source check and lint/elaboration"
	@echo "  make sim-soc          # Local SoC regression; unfinished inputs fail"
	@echo "  make librelane-resume RUN_TAG=<run> FROM=<step> [TO=<step>] [INITIAL_STATE=<path>] # resume in place"
	@echo "  make librelane-export-command RUN_TAG=<run> STAGE_CATALOG=<csv> ATTEMPT_LEDGER=<csv> [KEEP_RUN=1] [EXPORT_DIRECTORY=<path>] # print verified grouped export command"
	@echo "  make librelane-export-attempt-command RUN_TAG=<run> STEP_ID=<id> ATTEMPT_DIR=<raw-dir> ATTEMPT_STATUS=<status> ATTEMPT_RUNTIME=<time> STAGE_CATALOG=<csv> ATTEMPT_LEDGER=<csv> # publish one finished attempt"
	@echo "  LibreLane runs: asic/librelane/runs; final views/GDSII: asic/final"
	@echo "  Backend recovery: floorplan/locality/routing first; no RTL redesign without approval."
	@echo "  Cancellation: stop owned parents and EDA children in both lanes; export all collateral with KEEP_RUN=1."
	@echo ""
	@echo "Verification Targets:"
	@echo "  make sim-qspi          # Cocotb QSPI peripheral candidate tests"
	@echo "  make sim-uart          # Cocotb UART peripheral candidate tests"
	@echo "  make sim-manch-10mbps    # Cocotb Manchester codec tests"
	@echo "  make formal-common     # Blocked: no maintained common formal configs"
	@echo "  make formal-host-gateway # Blocked: required shared RTL packages are absent"
	@echo "  make formal-manch-10mbps # SymbiYosys codec safety and cover tasks"
	@echo "  make formal-deadhorse-mcu # New SoC formal target (blocked until harnesses are ported)"
	@echo "  make pnr-deadhorse-mcu    # New SoC PnR target (blocked until RTL/config are ported)"
	@echo ""
	@echo "Runtime Targets (not yet integrated with the deadhorse-mcu SoC):"
	@echo "  make runtime-service        # Start the runtime service"
	@echo "  make runtime-load-example   # Load a synthetic runtime example"
	@echo "  make runtime-monitor        # Start the software monitor"
	@echo "  make runtime-stack          # Print the runtime bring-up sequence"

.PHONY: sim-qspi sim-uart sim-manch-10mbps formal-common formal-host-gateway formal-manch-10mbps formal-deadhorse-mcu pnr-deadhorse-mcu

sim-qspi:
	tools/dev/flow sim qspi --sim icarus

sim-uart:
	tools/dev/flow sim uart --sim icarus

sim-manch-10mbps:
	$(MAKE) -C hw/ip/manch_10mbps_codec/test SIM=icarus

formal-manch-10mbps:
	cd hw/ip/manch_10mbps_codec/formal && sby -f manch_10mbps_codec_formal.sby

formal-common:
	tools/dev/flow formal common

formal-host-gateway:
	tools/dev/flow formal host_gateway

formal-deadhorse-mcu:
	tools/dev/flow formal deadhorse-mcu

pnr-deadhorse-mcu:
	tools/dev/flow pnr deadhorse-mcu


# ── Runtime and software monitor targets ─────────────────────────────────────
# The runtime currently has no deadhorse-mcu hardware protocol implementation.

.PHONY: runtime-service runtime-load-example runtime-monitor runtime-stack

runtime-service:
	@echo "Starting the runtime service on COM11 @ 2M baud..."
	.\tools\dev\deadhorse-mcu-service.cmd --uri serial://COM11

runtime-load-example:
	@echo "Loading a synthetic runtime example..."
	.\tools\dev\deadhorse-mcu.cmd --service-url http://127.0.0.1:7878 load-graph sample --inputs 1 --outputs 1 --hidden-layers 2 --hidden-nodes 4

runtime-monitor:
	@echo "Starting the software monitor..."
	cd sw/monitor && npm run dev

runtime-stack:
	@echo "Start the runtime service, load a supported example, then run make runtime-monitor."

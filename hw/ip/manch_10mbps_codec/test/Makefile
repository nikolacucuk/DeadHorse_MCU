.DEFAULT_GOAL := sim
SIM ?= verilator
TOPLEVEL_LANG = verilog
TOPLEVEL = tb_manch_10mbps_codec
COCOTB_TEST_MODULES = test_manch_10mbps_codec

REPO_ROOT := $(abspath ../../../..)
CODEC_ROOT := $(REPO_ROOT)/hw/ip/manch_10mbps_codec
SOC_ROOT := $(REPO_ROOT)/hw/soc/src
CLOCKS_PER_BIT ?= 4
SEED ?= 1
PROFILE ?= always
RUN_TAG ?= $(SIM)-c$(CLOCKS_PER_BIT)-s$(SEED)-$(PROFILE)
SIM_BUILD := $(CODEC_ROOT)/test/sim_build/$(RUN_TAG)
FRESH_BUILD ?= 0
CODEC_VCD ?= 0
ifeq ($(FRESH_BUILD),1)
$(shell rm -rf $(SIM_BUILD))
endif
COCOTB_RESULTS_FILE := $(CODEC_ROOT)/test/results/$(RUN_TAG).xml
$(shell mkdir -p $(dir $(COCOTB_RESULTS_FILE)))
export MANCH_SEED := $(SEED)
export MANCH_PROFILE := $(PROFILE)
export CLOCKS_PER_BIT := $(CLOCKS_PER_BIT)
export MANCH_COVERAGE_FILE := $(REPO_ROOT)/tools/verification/runs/manch_10mbps_codec-witnesses/$(RUN_TAG).json
$(shell mkdir -p $(dir $(MANCH_COVERAGE_FILE)))

VERILOG_SOURCES = \
    $(CODEC_ROOT)/src/manch_10mbps_codec.sv \
    $(CODEC_ROOT)/test/tb_manch_10mbps_codec.sv
ifeq ($(SIM),icarus)
COMPILE_ARGS += -g2012 -Ptb_manch_10mbps_codec.CLOCKS_PER_BIT=$(CLOCKS_PER_BIT)
endif

ifeq ($(SIM),verilator)
COMPILE_ARGS += -GCLOCKS_PER_BIT=$(CLOCKS_PER_BIT)
EXTRA_ARGS += --timing -Wno-fatal
ifeq ($(CODEC_VCD),1)
COMPILE_ARGS += --trace-vcd --trace-structs
SIM_ARGS += --trace --trace-file $(SIM_BUILD)/trace.vcd
endif
endif

.PHONY: sim-mmio
sim-mmio:
	$(MAKE) -f Makefile.mmio SIM=$(SIM) SEED=$(SEED) PROFILE=$(PROFILE) RUN_TAG=$(RUN_TAG)

COCOTB_MAKEFILES_DIR ?= $(shell cocotb-config --makefiles)
include $(COCOTB_MAKEFILES_DIR)/Makefile.sim

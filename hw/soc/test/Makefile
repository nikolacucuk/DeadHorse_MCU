SIM ?= verilator
TOPLEVEL_LANG = verilog
TOPLEVEL = tb_soc_mesh
COCOTB_TEST_MODULES = test_soc_mesh,test_soc_sram
COCOTB_RESULTS_FILE = results_mesh_sram.xml

REPO_ROOT := $(abspath ../../..)
SOC_ROOT := $(REPO_ROOT)/hw/soc

VERILOG_SOURCES = \
    $(SOC_ROOT)/src/soc_config_pkg.sv \
    $(SOC_ROOT)/src/soc_sync_fifo.sv \
    $(SOC_ROOT)/test/soc_sram_1024x8_sim.sv \
    $(SOC_ROOT)/src/soc_sram_word_service.sv \
    $(SOC_ROOT)/src/soc_mesh_router.sv \
    $(SOC_ROOT)/src/soc_mesh.sv \
    $(SOC_ROOT)/test/tb_soc_mesh.sv

ifeq ($(SIM),icarus)
COMPILE_ARGS += -g2012
endif

ifeq ($(SIM),verilator)
EXTRA_ARGS += --timing -Wno-fatal
endif

COCOTB_MAKEFILES_DIR ?= $(shell cocotb-config --makefiles)
include $(COCOTB_MAKEFILES_DIR)/Makefile.sim

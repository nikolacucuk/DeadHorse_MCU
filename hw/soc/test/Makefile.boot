SIM ?= verilator
TOPLEVEL_LANG = verilog
TOPLEVEL = tb_soc_spi_nor_boot
COCOTB_TEST_MODULES = test_soc_spi_nor_boot
SIM_BUILD = sim_build_boot
COCOTB_RESULTS_FILE = results_boot.xml

REPO_ROOT := $(abspath ../../..)
SOC_ROOT := $(REPO_ROOT)/hw/soc

VERILOG_SOURCES = \
    $(SOC_ROOT)/src/soc_config_pkg.sv \
    $(SOC_ROOT)/src/soc_spi_nor_boot.sv \
    $(SOC_ROOT)/test/tb_soc_spi_nor_boot.sv

ifeq ($(SIM),verilator)
EXTRA_ARGS += --timing -Wno-fatal
endif

COCOTB_MAKEFILES_DIR ?= $(shell cocotb-config --makefiles)
include $(COCOTB_MAKEFILES_DIR)/Makefile.sim

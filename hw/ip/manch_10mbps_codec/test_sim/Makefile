IVERILOG ?= iverilog
VVP ?= vvp

all: run

build:
	$(IVERILOG) -g2012 -s tb_manch_10mbps_smoke -o simv \
		../src/manch_10mbps_codec.sv tb_manch_10mbps_smoke.sv

run: build
	$(VVP) simv

clean:
	rm -f simv

.PHONY: all build run clean

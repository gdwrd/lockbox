# Lockbox build: lint, simulation, synthesis and documentation checks.
SHELL := bash
.SHELLFLAGS := -eo pipefail -c

RTL   := $(shell cat rtl/lockbox.f)
TB    := tb/lbx_tb.sv
BUILD := build
SIM   ?= verilator
TEST  ?=

VERILATOR := verilator
IVERILOG  := iverilog
VVP       := vvp
YOSYS     := yosys
PYTHON    := python3
# Verilator waivers for the testbench only; the RTL stays clean under -Wall.
TB_WAIVERS :=

PLUSARGS := $(if $(TEST),+test=$(TEST))
SIM_BUILD_verilator = $(VERILATOR) --binary --timing -Wall $(TB_WAIVERS) --top-module lbx_tb \
  $(RTL) $(TB) -Mdir $(BUILD)/obj_dir
SIM_RUN_verilator = $(BUILD)/obj_dir/Vlbx_tb
SIM_BUILD_iverilog = $(IVERILOG) -g2012 -o $(BUILD)/lbx_tb.vvp $(RTL) $(TB)
SIM_RUN_iverilog = $(VVP) -N $(BUILD)/lbx_tb.vvp
# Inferred latches are not caught by `check`, so assert that none were mapped.
SYNTH_SCRIPT = read_verilog -sv $(RTL); synth -top lbx_top; stat; check -assert; \
  select -assert-none t:$$_DLATCH*

.PHONY: all lint sim synth docs-check clean

all: lint sim synth docs-check

lint:
	$(VERILATOR) --lint-only -Wall $(RTL) --top-module lbx_top

sim: | $(BUILD)
	$(if $(SIM_RUN_$(SIM)),,$(error SIM must be verilator or iverilog))
	$(SIM_BUILD_$(SIM))
	$(SIM_RUN_$(SIM)) $(PLUSARGS) 2>&1 | tee $(BUILD)/sim.log

synth: | $(BUILD)
	$(YOSYS) -l $(BUILD)/synth.log -p '$(SYNTH_SCRIPT)'

docs-check:
	$(PYTHON) scripts/check_docs.py

$(BUILD):
	mkdir -p $@

clean:
	rm -rf $(BUILD)

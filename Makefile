#   make                             compile the RTL of every module
#   make test-all                    test every module that has a testbench
#   make test DUT_NAME=gb_irq        lint and test one module
#   make run  DUT_NAME=gb_irq        simulate one module
#   make run-x DUT_NAME=gb_irq       simulate one module with every 'x forced to 1
#   make sst                         run SingleStepTests on gb_cpu, for the opcodes in
#                                    tb/gb_cpu_sst_opcodes.txt
#   make sst OPS="06 80-87"          same, for these opcodes only
#   make roms                        run Blargg's 11 cpu_instrs ROMs on gb_cpu
#   make roms ROM=path/to/rom.gb     same, for one ROM (TRACE=file writes its instructions)
ifdef DUT
$(error Unknown variable DUT: use DUT_NAME=$(DUT))
endif
DUT_NAME  ?= gb_alu
BUILD     := build/$(DUT_NAME)
NETLIST   := $(BUILD)/netlist
TB_NAME   := $(DUT_NAME)_tb
RTL_DIR   := rtl/gb_cpu

# Per-module source list, in compile order (packages first).
gb_alu_FILES      := gb_cpu_pkg.sv gb_alu.sv 
gb_reg_file_FILES := gb_cpu_pkg.sv gb_reg_file.sv
gb_irq_FILES      := gb_cpu_pkg.sv gb_irq.sv
gb_idu_FILES      := gb_cpu_pkg.sv gb_idu.sv
gb_ctrl_FILES     := gb_cpu_pkg.sv gb_decode.sv gb_ctrl.sv
gb_decode_FILES   := gb_cpu_pkg.sv gb_decode.sv
gb_mcycle_FILES   := gb_mcycle.sv
gb_cpu_FILES      := gb_cpu_pkg.sv gb_decode.sv gb_mcycle.sv gb_ctrl.sv gb_reg_file.sv gb_alu.sv gb_irq.sv gb_idu.sv gb_cpu.sv
gb_timer_FILES    := gb_cpu_pkg.sv ../gb_timer.sv

ifeq ($(strip $($(DUT_NAME)_FILES)),)
$(error Unknown DUT_NAME '$(DUT_NAME)': add a $(DUT_NAME)_FILES entry to the Makefile)
endif
RTL_FILES := $(addprefix $(RTL_DIR)/,$($(DUT_NAME)_FILES))
TB_FILE   := tb/$(TB_NAME).sv
EXEC      := $(BUILD)/tb/$(TB_NAME)
EXEC_X    := $(BUILD)/tb_x/$(TB_NAME)
VEC       := $(BUILD)/vectors/$(DUT_NAME)_vectors.txt
VEC_TB    := $(BUILD)/vec_tb/$(DUT_NAME)_vec_tb

# 'make test' always lints, then runs whatever this module has:
#   model/<dut>_model.py   reference model self-check
#   tb/<dut>_vec_tb.cpp    vector regression against that model
#   tb/<dut>_tb.sv         SystemVerilog testbench, then again with 'x forced to 1
TEST_STEPS := lint
ifneq ($(wildcard model/$(DUT_NAME)_model.py),)
TEST_STEPS += model-check
endif
ifneq ($(wildcard tb/$(DUT_NAME)_vec_tb.cpp),)
TEST_STEPS += test-vec
endif
ifneq ($(wildcard $(TB_FILE)),)
TEST_STEPS += run run-x
endif
#FLAGS     := --binary --trace -j 0 --Wall --Wno-fatal --Wno-UNUSED 
FLAGS     := --binary --assert --trace -j 0 --Wall --Wno-UNUSED 

# 'make' only compiles the RTL (no testbenches). 'make test-all' runs them.
# In both, a failure does not stop the rest and the failures are listed last.
MODULES  := gb_alu gb_reg_file gb_irq gb_idu gb_ctrl gb_decode gb_mcycle gb_cpu gb_timer
SOURCED  := $(strip $(foreach m,$(MODULES),$(if $(shell grep -s '^module' $(RTL_DIR)/$(lastword $($(m)_FILES))),$(m))))
TESTED   := $(strip $(foreach m,$(SOURCED),$(if $(wildcard tb/$(m)_tb.sv tb/$(m)_vec_tb.cpp),$(m))))
UNTESTED := $(filter-out $(TESTED),$(SOURCED))
.DEFAULT_GOAL := all

.PHONY: all compile test-all lint model-check vectors test-vec test schematic synth clean run run-x sst roms

all: compile

compile:
	@failed=""; \
	for m in $(SOURCED); do \
	    echo "=== $$m"; \
	    $(MAKE) --no-print-directory lint DUT_NAME=$$m || failed="$$failed $$m"; \
	done; \
	echo "=== summary"; \
	echo "compiled: $(SOURCED)"; \
	echo "empty:    $(filter-out $(SOURCED),$(MODULES))"; \
	if [ -n "$$failed" ]; then echo "FAILED:  $$failed"; exit 1; fi; \
	echo "all compiled"

test-all:
	@failed=""; \
	for m in $(TESTED); do \
	    echo "=== $$m"; \
	    $(MAKE) --no-print-directory test DUT_NAME=$$m || failed="$$failed $$m"; \
	done; \
	echo "=== summary"; \
	echo "tested:       $(TESTED)"; \
	echo "no testbench: $(UNTESTED)"; \
	if [ -n "$$failed" ]; then echo "FAILED:      $$failed"; exit 1; fi; \
	echo "all passed"

# 'run' simulates the SV testbench if there is one, otherwise the vector one.
ifneq ($(wildcard $(TB_FILE)),)
# +dump writes the waveform to $(BUILD)/tb/$(TB_NAME).vcd. 'run-x' does not, to keep this one.
run: $(EXEC)
	$(EXEC) +dump
else ifneq ($(wildcard tb/$(DUT_NAME)_vec_tb.cpp),)
run: test-vec
else
run:
	@echo "$(DUT_NAME): no testbench in tb/" && false
endif

$(EXEC): $(RTL_FILES) $(TB_FILE)
	mkdir -p $(BUILD)/tb
	verilator $(FLAGS) -Mdir $(BUILD)/tb -o $(TB_NAME) $(RTL_FILES) $(TB_FILE)

# Verilator has no X: it replaces each 'x in the RTL with a real value, often 0,
# which can hide a bug. Running again with all ones shows results that use an 'x.
run-x: $(EXEC_X)
	$(EXEC_X)

$(EXEC_X): $(RTL_FILES) $(TB_FILE)
	mkdir -p $(BUILD)/tb_x
	verilator $(FLAGS) --x-assign 1 -Mdir $(BUILD)/tb_x -o $(TB_NAME) $(RTL_FILES) $(TB_FILE)

# --- Vector regression against the Python reference model (model/) ---
model-check:
	python3 model/$(DUT_NAME)_model.py

$(VEC): model/$(DUT_NAME)_model.py model/gen_$(DUT_NAME)_vectors.py $(RTL_DIR)/gb_cpu_pkg.sv
	mkdir -p $(dir $@)
	python3 model/gen_$(DUT_NAME)_vectors.py $@

vectors: $(VEC)

$(VEC_TB): $(RTL_FILES) tb/$(DUT_NAME)_vec_tb.cpp
	mkdir -p $(BUILD)/vec_tb
	verilator --cc --exe --build --assert -j 0 -Wall --Wno-UNUSED --top-module $(DUT_NAME) \
	    -Mdir $(BUILD)/vec_tb -o $(DUT_NAME)_vec_tb $(RTL_FILES) $(CURDIR)/tb/$(DUT_NAME)_vec_tb.cpp

test-vec: $(VEC_TB) $(VEC)
	$(VEC_TB) $(VEC)

# --- SingleStepTests on gb_cpu (random cases per opcode, checked on every bus cycle) ---
# Runs twice, with 'x as 0 then as 1: a result that depends on an 'x fails one of them.
SST_DIR   ?= ../goldenboy/tests/data/sm83/v1
OPS       ?=
SST_BUILD := build/gb_cpu/sst
SST_RTL   := $(addprefix $(RTL_DIR)/,$(gb_cpu_FILES)) tb/gb_cpu_sst_top.sv

$(SST_BUILD)/x%/gb_cpu_sst: $(SST_RTL) tb/gb_cpu_sst.cpp
	mkdir -p $(dir $@)
	verilator --cc --exe --build --assert -j 0 -Wall --Wno-UNUSED --Wno-MULTIDRIVEN --x-assign $* \
	    --top-module gb_cpu_sst_top -CFLAGS "-O2 -DVL_USER_STOP" \
	    -Mdir $(dir $@) -o gb_cpu_sst $(SST_RTL) $(CURDIR)/tb/gb_cpu_sst.cpp

sst: $(SST_BUILD)/x0/gb_cpu_sst $(SST_BUILD)/x1/gb_cpu_sst
	@test -d "$(SST_DIR)" || { echo "no test data in $(SST_DIR): run scripts/fetch_tests.sh in goldenboy, or set SST_DIR"; exit 1; }
	@status=0; \
	for x in 0 1; do \
	    echo "=== 'x = $$x"; \
	    $(SST_BUILD)/x$$x/gb_cpu_sst "$(SST_DIR)" tb/gb_cpu_sst_opcodes.txt $(OPS) || status=1; \
	done; \
	exit $$status

# --- Test ROMs on gb_cpu: Blargg's cpu_instrs, result read from the serial port ---
# The timer is the RTL one, gb_timer. Runs twice, with 'x as 0 then as 1.
ROM_DIR   ?= ../goldenboy/tests/data/roms/blargg/cpu_instrs/individual
ROM       ?= $(ROM_DIR)
TRACE     ?=
ROM_BUILD := build/gb_cpu/rom
ROM_RTL   := $(addprefix $(RTL_DIR)/,$(gb_cpu_FILES)) $(RTL_DIR)/../gb_timer.sv tb/gb_cpu_sst_top.sv

$(ROM_BUILD)/x%/gb_cpu_rom: $(ROM_RTL) tb/gb_cpu_rom.cpp
	mkdir -p $(dir $@)
	verilator --cc --exe --build --assert -j 0 -O3 -Wall --Wno-UNUSED --Wno-MULTIDRIVEN --x-assign $* \
	    --top-module gb_cpu_sst_top -GRTL_TIMER=1 -CFLAGS "-std=c++17 -O2 -DVL_USER_STOP" \
	    -Mdir $(dir $@) -o gb_cpu_rom $(ROM_RTL) $(CURDIR)/tb/gb_cpu_rom.cpp

roms: $(ROM_BUILD)/x0/gb_cpu_rom $(ROM_BUILD)/x1/gb_cpu_rom
	@test -e "$(ROM)" || { echo "no ROM at $(ROM): run scripts/fetch_tests.sh in goldenboy, or set ROM_DIR or ROM"; exit 1; }
	@status=0; \
	for x in 0 1; do \
	    echo "=== 'x = $$x"; \
	    $(ROM_BUILD)/x$$x/gb_cpu_rom "$(ROM)" $(if $(TRACE),"$(TRACE)") || status=1; \
	done; \
	exit $$status

test: $(TEST_STEPS)
	@echo "$(DUT_NAME): ran $(TEST_STEPS)"

lint:
	verilator --lint-only -Wall --Wno-UNUSED --top-module $(DUT_NAME) $(RTL_FILES)

schematic:
	mkdir -p $(BUILD)/netlist
	yosys -m slang -p "read_slang --top $(DUT_NAME) $(RTL_FILES); hierarchy -check -top $(DUT_NAME); proc; opt; write_json $(BUILD)/netlist/$(DUT_NAME).json; show -format dot -prefix $(BUILD)/netlist/$(DUT_NAME)_yos; show -format svg -prefix $(BUILD)/netlist/$(DUT_NAME)_yos;"
	netlistsvg $(BUILD)/netlist/$(DUT_NAME).json -o $(BUILD)/netlist/$(DUT_NAME)_nsvg.svg
	#xdg-open $(BUILD)/netlist/$(DUT_NAME)_yos.svg
	#xdg-open $(BUILD)/netlist/$(DUT_NAME)_nsvg.svg
	#xdot $(BUILD)/netlist/$(DUT_NAME)_yos.dot

synth:
	mkdir -p $(BUILD)/netlist
	yosys -m slang -p "read_slang --top $(DUT_NAME) $(RTL_FILES); hierarchy -check -top $(DUT_NAME); synth -top $(DUT_NAME); check; stat; write_verilog -noattr $(BUILD)/netlist/$(DUT_NAME)_netlist.v; write_json $(BUILD)/netlist/$(DUT_NAME)_netlist.json; show -format dot -prefix $(BUILD)/netlist/$(DUT_NAME)_netlist_yos; show -format svg -prefix $(BUILD)/netlist/$(DUT_NAME)_netlist_yos;"
	netlistsvg $(BUILD)/netlist/$(DUT_NAME)_netlist.json -o $(BUILD)/netlist/$(DUT_NAME)_netlist_nsvg.svg
	#xdg-open $(BUILD)/netlist/$(DUT_NAME)_netlist_yos.svg
	#xdg-open $(BUILD)/netlist/$(DUT_NAME)_netlist_nsvg.svg
	#xdot $(BUILD)/netlist/$(DUT_NAME)_netlist_yos.dot

clean: 
	rm -rf build/*
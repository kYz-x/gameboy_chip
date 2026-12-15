# Select a module with:  make <target> DUT_NAME=gb_reg_file
DUT_NAME  ?= gb_alu
BUILD     := build/$(DUT_NAME)
NETLIST   := $(BUILD)/netlist
TB_NAME   := $(DUT_NAME)_tb
RTL_DIR   := rtl/gb_cpu

# Per-module source list, in compile order (packages first).
gb_alu_FILES      := gb_cpu_pkg.sv gb_alu.sv
gb_reg_file_FILES := gb_cpu_pkg.sv gb_reg_file.sv

ifeq ($(strip $($(DUT_NAME)_FILES)),)
$(error Unknown DUT_NAME '$(DUT_NAME)': add a $(DUT_NAME)_FILES entry to the Makefile)
endif
RTL_FILES := $(addprefix $(RTL_DIR)/,$($(DUT_NAME)_FILES))
TB_FILE   := tb/$(TB_NAME).sv
EXEC      := $(BUILD)/tb/$(TB_NAME)
VEC       := $(BUILD)/vectors/$(DUT_NAME)_vectors.txt
VEC_TB    := $(BUILD)/vec_tb/$(DUT_NAME)_vec_tb
#FLAGS     := --binary --trace -j 0 --Wall --Wno-fatal --Wno-UNUSED 
FLAGS     := --binary --trace -j 0 --Wall --Wno-UNUSED 

.PHONY: all lint model-check vectors test-alu test schematic synth clean run

all : $(EXEC)

$(EXEC): $(RTL_FILES) $(TB_FILE)
	mkdir -p $(BUILD)/tb
	verilator $(FLAGS) -Mdir $(BUILD)/tb -o $(TB_NAME) $(RTL_FILES) $(TB_FILE)

# --- Vector regression against the Python reference model (model/) ---
model-check:
	python3 model/$(DUT_NAME)_model.py

$(VEC): model/$(DUT_NAME)_model.py model/gen_$(DUT_NAME)_vectors.py $(RTL_DIR)/gb_cpu_pkg.sv
	mkdir -p $(dir $@)
	python3 model/gen_$(DUT_NAME)_vectors.py $@

vectors: $(VEC)

$(VEC_TB): $(RTL_FILES) tb/$(DUT_NAME)_vec_tb.cpp
	mkdir -p $(BUILD)/vec_tb
	verilator --cc --exe --build -j 0 -Wall --top-module $(DUT_NAME) \
	    -Mdir $(BUILD)/vec_tb -o $(DUT_NAME)_vec_tb $(RTL_FILES) $(CURDIR)/tb/$(DUT_NAME)_vec_tb.cpp

test-alu: $(VEC_TB) $(VEC)
	$(VEC_TB) $(VEC)

test: model-check lint test-alu

lint:
	verilator --lint-only -Wall --top-module $(DUT_NAME) $(RTL_FILES)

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
	rm -rf $(BUILD)

run: $(EXEC)
	$(EXEC)
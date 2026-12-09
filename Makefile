BUILD     := build
NETLIST   := $(BUILD)/netlist
DUT_NAME  := gb_alu
TB_NAME   := $(DUT_NAME)_tb
RTL_FILES := rtl/$(DUT_NAME)_pkg.sv rtl/$(DUT_NAME).sv
TB_FILE   := tb/$(TB_NAME).sv
EXEC      := $(BUILD)/tb/$(TB_NAME)
#FLAGS     := --binary --trace -j 0 --Wall --Wno-fatal --Wno-UNUSED 
FLAGS     := --binary --trace -j 0 --Wall --Wno-UNUSED 

all : $(EXEC)

$(EXEC): $(RTL_FILES) $(TB_FILE)
	mkdir -p $(BUILD)/tb
	verilator $(FLAGS) -Mdir $(BUILD)/tb -o $(TB_NAME) $(TB_FILE) $(RTL_FILES)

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
	rm -rf $(BUILD)/tb $(BUILD)/netlist

run: $(EXEC)
	$(EXEC)
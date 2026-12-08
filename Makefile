BUILD     := build
DUT_NAME  := gb_alu
TB_NAME   := $(DUT_NAME)_tb
RTL_FILES := rtl/$(DUT_NAME)_pkg.sv rtl/$(DUT_NAME).sv
TB_FILE   := tb/$(TB_NAME).sv
EXEC      := $(BUILD)/tb/$(TB_NAME)
FLAGS     := --binary --trace -j 0 -Wall -Wno-UNUSED

all : $(EXEC)

$(EXEC): $(RTL_FILES) $(TB_FILE)
	mkdir -p $(BUILD)/tb
	verilator $(FLAGS) -Mdir $(BUILD)/tb -o $(TB_NAME) $(TB_FILE) $(RTL_FILES)

clean: 
	rm -rf $(BUILD)/*

run: $(EXEC)
	$(EXEC)
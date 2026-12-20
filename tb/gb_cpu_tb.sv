// Integration testbench for gb_cpu.            *** Written by Claude. ***
// Run with:  make run DUT_NAME=gb_cpu        (or: make test DUT_NAME=gb_cpu)
// Waves:     build/gb_cpu/tb/gb_cpu_tb +dump
//
// The testbench plays a 64 KiB memory: reads are combinational (data valid in the same
// M-cycle), writes land on the enabled edge. It runs small programs made only of the
// instructions the CPU has today and checks:
//   - mcycle_en is high exactly one clk in four after reset.
//   - Instruction timing: the opcode of every instruction is fetched in the M-cycle the
//     SM83 counts give (fetch of instruction k+1 = 1 + sum of the counts of 1..k; the 1 is
//     the first fetch after reset).
//   - Final register and memory values (the data path: ALU, reg file, IDU, bus).
//   - One interrupt end to end: IE written through the bus, EI, a timer edge, dispatch to
//     0x50, the return address on the stack, IF cleared, IME 0, the handler runs.
//
// White-box: registers are read (and SP preset, since LD SP,nn does not exist yet) through
// hierarchical names inside the DUT.
module gb_cpu_tb
    import gb_cpu_pkg::*;
;

    localparam int MAX_REPORTS = 25;

    logic clk;
    /* verilator lint_off SYNCASYNCNET */   // async in the DUT, sampled synchronously here
    logic rst_n;
    /* verilator lint_on SYNCASYNCNET */
    logic vblank, lcd, timer, serial, joypad;
    bus_miso_if_t bi;
    bus_mosi_if_t bo;

    int checks, errors;

    gb_cpu dut (
        .clk    (clk),
        .rst_n  (rst_n),
        .vblank (vblank),
        .lcd    (lcd),
        .timer  (timer),
        .serial (serial),
        .joypad (joypad),
        .bi     (bi),
        .bo     (bo)
    );

    always #5 clk = ~clk;

    /* ---- Memory ---- */
    logic [7:0] mem [0:65535];

    assign bi.data = mem[bo.addr];

    always @(posedge clk)
        if (rst_n && dut.mcycle_en && bo.rw == BUS_WRITE)
            mem[bo.addr] <= bo.data;

    /* ---- Monitors: M-cycle count and opcode fetches ---- */
    int mcount;                 // enabled edges since reset = M-cycles completed
    int fetch_cyc[$];           // M-cycle (1-based) of each opcode fetch
    int fetch_addr[$];          // its address

    always @(posedge clk)
        if (rst_n && dut.mcycle_en) begin
            if (bo.rw == BUS_READ && dut.cs.wr_bus_dst == BUS_IR) begin
                fetch_cyc.push_back(mcount + 1);
                fetch_addr.push_back(int'(bo.addr));
            end
            mcount <= mcount + 1;
        end

    // After k rising edges since reset, mcycle_en must be (k % 4 == 3)
    int tclk;
    /* verilator lint_off BLKSEQ */          // testbench counters, not logic
    always @(negedge clk)
        if (rst_n) begin
            checks++;
            if (dut.mcycle_en !== ((tclk % 4) == 3)) begin
                errors++;
                if (errors <= MAX_REPORTS)
                    $display("FAIL mcycle_en: after %0d clks since reset got %b, expected %b",
                             tclk, dut.mcycle_en, (tclk % 4) == 3);
            end
            tclk++;
        end
    /* verilator lint_on BLKSEQ */

    /* ---- Helpers ---- */
    task automatic expect_t(string where, bit cond, string what);
        checks++;
        if (!cond) begin
            errors++;
            if (errors <= MAX_REPORTS)
                $display("FAIL %s: %s", where, what);
        end
    endtask

    task automatic expect8(string where, string what, logic [7:0] got, logic [7:0] exp);
        expect_t(where, got === exp, $sformatf("%s = %02h, expected %02h", what, got, exp));
    endtask

    /* Program loader: each instruction with its SM83 M-cycle count */
    int    load_pc;
    int    ins_start[$], ins_mc[$];
    string ins_name[$];

    task automatic emit(string name, int mc, logic [7:0] op, bit has_imm = 0, logic [7:0] imm = 8'h00);
        ins_start.push_back(load_pc);
        ins_mc.push_back(mc);
        ins_name.push_back(name);
        mem[load_pc[15:0]] = op;
        load_pc++;
        if (has_imm) begin
            mem[load_pc[15:0]] = imm;
            load_pc++;
        end
    endtask

    task automatic clear_all();
        for (int a = 0; a < 65536; a++) mem[a] = 8'h00;      // NOP everywhere
        load_pc = 0;
        ins_start.delete();
        ins_mc.delete();
        ins_name.delete();
    endtask

    task automatic start_cpu();
        rst_n = 1'b0;
        {vblank, lcd, timer, serial, joypad} = '0;
        repeat (2) @(negedge clk);
        fetch_cyc.delete();
        fetch_addr.delete();
        mcount = 0;
        tclk   = 0;
        rst_n  = 1'b1;
    endtask

    task automatic run_mcycles(int n);
        repeat (n * 4) @(negedge clk);
    endtask

    // Opcode fetch of instruction k+1 must happen in M-cycle 1 + sum(mc[0..k]).
    task automatic check_timing(string prog);
        int exp_cyc = 1;
        for (int k = 0; k <= ins_start.size(); k++) begin
            int    exp_addr = (k == 0) ? 0 : ((k < ins_start.size()) ? ins_start[k] : load_pc);
            string what     = (k == 0) ? "first fetch after reset"
                                       : $sformatf("fetch after %s", ins_name[k-1]);
            if (k > 0) exp_cyc += ins_mc[k-1];
            if (k >= fetch_cyc.size()) begin
                expect_t(prog, 1'b0, $sformatf("%s: no fetch recorded", what));
                break;
            end
            expect_t(prog, fetch_cyc[k] == exp_cyc && fetch_addr[k] == exp_addr,
                     $sformatf("%s: fetch #%0d at M-cycle %0d addr %04h, expected M-cycle %0d addr %04h",
                               what, k, fetch_cyc[k], fetch_addr[k], exp_cyc, exp_addr));
        end
    endtask

    /* ---- Program 1: data path and timing ---- */
    task automatic prog_datapath();
        string p = "datapath";
        clear_all();
        emit("ADD A,12",   2, 8'hC6, 1, 8'h12);   // A = 12
        emit("LD B,A",     1, 8'h47);             // B = 12
        emit("ADD A,22",   2, 8'hC6, 1, 8'h22);   // A = 34
        emit("LD C,A",     1, 8'h4F);             // C = 34
        emit("ADD A,B",    1, 8'h80);             // A = 46
        emit("SUB A,C",    1, 8'h91);             // A = 12
        emit("XOR A",      1, 8'hAF);             // A = 00
        emit("ADD A,C0",   2, 8'hC6, 1, 8'hC0);   // A = C0
        emit("LD H,A",     1, 8'h67);             // H = C0
        emit("XOR A",      1, 8'hAF);             // A = 00
        emit("ADD A,10",   2, 8'hC6, 1, 8'h10);   // A = 10
        emit("LD L,A",     1, 8'h6F);             // L = 10, HL = C010
        emit("LD [HL],B",  2, 8'h70);             // mem[C010] = 12
        emit("LD D,[HL]",  2, 8'h56);             // D = 12
        emit("ADD A,[HL]", 2, 8'h86);             // A = 10 + 12 = 22
        emit("CP 22",      2, 8'hFE, 1, 8'h22);   // A = 22, F = Z N = C0

        start_cpu();
        run_mcycles(40);

        check_timing(p);
        expect8(p, "A", dut.u_gb_reg_file.rf.a, 8'h22);
        expect8(p, "F", dut.u_gb_reg_file.rf.f, 8'hC0);
        expect8(p, "B", dut.u_gb_reg_file.rf.b, 8'h12);
        expect8(p, "C", dut.u_gb_reg_file.rf.c, 8'h34);
        expect8(p, "D", dut.u_gb_reg_file.rf.d, 8'h12);
        expect8(p, "E", dut.u_gb_reg_file.rf.e, 8'h00);
        expect8(p, "H", dut.u_gb_reg_file.rf.h, 8'hC0);
        expect8(p, "L", dut.u_gb_reg_file.rf.l, 8'h10);
        expect8(p, "mem[C010]", mem[16'hC010], 8'h12);
    endtask

    /* ---- Program 2: one timer interrupt end to end ---- */
    localparam logic [15:0] SP_INIT = 16'hD000;

    task automatic prog_interrupt();
        string      p = "interrupt";
        int         idx_dispatch;
        logic [15:0] ret;
        clear_all();
        emit("ADD A,FF",  2, 8'hC6, 1, 8'hFF);    // A = FF
        emit("LD H,A",    1, 8'h67);
        emit("LD L,A",    1, 8'h6F);              // HL = FFFF (IE)
        emit("XOR A",     1, 8'hAF);
        emit("ADD A,04",  2, 8'hC6, 1, 8'h04);    // A = 04 (timer)
        emit("LD [HL],A", 2, 8'h77);              // IE = 04
        emit("EI",        1, 8'hFB);
        // NOPs follow (memory is 0x00). Handler at 0x50:
        mem[16'h0050] = 8'hC6;                    // ADD A,33
        mem[16'h0051] = 8'h33;

        start_cpu();
        // No LD SP,nn yet: force SP once before the first enabled edge, then let go.
        force dut.u_gb_reg_file.rf.sp = SP_INIT;
        @(negedge clk);
        release dut.u_gb_reg_file.rf.sp;

        run_mcycles(16);                          // program done, IME = 1, running NOPs
        expect_t(p, dut.u_gb_irq.ie == 8'h04,
                 $sformatf("IE = %02h after LD [HL],A, expected 04", dut.u_gb_irq.ie));
        expect_t(p, dut.u_gb_ctrl.ime === 1'b1, "IME should be 1 after EI");

        timer = 1'b1;                             // rising edge on the timer source
        run_mcycles(2);
        timer = 1'b0;
        run_mcycles(10);

        // The handler's first fetch is from 0x0050; the fetch before it is the last
        // instruction executed before the dispatch.
        idx_dispatch = -1;
        foreach (fetch_addr[i]) if (fetch_addr[i] == 32'h0050 && idx_dispatch < 0) idx_dispatch = i;
        expect_t(p, idx_dispatch > 0, "no opcode fetch from the vector 0x0050");
        if (idx_dispatch > 0) begin
            ret = 16'(fetch_addr[idx_dispatch-1] + 1);
            expect_t(p, fetch_cyc[idx_dispatch] - fetch_cyc[idx_dispatch-1] == 6,
                     $sformatf("last fetch before dispatch at M-cycle %0d, vector fetch at %0d: expected 1 (NOP) + 5 (dispatch)",
                               fetch_cyc[idx_dispatch-1], fetch_cyc[idx_dispatch]));
            expect8(p, "mem[SP-1] (PCH pushed)", mem[SP_INIT - 1], ret[15:8]);
            expect8(p, "mem[SP-2] (PCL pushed)", mem[SP_INIT - 2], ret[7:0]);
        end
        expect_t(p, dut.u_gb_reg_file.rf.sp == SP_INIT - 2,
                 $sformatf("SP = %04h, expected %04h", dut.u_gb_reg_file.rf.sp, SP_INIT - 2));
        expect_t(p, dut.u_gb_irq.if_[2] === 1'b0, "IF timer bit should be cleared by the dispatch");
        expect_t(p, dut.u_gb_ctrl.ime === 1'b0, "IME should be 0 in the handler");
        expect8(p, "A (handler ran ADD A,33)", dut.u_gb_reg_file.rf.a, 8'h37);
    endtask

    initial begin
        if ($test$plusargs("dump")) begin
            $dumpfile("./build/gb_cpu/tb/gb_cpu_tb.vcd");
            $dumpvars(0, gb_cpu_tb);
        end
        clk    = 1'b0;
        checks = 0;
        errors = 0;

        prog_datapath();
        prog_interrupt();

        if (errors != 0) $fatal(1, "gb_cpu_tb: %0d of %0d checks FAILED", errors, checks);
        $display("gb_cpu_tb: all %0d checks passed", checks);
        $finish;
    end

endmodule

// The force on rf.sp above (SP preset, no LD SP,nn yet) counts as a second driver of rf.
// Waived for this testbench build only; 'make lint DUT_NAME=gb_cpu' still checks the RTL.
`verilator_config
lint_off -rule MULTIDRIVEN -file "*gb_reg_file.sv" -match "*'rf'*"

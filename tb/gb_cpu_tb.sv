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
//   - An interrupt at the end of JP, JR, CALL, RET, RETI and RST (taken or not): it starts
//     there and returns to the next instruction to run. RETI enables it with no delay; RET
//     leaves IME alone.
//   - CB instructions mixed with normal ones: the CB mode ends with the instruction, and an
//     interrupt never starts between the prefix and the opcode.
//   - HALT: stops until an interrupt enabled in IE is requested, with IME = 1 (the handler
//     runs, then returns after HALT) and IME = 0 (goes on after HALT). Not checked: how many
//     M-cycles the wake-up takes, and HALT with an interrupt already pending (HALT bug).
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

    /* ---- Program 3: interrupts and jumps ---- */
    // Loads SP, IE = 04 (timer) and HL, then EI at 0x000A. The jump under test goes at 0x000B.
    task automatic setup_jump_irq(logic [15:0] hl);
        clear_all();
        {mem[0], mem[1], mem[2]}  = {8'h31, SP_INIT[7:0], SP_INIT[15:8]};   // LD SP,D000
        {mem[3], mem[4]}          = {8'h3E, 8'h04};                         // LD A,04
        {mem[5], mem[6]}          = {8'hE0, 8'hFF};                         // LDH [FF],A
        {mem[7], mem[8], mem[9]}  = {8'h21, hl[7:0], hl[15:8]};             // LD HL,hl
        mem[10]                   = 8'hFB;                                  // EI
    endtask

    function automatic int find_fetch(int addr);
        foreach (fetch_addr[i]) if (fetch_addr[i] == addr) return i;
        return -1;
    endfunction

    // sp: SP before the push
    task automatic check_return(string p, logic [15:0] ret, logic [15:0] sp = SP_INIT);
        expect_t(p, {mem[sp - 16'd1], mem[sp - 16'd2]} === ret,
                 $sformatf("return address on the stack = %02h%02h, expected %04h",
                           mem[sp - 16'd1], mem[sp - 16'd2], ret));
    endtask

    // The timer interrupt is already pending when EI runs, so it must be taken at the end of
    // the instruction after EI: the jump. The target itself must not run first.
    // operand: the bytes after the opcode, low byte first. ret: the expected return address.
    // sp: SP after the jump. ei = 0: no EI before it (RETI has to enable the interrupt itself).
    // The word at SP_INIT is 0234, for RET to pop.
    task automatic prog_jump_irq(string p, int mc, logic [7:0] op, logic [15:0] hl,
                                 logic [15:0] operand, logic [15:0] ret,
                                 logic [15:0] sp = SP_INIT, bit ei = 1'b1);
        int i_jump, i_vec;
        setup_jump_irq(hl);
        {mem[11], mem[12], mem[13]} = {op, operand[7:0], operand[15:8]};    // unused bytes are NOPs

        {mem[SP_INIT], mem[SP_INIT + 16'd1]} = {8'h34, 8'h02};
        if (!ei) mem[10] = 8'h00;

        start_cpu();
        run_mcycles(1);
        timer = 1'b1;
        run_mcycles(2);
        timer = 1'b0;
        run_mcycles(30);

        i_jump = find_fetch(11);
        i_vec  = find_fetch(32'h50);
        expect_t(p, i_jump >= 0, "the jump at 000B was never fetched");
        expect_t(p, i_vec  >= 0, "no opcode fetch from the vector 0050");
        if (i_jump >= 0 && i_vec >= 0) begin
            expect_t(p, i_vec == i_jump + 1,
                     $sformatf("interrupt taken too late: %04h was fetched after the jump, expected the vector 0050",
                               fetch_addr[i_jump + 1]));
            if (i_vec == i_jump + 1)
                expect_t(p, fetch_cyc[i_vec] - fetch_cyc[i_jump] == mc + 5,
                         $sformatf("%0d M-cycles from the jump's fetch to the vector's, expected %0d (jump) + 5 (dispatch)",
                                   fetch_cyc[i_vec] - fetch_cyc[i_jump], mc));
            check_return(p, ret, sp);
        end
    endtask

    // RET with IME = 0: the pending interrupt must stay pending.
    task automatic prog_ret_ime0();
        string p = "RET with IME = 0";
        setup_jump_irq(16'h0100);
        mem[10] = 8'h00;                                                    // no EI
        mem[11] = 8'hC9;                                                    // RET
        {mem[SP_INIT], mem[SP_INIT + 16'd1]} = {8'h34, 8'h02};

        start_cpu();
        run_mcycles(1);
        timer = 1'b1;
        run_mcycles(2);
        timer = 1'b0;
        run_mcycles(30);
        expect_t(p, find_fetch(32'h0234) >= 0, "RET never reached 0234");
        expect_t(p, find_fetch(32'h50) < 0, "interrupt taken: RET must not enable interrupts");
    endtask

    // JP HL jumping to itself: only an interrupt can get out of the loop.
    task automatic prog_jp_hl_loop();
        string p = "JP HL loop";
        setup_jump_irq(16'h0100);
        mem[11]       = 8'hE9;                                              // JP HL
        mem[16'h0100] = 8'hE9;                                              // JP HL, to itself

        start_cpu();
        run_mcycles(24);
        expect_t(p, fetch_addr[$] == 32'h0100, "the CPU should be looping at 0100");
        timer = 1'b1;
        run_mcycles(2);
        timer = 1'b0;
        run_mcycles(16);

        if (find_fetch(32'h50) < 0)
            expect_t(p, 1'b0, "the interrupt is never taken: the CPU is stuck in the loop");
        else
            check_return(p, 16'h0100);
    endtask

    /* ---- Program 4: CB instructions ---- */
    // SingleStepTests runs one instruction after a reset, so it can't see a CB mode that lasts
    // too long. Here every CB instruction is followed by a normal one.
    task automatic prog_cb_mix();
        string p = "CB mix";
        setup_jump_irq(16'hC000);                          // HL = C000
        mem[10]       = 8'h00;                             // no EI
        mem[16'hC000] = 8'h81;
        {mem[11], mem[12]} = {8'h3E, 8'h12};               // LD A,12
        {mem[13], mem[14]} = {8'hCB, 8'h37};               // SWAP A       A = 21
        mem[15]            = 8'h47;                        // LD B,A       B = 21
        {mem[16], mem[17]} = {8'hCB, 8'h06};               // RLC [HL]     mem = 03
        mem[18]            = 8'h4E;                        // LD C,[HL]    C = 03
        {mem[19], mem[20]} = {8'hCB, 8'h3E};               // SRL [HL]     mem = 01
        {mem[21], mem[22]} = {8'hCB, 8'h46};               // BIT 0,[HL]
        mem[23]            = 8'h3C;                        // INC A        A = 22

        start_cpu();
        run_mcycles(45);
        expect8(p, "A", dut.u_gb_reg_file.rf.a, 8'h22);
        expect8(p, "B", dut.u_gb_reg_file.rf.b, 8'h21);
        expect8(p, "C", dut.u_gb_reg_file.rf.c, 8'h03);
        expect8(p, "mem[C000]", mem[16'hC000], 8'h01);
    endtask

    // Interrupt pending before the prefix: the whole CB instruction runs, then the dispatch.
    // A = 04 and mem[C000] = 81 before it.
    task automatic prog_cb_irq(string p, logic [7:0] op, int mc, logic [7:0] exp_a,
                               logic [7:0] exp_mem);
        int i_vec;
        setup_jump_irq(16'hC000);
        mem[16'hC000]      = 8'h81;
        {mem[11], mem[12]} = {8'hCB, op};

        start_cpu();
        run_mcycles(1);
        timer = 1'b1;
        run_mcycles(2);
        timer = 1'b0;
        run_mcycles(30);

        i_vec = find_fetch(32'h50);
        expect_t(p, i_vec >= 0, "no opcode fetch from the vector 0050");
        if (i_vec >= 2) begin
            expect_t(p, fetch_addr[i_vec - 1] == 12,
                     $sformatf("last fetch before the vector is at %04h, expected 000C (the opcode after the prefix)",
                               fetch_addr[i_vec - 1]));
            if (fetch_addr[i_vec - 1] == 12)
                expect_t(p, fetch_cyc[i_vec] - fetch_cyc[i_vec - 2] == mc + 5,
                         $sformatf("%0d M-cycles from the prefix's fetch to the vector's, expected %0d + 5 (dispatch)",
                                   fetch_cyc[i_vec] - fetch_cyc[i_vec - 2], mc));
            check_return(p, 16'h000D);
        end
        expect8(p, "A", dut.u_gb_reg_file.rf.a, exp_a);
        expect8(p, "mem[C000]", mem[16'hC000], exp_mem);
    endtask

    /* ---- Program 5: HALT ---- */
    // HALT at 000B, INC A at 000C (A = 04 before it), then NOPs. IE = 04 (timer).
    // Handler: INC B, RETI.
    task automatic setup_halt(bit ei);
        setup_jump_irq(16'h0100);
        if (!ei) mem[10] = 8'h00;
        mem[11] = 8'h76;                                   // HALT
        mem[12] = 8'h3C;                                   // INC A
        {mem[16'h50], mem[16'h51]} = {8'h04, 8'hD9};       // INC B, RETI
        start_cpu();
        run_mcycles(20);
    endtask

    // Nothing may run or be fetched while halted.
    task automatic check_halted(string p, string when_);
        int n = fetch_addr.size();
        run_mcycles(12);
        expect_t(p, fetch_addr.size() == n,
                 $sformatf("%s: %0d opcodes fetched in 12 M-cycles, the CPU should be stopped",
                           when_, fetch_addr.size() - n));
        expect8(p, {"A ", when_}, dut.u_gb_reg_file.rf.a, 8'h04);
        expect8(p, {"B ", when_}, dut.u_gb_reg_file.rf.b, 8'h00);
    endtask

    task automatic pulse_timer();
        timer = 1'b1;
        run_mcycles(2);
        timer = 1'b0;
        run_mcycles(30);
    endtask

    task automatic prog_halt_ime1();
        string p = "HALT with IME = 1";
        setup_halt(1'b1);
        check_halted(p, "before the interrupt");
        pulse_timer();
        expect_t(p, find_fetch(32'h50) >= 0, "the interrupt did not wake the CPU into its handler");
        check_return(p, 16'h000C);
        expect8(p, "B (handler ran once)", dut.u_gb_reg_file.rf.b, 8'h01);
        expect8(p, "A (INC A after HALT ran once)", dut.u_gb_reg_file.rf.a, 8'h05);
        expect_t(p, dut.u_gb_irq.if_[2] === 1'b0, "IF timer bit should be cleared by the dispatch");
    endtask

    task automatic prog_halt_ime0();
        string p = "HALT with IME = 0";
        setup_halt(1'b0);
        check_halted(p, "before the interrupt");
        pulse_timer();
        expect_t(p, find_fetch(32'h50) < 0, "the handler ran, but IME = 0");
        expect8(p, "A (INC A after HALT ran once)", dut.u_gb_reg_file.rf.a, 8'h05);
        expect8(p, "B (handler must not run)", dut.u_gb_reg_file.rf.b, 8'h00);
        expect_t(p, dut.u_gb_irq.if_[2] === 1'b1, "IF timer bit should stay set: nothing served it");
    endtask

    // VBlank is requested but not enabled in IE: it must not wake the CPU. The timer then does.
    task automatic prog_halt_masked();
        string p = "HALT, interrupt not enabled in IE";
        setup_halt(1'b0);
        vblank = 1'b1;
        run_mcycles(2);
        vblank = 1'b0;
        check_halted(p, "after a disabled interrupt");
        pulse_timer();
        expect8(p, "A (the timer wakes it)", dut.u_gb_reg_file.rf.a, 8'h05);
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
        prog_jump_irq("interrupt at JP nn", 4, 8'hC3, 16'h0100, 16'h0234, 16'h0234);
        prog_jump_irq("interrupt at JP HL", 1, 8'hE9, 16'h0234, 16'h0000, 16'h0234);
        // JR is at 000B, so e counts from 000D. Z = 0 here: nothing before it sets a flag.
        prog_jump_irq("interrupt at JR +7E",         3, 8'h18, 16'h0100, 16'h007E, 16'h008B);
        prog_jump_irq("interrupt at JR -0B",         3, 8'h18, 16'h0100, 16'h00F5, 16'h0002);
        prog_jump_irq("interrupt at JR NZ (taken)",  3, 8'h20, 16'h0100, 16'h007E, 16'h008B);
        prog_jump_irq("interrupt at JR Z (not taken)", 2, 8'h28, 16'h0100, 16'h007E, 16'h000D);
        prog_jp_hl_loop();
        prog_jump_irq("interrupt at CALL",             6, 8'hCD, 16'h0100, 16'h0234, 16'h0234, SP_INIT - 2);
        check_return("CALL's own push", 16'h000E);
        prog_jump_irq("interrupt at CALL Z (not taken)", 3, 8'hCC, 16'h0100, 16'h0234, 16'h000E);
        prog_jump_irq("interrupt at RST 28",           4, 8'hEF, 16'h0100, 16'h0000, 16'h0028, SP_INIT - 2);
        check_return("RST's own push", 16'h000C);
        prog_jump_irq("interrupt at RET",              4, 8'hC9, 16'h0100, 16'h0000, 16'h0234, SP_INIT + 2);
        prog_jump_irq("interrupt at RET NZ (taken)",   5, 8'hC0, 16'h0100, 16'h0000, 16'h0234, SP_INIT + 2);
        prog_jump_irq("interrupt at RET Z (not taken)", 2, 8'hC8, 16'h0100, 16'h0000, 16'h000C);
        prog_jump_irq("interrupt at RETI (no EI)",     4, 8'hD9, 16'h0100, 16'h0000, 16'h0234, SP_INIT + 2, 1'b0);
        prog_ret_ime0();
        prog_cb_mix();
        prog_cb_irq("interrupt at SWAP A",   8'h37, 2, 8'h40, 8'h81);
        prog_cb_irq("interrupt at RLC [HL]", 8'h06, 4, 8'h04, 8'h03);
        prog_halt_ime1();
        prog_halt_ime0();
        prog_halt_masked();

        if (errors != 0) $fatal(1, "gb_cpu_tb: %0d of %0d checks FAILED", errors, checks);
        $display("gb_cpu_tb: all %0d checks passed", checks);
        $finish;
    end

endmodule

// The force on rf.sp above (SP preset, no LD SP,nn yet) counts as a second driver of rf.
// Waived for this testbench build only; 'make lint DUT_NAME=gb_cpu' still checks the RTL.
`verilator_config
lint_off -rule MULTIDRIVEN -file "*gb_reg_file.sv" -match "*'rf'*"

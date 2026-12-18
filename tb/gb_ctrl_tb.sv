// Self-checking testbench for gb_ctrl.            *** Written by Claude, not Igor. ***
// Run with:  make run DUT_NAME=gb_ctrl        (or: make test DUT_NAME=gb_ctrl)
// Waves:     build/gb_ctrl/tb/gb_ctrl_tb +dump
//
// What it checks (expectations come from the SM83 M-cycle tables, NOT from the RTL):
//   - Per M-cycle: bus address/read/write, which register is written, flags mask,
//     IDU use (PC increment + PC write-back), ALU op/operands where the table fixes them.
//   - Cycle count: after N M-cycles the instruction must be over (next row is a NOP fetch).
//   - Fetch overlap: the last M-cycle of every instruction fetches the next opcode into IR,
//     and no earlier M-cycle writes IR.
//   - mcycle_en gating: the outputs stay stable across the 4 T-clocks of an M-cycle.
//   - Pairing: a bus -> register write only happens together with BUS_READ.
//
// Model of the environment (the testbench plays the reg file):
//   - IR is loaded with the next opcode (always NOP, 0x00) at the end of an M-cycle if and
//     only if the DUT drives wr_bus_dst = BUS_IR with bus_rw = BUS_READ.
//
// Instructions covered: NOP, LD r,r, ALU A,r, ALU A,[HL], LD r,[HL], LD [HL],r, ALU A,n
// (every register / ALU-op combination). Not checked: which operand feeds the ALU in the
// LD forms (that encoding is the designer's choice), ALU results, CB, interrupts, HALT.
module gb_ctrl_tb
    import gb_cpu_pkg::*;
;

    localparam int MAX_REPORTS = 25;

    /* DUT ports */
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        mcycle_en = 1'b0;
    ctrl_sig_t   cs;
    logic [7:0]  ir = 8'h00;
    logic [3:0]  flags = '0;
    iduop_t      idu_op;
    logic [4:0]  irq_req = '0;
    logic [4:0]  irq_ack;
    logic [ALU_OP_WIDTH-1:0] alu_op;

    int checks, errors;

    gb_ctrl dut (.*);

    /* ---- Expected M-cycle row ---- */
    typedef struct {
        addrsel_t    addr_sel;
        busrw_t      bus_rw;
        wrbusdst_t   wr_bus_dst;
        iduop_t      idu_op;
        wridudst_t   wr_idu_dst;       // only checked when idu_op != IDU_OP_OFF
        wrregsel_t   wr_reg_sel;
        logic [3:0]  flags_mask;
        bit          chk_data;
        datasel_t    data_sel;
        bit          chk_alu;
        aluop_t      alu_op;
        bit          chk_ops;
        opsel_t      op1, op2;
    } row_t;

    row_t exp_rows[$];

    /* ---- Register index (ir[2:0] / ir[5:3]) -> enum, independent of the DUT's casts ---- */
    function automatic wrregsel_t wr_of(int i);
        case (i)
            0: return WR_B;  1: return WR_C;  2: return WR_D;  3: return WR_E;
            4: return WR_H;  5: return WR_L;  7: return WR_A;
            default: return WR_NONE;
        endcase
    endfunction

    function automatic opsel_t op_of(int i);
        case (i)
            0: return OP_B;  1: return OP_C;  2: return OP_D;  3: return OP_E;
            4: return OP_H;  5: return OP_L;  7: return OP_A;
            default: return OP_ZERO;
        endcase
    endfunction

    function automatic datasel_t dat_of(int i);
        case (i)
            0: return DAT_B;  1: return DAT_C;  2: return DAT_D;  3: return DAT_E;
            4: return DAT_H;  5: return DAT_L;  7: return DAT_A;
            default: return DAT_ZERO;
        endcase
    endfunction

    /* ---- Row builders ---- */
    function automatic row_t new_row();
        row_t r;
        r.addr_sel   = ADR_PC;
        r.bus_rw     = BUS_IDLE;
        r.wr_bus_dst = BUS_NONE;
        r.idu_op     = IDU_OP_OFF;
        r.wr_idu_dst = IDU_NONE;
        r.wr_reg_sel = WR_NONE;
        r.flags_mask = '0;
        r.chk_data   = 1'b0;
        r.data_sel   = DAT_ZERO;
        r.chk_alu    = 1'b0;
        r.alu_op     = ALU_ADD;
        r.chk_ops    = 1'b0;
        r.op1        = OP_ZERO;
        r.op2        = OP_ZERO;
        return r;
    endfunction

    // Last M-cycle of any instruction: fetch next opcode into IR, PC <- PC+1
    function automatic row_t fetch_row(wrregsel_t wr, logic [3:0] fm);
        row_t r = new_row();
        r.addr_sel   = ADR_PC;
        r.bus_rw     = BUS_READ;
        r.wr_bus_dst = BUS_IR;
        r.idu_op     = IDU_OP_INC;
        r.wr_idu_dst = IDU_PC;
        r.wr_reg_sel = wr;
        r.flags_mask = fm;
        return r;
    endfunction

    // Z <- mem[HL]
    function automatic row_t read_hl_row();
        row_t r = new_row();
        r.addr_sel   = ADR_HL;
        r.bus_rw     = BUS_READ;
        r.wr_bus_dst = BUS_Z;
        return r;
    endfunction

    // Z <- mem[PC], PC <- PC+1
    function automatic row_t read_imm_row();
        row_t r = new_row();
        r.addr_sel   = ADR_PC;
        r.bus_rw     = BUS_READ;
        r.wr_bus_dst = BUS_Z;
        r.idu_op     = IDU_OP_INC;
        r.wr_idu_dst = IDU_PC;
        return r;
    endfunction

    // mem[HL] <- r
    function automatic row_t write_hl_row(int r_idx);
        row_t r = new_row();
        r.addr_sel   = ADR_HL;
        r.bus_rw     = BUS_WRITE;
        r.chk_data   = 1'b1;
        r.data_sel   = dat_of(r_idx);
        return r;
    endfunction

    // Final row of an "A <- A op x" instruction (CP does not write A)
    function automatic row_t alu_row(int op, opsel_t src);
        row_t r = fetch_row((op == 7) ? WR_NONE : WR_A, 4'b1111);
        r.chk_alu = 1'b1;
        r.alu_op  = aluop_t'(5'(op));
        r.chk_ops = 1'b1;
        r.op1     = OP_A;
        r.op2     = src;
        return r;
    endfunction

    /* ---- Checking ---- */
    `define CHK_E(field, g, x) \
        begin \
            checks++; \
            if ((g) !== (x)) begin \
                errors++; \
                if (errors <= MAX_REPORTS) \
                    $display("FAIL %s, M-cycle %0d, %s: got %s, expected %s", \
                             name, cyc, field, (g).name(), (x).name()); \
            end \
        end

    `define CHK_V(field, g, x) \
        begin \
            checks++; \
            if ((g) !== (x)) begin \
                errors++; \
                if (errors <= MAX_REPORTS) \
                    $display("FAIL %s, M-cycle %0d, %s: got %0h, expected %0h", \
                             name, cyc, field, (g), (x)); \
            end \
        end

    task automatic check_row(string name, int cyc, row_t e);
        `CHK_E("addr_sel",   cs.addr_sel,   e.addr_sel)
        `CHK_E("bus_rw",     cs.bus_rw,     e.bus_rw)
        `CHK_E("wr_bus_dst", cs.wr_bus_dst, e.wr_bus_dst)
        `CHK_E("idu_op",     idu_op,        e.idu_op)
        if (e.idu_op != IDU_OP_OFF)
            `CHK_E("wr_idu_dst", cs.wr_idu_dst, e.wr_idu_dst)
        `CHK_E("wr_reg_sel", cs.wr_reg_sel, e.wr_reg_sel)
        `CHK_V("flags_mask", cs.flags_mask, e.flags_mask)
        `CHK_V("wr_r16_sel", cs.wr_r16_sel, R16_NONE)
        `CHK_V("wr_pc_addr", cs.wr_pc_addr, 1'b0)
        if (e.chk_data)
            `CHK_E("data_sel", cs.data_sel, e.data_sel)
        if (e.chk_alu)
            `CHK_V("alu_op", alu_op, 5'(e.alu_op))
        if (e.chk_ops) begin
            `CHK_E("op1_sel", cs.op1_sel, e.op1)
            `CHK_E("op2_sel", cs.op2_sel, e.op2)
        end
        // A bus -> register write needs a bus read
        checks++;
        if (cs.wr_bus_dst != BUS_NONE && cs.bus_rw != BUS_READ) begin
            errors++;
            if (errors <= MAX_REPORTS)
                $display("FAIL %s, M-cycle %0d: wr_bus_dst=%s without BUS_READ (bus_rw=%s)",
                         name, cyc, cs.wr_bus_dst.name(), cs.bus_rw.name());
        end
    endtask

    /* ---- Clocking: one T-clock = 10 time units. IR is loaded 1 unit after the enabled edge. ---- */
    task automatic tick(bit en, bit load_ir);
        mcycle_en = en;
        #5 clk = 1'b1;
        #1 if (load_ir) ir = 8'h00;      // next opcode is always NOP
        #4 clk = 1'b0;
    endtask

    task automatic do_reset();
        rst_n = 1'b0;
        #2;
        rst_n = 1'b1;
        #2;
    endtask

    // One M-cycle = 4 T-clocks, mcycle_en only on the last one.
    task automatic mcycle(string name, int cyc, row_t e);
        ctrl_sig_t snap;
        bit        load_ir;
        check_row(name, cyc, e);
        snap    = cs;
        load_ir = (cs.wr_bus_dst == BUS_IR) && (cs.bus_rw == BUS_READ);
        tick(1'b0, 1'b0);
        tick(1'b0, 1'b0);
        tick(1'b0, 1'b0);
        checks++;
        if (cs !== snap) begin
            errors++;
            if (errors <= MAX_REPORTS)
                $display("FAIL %s, M-cycle %0d: control signals changed before mcycle_en", name, cyc);
        end
        tick(1'b1, load_ir);
    endtask

    // Runs exp_rows for opcode `opc`, then one NOP row: if the instruction was not over
    // after exp_rows.size() M-cycles (or IR was not loaded), the NOP row fails.
    task automatic run_instr(string name, logic [7:0] opc);
        int n = exp_rows.size();
        do_reset();
        ir = opc;
        #1;
        for (int i = 0; i < n; i++)
            mcycle(name, i + 1, exp_rows[i]);
        mcycle({name, " (then NOP: cycle count / fetch)"}, n + 1, fetch_row(WR_NONE, '0));
        exp_rows.delete();
    endtask

    /* ---- Test sequences ---- */
    initial begin
        if ($test$plusargs("dump")) begin
            $dumpfile("./build/gb_ctrl/tb/gb_ctrl_tb.vcd");
            $dumpvars(0, gb_ctrl_tb);
        end
        checks = 0;
        errors = 0;

        // NOP: 1 M-cycle
        exp_rows.push_back(fetch_row(WR_NONE, '0));
        run_instr("NOP", 8'h00);

        // LD r,r : 1 M-cycle, no flags
        for (int d = 0; d < 8; d++) begin
            for (int s = 0; s < 8; s++) begin
                if (d == 6 || s == 6) continue;
                exp_rows.push_back(fetch_row(wr_of(d), '0));
                run_instr($sformatf("LD r%0d,r%0d", d, s), {2'b01, 3'(d), 3'(s)});
            end
        end

        // ALU A,r : 1 M-cycle, all flags
        for (int op = 0; op < 8; op++) begin
            for (int r = 0; r < 8; r++) begin
                if (r == 6) continue;
                exp_rows.push_back(alu_row(op, op_of(r)));
                run_instr($sformatf("ALU%0d A,r%0d", op, r), {2'b10, 3'(op), 3'(r)});
            end
        end

        // ALU A,[HL] : 2 M-cycles
        for (int op = 0; op < 8; op++) begin
            exp_rows.push_back(read_hl_row());
            exp_rows.push_back(alu_row(op, OP_Z));
            run_instr($sformatf("ALU%0d A,[HL]", op), {2'b10, 3'(op), 3'd6});
        end

        // LD r,[HL] : 2 M-cycles, no flags
        for (int r = 0; r < 8; r++) begin
            if (r == 6) continue;
            exp_rows.push_back(read_hl_row());
            exp_rows.push_back(fetch_row(wr_of(r), '0));
            run_instr($sformatf("LD r%0d,[HL]", r), {2'b01, 3'(r), 3'd6});
        end

        // LD [HL],r : 2 M-cycles
        for (int r = 0; r < 8; r++) begin
            if (r == 6) continue;
            exp_rows.push_back(write_hl_row(r));
            exp_rows.push_back(fetch_row(WR_NONE, '0));
            run_instr($sformatf("LD [HL],r%0d", r), {2'b01, 3'd6, 3'(r)});
        end

        // ALU A,n : 2 M-cycles
        for (int op = 0; op < 8; op++) begin
            exp_rows.push_back(read_imm_row());
            exp_rows.push_back(alu_row(op, OP_Z));
            run_instr($sformatf("ALU%0d A,n", op), {2'b11, 3'(op), 3'd6});
        end

        if (errors != 0) $fatal(1, "gb_ctrl_tb: %0d of %0d checks FAILED", errors, checks);
        $display("gb_ctrl_tb: all %0d checks passed", checks);
        $finish;
    end

endmodule

// Testbench for gb_reg_file: write paths, flags, selects, status outputs,
// and a wr_r16_sel x wr_idu_dst sweep.
// mcycle_en is held at 1 (every clock is an M-cycle edge) except in test_mcycle_en, which
// checks that no write path changes state while it is 0. (mcycle_en port + that test: Claude)
// TODO: same-cycle priority between write sources, ADR_AF (TODO in the RTL).
// +conflict drives one illegal pair; the run must then fail in u_chk.
module gb_reg_file_tb
    import gb_cpu_pkg::*;
;

    logic clk;
    logic rst_n;
    logic mcycle_en;

    /* DUT inputs */
    ctrl_sig_t   cs;
    logic [7:0]  res;
    logic [3:0]  flags_in;
    bus_miso_if_t  bi;
    logic [15:0] idu_val;

    /* DUT outputs */
    logic [3:0]  flags, flags_out;
    logic [7:0]  ir, op1, op2;
    bus_mosi_if_t bo;
    logic        e_sign, carry;

    initial begin
        $dumpfile("./build/gb_reg_file/tb/gb_reg_file_tb.vcd");
        $dumpvars(0, gb_reg_file_tb);
    end

    gb_reg_file dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .mcycle_en (mcycle_en),
        .cs        (cs),
        .flags     (flags),
        .ir        (ir),
        .res       (res),
        .flags_in  (flags_in),
        .flags_out (flags_out),
        .op1       (op1),
        .op2       (op2),
        .bi        (bi),
        .bo        (bo),
        .idu_val   (idu_val),
        .z_sign    (e_sign),
        .carry     (carry)
    );

    always #5 clk <= ~clk;

    /* Expected register values */
    logic [15:0] m_bc, m_de, m_hl, m_wz, m_sp, m_pc, m_af;

    task automatic idle();
        cs            = '0;
        cs.wr_reg_sel = WR_NONE;
        cs.wr_r16_sel = R16_NONE;
        cs.wr_bus_dst = BUS_NONE;
        cs.wr_idu_dst = IDU_NONE;
    endtask

    /* One clock with the current cs, then back to idle */
    task automatic step();
        @(posedge clk);
        @(negedge clk);
        idle();
    endtask

    task automatic load_wz(input logic [15:0] val);
        cs.wr_bus_dst = BUS_W; bi.data = val[15:8]; step();
        cs.wr_bus_dst = BUS_Z; bi.data = val[7:0];  step();
        m_wz = val;
    endtask

    task automatic check_addr(input addrsel_t sel, input logic [15:0] exp);
        cs.addr_sel = sel;
        #1;
        assert (bo.addr === exp)
        else $error("%s: got %h, expected %h", sel.name(), bo.addr, exp);
    endtask

    task automatic check_data(input datasel_t sel, input logic [7:0] exp);
        cs.data_sel = sel;
        #1;
        assert (bo.data === exp)
        else $error("%s: got %h, expected %h", sel.name(), bo.data, exp);
    endtask

    /* Check every pair, so a write to the wrong register is caught too */
    task automatic check_all();
        check_addr(ADR_BC, m_bc);
        check_addr(ADR_DE, m_de);
        check_addr(ADR_HL, m_hl);
        check_addr(ADR_WZ, m_wz);
        check_addr(ADR_SP, m_sp);
        check_addr(ADR_PC, m_pc);
        check_data(DAT_A, m_af[15:8]);
        check_data(DAT_F, m_af[7:0]);
    endtask

    function automatic logic same_reg(input wrr16sel_t r, input wridudst_t i);
        return (r == R16_SP && i == IDU_SP) || (r == R16_BC && i == IDU_BC) ||
               (r == R16_DE && i == IDU_DE) || (r == R16_HL && i == IDU_HL) ||
               (r == R16_PC && i == IDU_PC);
    endfunction

    /* One cycle with both write paths active */
    task automatic write_pair(input wrr16sel_t r, input wridudst_t i, input logic [15:0] val);
        logic [15:0] old_wz;
        old_wz        = m_wz;      // r16 path sees WZ from before the edge
        cs.wr_r16_sel = r;
        cs.wr_idu_dst = i;
        idu_val       = val;
        step();

        case (r)
            R16_SP:  m_sp = old_wz;
            R16_BC:  m_bc = old_wz;
            R16_DE:  m_de = old_wz;
            R16_HL:  m_hl = old_wz;
            R16_AF:  m_af = old_wz & 16'hFFF0;
            R16_PC:  m_pc = old_wz;
            default: ;
        endcase
        case (i)
            IDU_PC:  m_pc = val;
            IDU_SP:  m_sp = val;
            IDU_BC:  m_bc = val;
            IDU_DE:  m_de = val;
            IDU_HL:  m_hl = val;
            IDU_WZ:  m_wz = val;
            IDU_W:   m_wz[15:8] = val[7:0];
            default: ;
        endcase
    endtask


    /* ---- Directed tests ---- */
    logic [7:0] m_ir;

    task automatic check8(input string name, input logic [7:0] got, input logic [7:0] exp);
        assert (got === exp)
        else $error("%s: got %h, expected %h", name, got, exp);
    endtask

    task automatic test_wr_reg();
        for (int k = 0; k <= int'(WR_NONE); k++) begin
            if (wrregsel_t'(k).name() == "") continue;     // encoding gap (6: [HL] slot)
            cs.wr_reg_sel = wrregsel_t'(k);
            res           = 8'h31 + 8'(k) * 8'h13;
            case (wrregsel_t'(k))
                WR_B:    m_bc[15:8] = res;
                WR_C:    m_bc[7:0]  = res;
                WR_D:    m_de[15:8] = res;
                WR_E:    m_de[7:0]  = res;
                WR_H:    m_hl[15:8] = res;
                WR_L:    m_hl[7:0]  = res;
                WR_A:    m_af[15:8] = res;
                WR_W:    m_wz[15:8] = res;
                WR_Z:    m_wz[7:0]  = res;
                default: ;
            endcase
            step();
            check_all();
        end
    endtask

    task automatic test_ir();
        for (int k = 0; k < 8; k++) begin
            m_ir          = {2'b10, 3'(k), 3'b101};
            cs.wr_bus_dst = BUS_IR;
            bi.data       = m_ir;
            step();
            check8("ir", ir, m_ir);
            cs.op1_sel = OP_IR53;
            cs.op2_sel = OP_IR53;
            #1;
            check8("op1 IR53", op1, 8'(k));
            check8("op2 IR53", op2, 8'(k));
            check_all();
        end
    endtask

    task automatic test_pc_vector();
        for (int k = 0; k < 8; k++) begin
            cs.wr_pc_addr = 1'b1;
            cs.addr_val   = 8'(k * 8);
            m_pc          = {8'h00, cs.addr_val};
            step();
            check_all();
        end
    endtask

    /* Exhaustive: every mask against every ALU flag value, from both F states */
    task automatic test_flags();
        for (int mask = 0; mask < 16; mask++) begin
            for (int f = 0; f < 16; f++) begin
                cs.flags_mask = 4'(mask);
                flags_in      = 4'(f);
                m_af[7:4]     = (m_af[7:4] & ~4'(mask)) | (4'(f) & 4'(mask));
                step();
                check8("flags",     {4'b0, flags},     {4'b0, m_af[7:4]});
                check8("flags_out", {4'b0, flags_out}, {4'b0, m_af[7:4]});
                check_data(DAT_F, m_af[7:0]);
            end
        end
        check_all();
    endtask

    /* Give every byte its own value, so a swapped select can't pass */
    task automatic load_distinct();
        load_wz(16'hB1C2); write_pair(R16_BC, IDU_NONE, '0);
        load_wz(16'hD3E4); write_pair(R16_DE, IDU_NONE, '0);
        load_wz(16'h5667); write_pair(R16_HL, IDU_NONE, '0);
        load_wz(16'hA7F0); write_pair(R16_AF, IDU_NONE, '0);
        load_wz(16'h8899); write_pair(R16_SP, IDU_NONE, '0);
        load_wz(16'h2A3B); write_pair(R16_PC, IDU_NONE, '0);
        load_wz(16'h4C5D);
    endtask

    function automatic logic [7:0] exp_operand(input opsel_t sel);
        case (sel)
            OP_B:    return m_bc[15:8];
            OP_C:    return m_bc[7:0];
            OP_D:    return m_de[15:8];
            OP_E:    return m_de[7:0];
            OP_H:    return m_hl[15:8];
            OP_L:    return m_hl[7:0];
            OP_A:    return m_af[15:8];
            OP_W:    return m_wz[15:8];
            OP_Z:    return m_wz[7:0];
            OP_SPH:  return m_sp[15:8];
            OP_SPL:  return m_sp[7:0];
            OP_PCL:  return m_pc[7:0];
            OP_IR53: return {5'b0, m_ir[5:3]};
            OP_ADJ:  return m_wz[7] ? 8'hFF : 8'h00;     // sign of Z, extended
            OP_ADJ_OLD: return m_wz[7] ? 8'hFF : 8'h00;  // same, once Z has been stable for an M-cycle
            default: return 8'h00;
        endcase
    endfunction

    task automatic test_selects();
        load_distinct();
        step();                                              // Z stable: OP_ADJ_OLD = OP_ADJ

        /* op1 and op2 walk in opposite directions, so they differ */
        for (int k = 0; k <= int'(OP_ZERO); k++) begin
            cs.op1_sel = opsel_t'(k);
            cs.op2_sel = opsel_t'(int'(OP_ZERO) - k);
            #1;
            /* 6 is an encoding gap ([HL] slot): skip only the operand that selects it */
            if (cs.op1_sel.name() != "") check8("op1", op1, exp_operand(cs.op1_sel));
            if (cs.op2_sel.name() != "") check8("op2", op2, exp_operand(cs.op2_sel));
        end

        res = 8'h6E;
        check_data(DAT_B,    m_bc[15:8]);
        check_data(DAT_C,    m_bc[7:0]);
        check_data(DAT_D,    m_de[15:8]);
        check_data(DAT_E,    m_de[7:0]);
        check_data(DAT_H,    m_hl[15:8]);
        check_data(DAT_L,    m_hl[7:0]);
        check_data(DAT_A,    m_af[15:8]);
        check_data(DAT_F,    m_af[7:0]);
        check_data(DAT_SPH,  m_sp[15:8]);
        check_data(DAT_SPL,  m_sp[7:0]);
        check_data(DAT_PCH,  m_pc[15:8]);
        check_data(DAT_PCL,  m_pc[7:0]);
        check_data(DAT_Z,    m_wz[7:0]);
        check_data(DAT_ALU,  res);
        check_data(DAT_ZERO, 8'h00);

        check_all();
        check_addr(ADR_FF_C, {8'hFF, m_bc[7:0]});
        check_addr(ADR_FF_Z, {8'hFF, m_wz[7:0]});
        check_addr(ADR_PCH,  {8'h00, m_pc[15:8]});
        check_addr(ADR_PCL,  {8'h00, m_pc[7:0]});
        check_addr(ADR_ZERO, 16'h0000);

        for (int k = 0; k <= int'(BUS_READ); k++) begin
            cs.bus_rw = busrw_t'(k);
            #1;
            check8("bus_rw", {6'b0, bo.rw}, 8'(k));
        end
        idle();
    endtask

    task automatic check_adj(input string when_, input logic now, input logic old);
        cs.op1_sel = OP_ADJ;
        cs.op2_sel = OP_ADJ_OLD;
        #1;
        check8({"OP_ADJ ", when_},     op1, {8{now}});
        check8({"OP_ADJ_OLD ", when_}, op2, {8{old}});
        cs.op1_sel = OP_ADJ_OLD;
        cs.op2_sel = OP_ADJ;
        #1;
        check8({"OP_ADJ_OLD ", when_}, op1, {8{old}});
        check8({"OP_ADJ ", when_},     op2, {8{now}});
    endtask

    /* ADD SP,e: the ALU overwrites Z (e) with the low byte, OP_ADJ_OLD must still give the
       sign of e. All four sign pairs. (Claude) */
    task automatic test_adj();
        logic e_neg, r_neg;
        for (int k = 0; k < 4; k++) begin
            {e_neg, r_neg} = 2'(k);
            load_wz({8'h12, e_neg, 7'h15});                  // Z <- e, from the bus
            cs.wr_reg_sel = WR_Z;                            // Z <- result, from the ALU
            res           = {r_neg, 7'h2A};
            step();
            m_wz[7:0]     = res;
            check_adj("after Z is overwritten", r_neg, e_neg);

            mcycle_en = 1'b0;                                // between M-cycles: held
            repeat (3) step();
            check_adj("while mcycle_en = 0", r_neg, e_neg);
            mcycle_en = 1'b1;

            step();                                          // one M-cycle later: sign of the new Z
            check_adj("one M-cycle later", r_neg, r_neg);
        end
        idle();
        check_all();
    endtask

    /* z_sign is the sign of Z; carry is the ALU's C flag, flags_in = {Z,N,H,C} */
    task automatic test_status();
        load_wz(16'h0080); check8("z_sign", {7'b0, e_sign}, 8'h01);
        load_wz(16'hFF7F); check8("z_sign", {7'b0, e_sign}, 8'h00);
        for (int f = 0; f < 16; f++) begin
            flags_in = 4'(f);
            #1;
            check8($sformatf("carry (flags_in=%b)", flags_in),
                   {7'b0, carry}, {7'b0, flags_in[0]});
        end
        flags_in = '0;
    endtask

    /* Every write path driven while mcycle_en = 0: nothing may change for several clocks.
       Then one enabled edge: every write lands. */
    task automatic test_mcycle_en();
        logic [3:0] f_new;
        f_new = ~m_af[7:4];

        mcycle_en     = 1'b0;
        cs.wr_reg_sel = WR_B;   res      = 8'hEE;        // ALU   -> B
        cs.wr_r16_sel = R16_DE;                          // WZ    -> DE
        cs.wr_idu_dst = IDU_PC; idu_val  = 16'hBEEF;     // IDU   -> PC
        cs.wr_bus_dst = BUS_IR; bi.data  = 8'h77;        // bus   -> IR
        cs.flags_mask = 4'hF;   flags_in = f_new;        // flags -> F
        repeat (3) begin
            @(posedge clk);
            @(negedge clk);
            check_all();
            check8("ir (mcycle_en = 0)",    ir,             m_ir);
            check8("flags (mcycle_en = 0)", {4'b0, flags},  {4'b0, m_af[7:4]});
        end

        mcycle_en = 1'b1;
        step();
        m_bc[15:8] = 8'hEE;
        m_de       = m_wz;
        m_pc       = 16'hBEEF;
        m_ir       = 8'h77;
        m_af[7:4]  = f_new;
        check_all();
        check8("ir (one enabled edge)",    ir,            m_ir);
        check8("flags (one enabled edge)", {4'b0, flags}, {4'b0, m_af[7:4]});
        flags_in = '0;
    endtask

    initial begin
        int n_pairs;
        clk       = 1'b0;
        rst_n     = 1'b0;
        mcycle_en = 1'b1;
        n_pairs = 0;

        idle();
        res      = '0;
        flags_in = '0;
        bi       = '0;
        idu_val  = '0;
        {m_bc, m_de, m_hl, m_wz, m_sp, m_pc, m_af} = '0;
        m_ir     = '0;

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        check_all();

        for (int r = 0; r <= int'(R16_NONE); r++) begin
            for (int i = 0; i <= int'(IDU_NONE); i++) begin
                if (same_reg(wrr16sel_t'(r), wridudst_t'(i))) continue;
                load_wz(16'h1234 + 16'(r * 8 + i) * 16'h0111);
                write_pair(wrr16sel_t'(r), wridudst_t'(i),
                           16'hC0A5 + 16'(r * 8 + i) * 16'h0103);
                check_all();
                n_pairs++;
            end
        end

        test_mcycle_en();  $display("mcycle_en    ok");
        test_wr_reg();     $display("wr_reg_sel   ok");
        test_ir();         $display("IR / IR53    ok");
        test_pc_vector();  $display("PC vector    ok");
        test_flags();      $display("flags_mask   ok");
        test_selects();    $display("selects      ok");
        test_adj();
        /* last: $error stops the run */
        test_status();     $display("status       ok");

        if ($test$plusargs("conflict")) begin
            cs.wr_r16_sel = R16_HL;
            cs.wr_idu_dst = IDU_HL;
            step();
        end

        $display("gb_reg_file_tb: %0d pairs passed", n_pairs);
        $finish;
    end

endmodule

// Conflict checker (simulation only, Claude's example)
// DECLFILENAME: second module in this file
// SYNCASYNCNET: rst_n is async in the DUT, only sampled here to gate the assert
/* verilator lint_off DECLFILENAME */
/* verilator lint_off SYNCASYNCNET */
module gb_reg_file_chk
    import gb_cpu_pkg::*;
(
    input logic      clk,
    input logic      rst_n,
    input ctrl_sig_t cs
);
    // one bit per register
    typedef enum int { A, F, B, C, D, E, H, L, W, Z, SP, PC, NREG } reg_idx_t;
    logic [NREG-1:0] r16_m, idu_m;

    always_comb begin
        r16_m = '0;
        unique case (cs.wr_r16_sel)
            R16_SP: r16_m[SP] = 1'b1;
            R16_BC: begin r16_m[B] = 1'b1; r16_m[C] = 1'b1; end
            R16_DE: begin r16_m[D] = 1'b1; r16_m[E] = 1'b1; end
            R16_HL: begin r16_m[H] = 1'b1; r16_m[L] = 1'b1; end
            R16_AF: begin r16_m[A] = 1'b1; r16_m[F] = 1'b1; end
            R16_PC: r16_m[PC] = 1'b1;
            default: ;
        endcase

        idu_m = '0;
        unique case (cs.wr_idu_dst)
            IDU_PC: idu_m[PC] = 1'b1;
            IDU_SP: idu_m[SP] = 1'b1;
            IDU_BC: begin idu_m[B] = 1'b1; idu_m[C] = 1'b1; end
            IDU_DE: begin idu_m[D] = 1'b1; idu_m[E] = 1'b1; end
            IDU_HL: begin idu_m[H] = 1'b1; idu_m[L] = 1'b1; end
            IDU_WZ: begin idu_m[W] = 1'b1; idu_m[Z] = 1'b1; end
            IDU_W:  idu_m[W] = 1'b1;
            default: ;
        endcase
    end

    always_ff @(posedge clk)
        if (rst_n)
            assert ((r16_m & idu_m) == '0)
            else $error("regfile conflict: wr_r16_sel=%s and wr_idu_dst=%s write the same register",
                        cs.wr_r16_sel.name(), cs.wr_idu_dst.name());
endmodule

// attaches the checker inside every gb_reg_file instance
bind gb_reg_file gb_reg_file_chk u_chk (.clk(clk), .rst_n(rst_n), .cs(cs));
/* verilator lint_on DECLFILENAME */
/* verilator lint_on SYNCASYNCNET */

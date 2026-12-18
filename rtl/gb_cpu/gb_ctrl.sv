
module gb_ctrl 
    import gb_cpu_pkg::*;
(
    /* Clock & Reset */
    input logic clk,
    input logic rst_n,

    /* M-Cycle Enable */
    input logic mcycle_en,

    /* Register File Conrol Signals */
    output ctrl_sig_t cs,

    /* Register File Status Signals */
    input logic [7:0] ir,
    input logic [3:0] flags,

    /* IDU */
    output iduop_t idu_op,

    /* IRQ */
    input  logic [4:0] irq_req,
    output logic [4:0] irq_ack,

    /* ALU */
    output logic [ALU_OP_WIDTH-1:0] alu_op
);
    logic cb_mode;
    logic fetch;
    dec_sig_t d;
    logic [3:0] m_step, m_step_next;


    gb_decode u_decode (
        .ir(ir),
        .cb_mode(cb_mode),
        .d(d)
    );

    /* TODO */
    assign cb_mode = '0;
    assign irq_ack = '0; 

    always_comb begin
        
        /* Default */
        cs.addr_sel       = ADR_ZERO;
        cs.data_sel       = DAT_ZERO;
        cs.op1_sel        = OP_ZERO;
        cs.op2_sel        = OP_ZERO;
        cs.wr_reg_sel     = WR_NONE;
        cs.wr_bus_dst     = BUS_NONE;
        cs.flags_mask     = '0;
        cs.bus_rw         = BUS_IDLE;
        cs.wr_r16_sel     = R16_NONE;
        cs.wr_pc_addr     = '0;
        cs.wr_idu_dst     = IDU_NONE;
        cs.addr_val       = '0;
        cs.cb_mode        = '0;
        alu_op            = ALU_ADD;
        idu_op            = IDU_OP_OFF;
        m_step_next       = '0;
        fetch             = '0;



    
        unique case (d.opcode) 

            OP_NOP: fetch = 1'b1;

            // ALU 8-bits (including LD r8, r8)
            OP_ALU8: begin
                alu_op         = d.alu_op;
                cs.op1_sel     = d.src1_r8;
                cs.op2_sel     = d.src2_r8;
                cs.wr_reg_sel  = d.dst_r8;
                cs.flags_mask  = d.flags_mask;
                fetch          = 1'b1;
            end

            // ALU 8-bits (indirect HL)
            OP_ALU8_HL: begin
                if (m_step == '0) begin                   // Z <- mem[HL]
                    cs.addr_sel   = ADR_HL;
                    cs.wr_bus_dst = BUS_Z;
                    cs.bus_rw     = BUS_READ;
                    m_step_next   = 4'b1;

                end else begin
                    alu_op        = d.alu_op;
                    cs.wr_reg_sel = d.dst_r8;
                    cs.op1_sel    = d.src1_r8;
                    cs.op2_sel    = OP_Z;
                    cs.flags_mask = d.flags_mask;
                    m_step_next   = '0;
                    fetch         = 1'b1;
                end
            end

            OP_ALU_IMM:
                if (m_step == '0) begin                   // Z <- mem[PC], PC <- PC + 1
                    cs.addr_sel   = ADR_PC;
                    cs.wr_bus_dst = BUS_Z;
                    cs.bus_rw     = BUS_READ;
                    cs.wr_idu_dst = IDU_PC;
                    idu_op        = IDU_OP_INC;
                    m_step_next   = 4'b1;

                end else begin                           // r8 <- Z, Fetch
                    alu_op        = d.alu_op;
                    cs.wr_reg_sel = d.dst_r8;
                    cs.op1_sel    = d.src1_r8;
                    cs.op2_sel    = OP_Z;
                    cs.flags_mask = d.flags_mask;
                    m_step_next   = '0;
                    fetch         = 1'b1;
                end

            OP_LD_HL_R8: begin
                if (m_step == '0) begin                   // mem[HL] <- r8
                    cs.addr_sel   = ADR_HL;
                    cs.data_sel   = datasel_t'(d.src2_r8);
                    cs.bus_rw     = BUS_WRITE;
                    m_step_next   = 4'b1;

                end else begin
                    fetch         = 1'b1;
                end
            end

            OP_LD_R8_HL: begin
                if (m_step == '0) begin                     // Z <- mem[HL]
                    cs.addr_sel   = ADR_HL;
                    cs.bus_rw     = BUS_READ;
                    cs.wr_bus_dst = BUS_Z;
                    m_step_next   = 4'b1;

                end else begin                              // r8 <- Z
                    fetch         = 1'b1;
                    cs.wr_reg_sel = d.dst_r8;
                    cs.op1_sel    = OP_Z;
                    cs.flags_mask = d.flags_mask;
                    m_step_next   = '0;
                    fetch         = 1'b1;
                end
            end


            OP_HALT: fetch = 1'b1;       // TODO


            default : assert(0) $error("invalid family: %h", d.opcode);
        endcase

        /* Fetch on last mcycle */
        if (fetch == 1'b1) begin
            // Fetch Next Instruction
            cs.addr_sel   = ADR_PC;
            cs.wr_bus_dst = BUS_IR;
            cs.wr_idu_dst = IDU_PC;
            idu_op        = IDU_OP_INC;
            cs.bus_rw     = BUS_READ;
        end
    end 


    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_step <= '0;
        end else if (mcycle_en) begin
            m_step <= m_step_next;
        end
    end


endmodule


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
    output aluop_t alu_op
);
    logic cb_mode, cb_mode_next, do_fetch, do_alu, ime, ime_next;
    logic in_irq, in_irq_next, do_load_im8, do_load_im16, cond_ok;
    addrsel_t fetch_addr;
    dec_sig_t d;
    logic [3:0] m_step, m_step_next;
    opcode_t opcode;


    gb_decode u_gb_decode (
        .ir(ir),
        .cb_mode(cb_mode),
        .d(d)
    );

    assign opcode = in_irq ? OP_IRQ : d.opcode;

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
        cs.clr_z          = '0;
        alu_op            = ALU_ADD;
        idu_op            = IDU_OP_OFF;
        m_step_next       = '0;
        do_fetch          = '0;
        do_alu            = '0;
        ime_next          = ime;
        irq_ack           = '0;
        in_irq_next       = in_irq;
        do_load_im8       = '0;
        do_load_im16      = '0;
        fetch_addr        = ADR_PC;
        cb_mode_next      = cb_mode;

        unique case (opcode) 
            OP_IRQ: begin
                unique case (m_step)
                    4'd0: m_step_next   = 4'd1;     // NOP
                    4'd1: begin                     // SP <- SP - 1
                        cs.addr_sel   = ADR_SP;
                        idu_op        = IDU_OP_DEC;
                        cs.wr_idu_dst = IDU_SP;
                        m_step_next   = 4'd2;
                    end
                    4'd2: begin                     // SP <- SP - 1, mem[SP] <- pch
                        cs.addr_sel   = ADR_SP;
                        cs.data_sel   = DAT_PCH;
                        cs.bus_rw     = BUS_WRITE;
                        idu_op        = IDU_OP_DEC;
                        cs.wr_idu_dst = IDU_SP;
                        m_step_next   = 4'd3;
                    end
                    4'd3: begin                     // SP <- SP, mem[SP] <- pcl, PC <- addr_val
                        cs.addr_sel   = ADR_SP;
                        cs.data_sel   = DAT_PCL;
                        cs.bus_rw     = BUS_WRITE;
                        idu_op        = IDU_OP_OFF;
                        cs.wr_idu_dst = IDU_SP;

                        cs.wr_pc_addr = 1'b1;
                        priority casez (irq_req)
                            5'b????1: begin 
                                cs.addr_val = 8'h40;
                                irq_ack[0]  = 1'b1;
                            end
                            5'b???10: begin 
                                cs.addr_val = 8'h48;
                                irq_ack[1]  = 1'b1;
                            end
                            5'b??100: begin 
                                cs.addr_val = 8'h50;
                                irq_ack[2]  = 1'b1;
                            end
                            5'b?1000: begin 
                                cs.addr_val = 8'h58;
                                irq_ack[3]  = 1'b1;
                            end
                            5'b10000: begin 
                                cs.addr_val = 8'h60;
                                irq_ack[4]  = 1'b1;
                            end
                            default: assert(0) else $error("invalid irq: %h", irq_req);
                        endcase
                        m_step_next   = 4'd4;
                    end
                    4'd4: begin
                        do_fetch = 1;
                        in_irq_next = '0;
                    end
                    default: assert(0) else $error ("wrong value of m_step: %d", m_step);
                endcase
            end 

            OP_NOP: do_fetch = 1'b1;

            // ALU 8-bits (including LD r8, r8)
            OP_ALU8: begin                          // r8 <- r8 op r8, Fetch
                cb_mode_next = 1'b0;                // clear if it was a cb prefixed instruction
                do_alu       = 1'b1;
                do_fetch     = 1'b1;
            end

            // ALU 8-bits (indirect addressing)
            OP_ALU8_MEM: begin
                if (m_step == '0) begin                   // Z <- mem[r16mem], r16mem <- r16mem idu_op 1
                    cs.addr_sel   = d.addr_sel;
                    cs.wr_idu_dst = d.wr_idu_dst;
                    cs.bus_rw     = BUS_READ;
                    cs.wr_bus_dst = BUS_Z;     
                    idu_op        = d.idu_op;
                    m_step_next   = 4'b1;

                end else begin                            // Alu, Fetch
                    cb_mode_next  = 1'b0;                 // clear if it was a cb prefixed instruction
                    do_alu        = 1'b1;
                    do_fetch      = 1'b1;
                end
            end

            OP_ALU8_MEM_2_MEM: begin
                unique case (m_step)
                    4'd0: begin                          // Z <- mem[r16]
                        cs.addr_sel   = d.addr_sel;
                        cs.bus_rw     = BUS_READ;
                        cs.wr_bus_dst = BUS_Z;
                        m_step_next   = 4'd1;
                    end        
                    4'd1: begin                          // mem[r16] <- Z op src2
                        cs.addr_sel   = d.addr_sel;
                        do_alu        = 1'b1;
                        cs.data_sel   = DAT_ALU;
                        cs.bus_rw     = BUS_WRITE;
                        m_step_next   = 4'd2;
                    end
                    4'd2: begin
                        cb_mode_next = 1'b0;                // clear if it was a cb prefixed instruction
                        do_fetch    = 1'b1;
                    end
                    default: assert(0) else $error ("wrong value of m_step: %d", m_step);
                endcase
            end

            OP_ALU_IM8: begin
                if (m_step == '0) begin                   // Z <- mem[PC], PC <- PC + 1
                    do_load_im8   = 1'b1;
                    m_step_next   = 4'b1;

                end else begin                           // Alu, Fetch
                    do_alu        = 1'b1;
                    do_fetch      = 1'b1;
                end
            end

            OP_LD_HL_IM8: 
                unique case (m_step)                     // Z <- mem[PC], PC <- PC + 1
                    4'd0: begin
                        do_load_im8   = 1'b1;
                        m_step_next   = 4'd1;
                    end
                    
                    4'd1: begin                           // mem[HL] <- Z
                        cs.addr_sel   = ADR_HL;
                        cs.data_sel   = DAT_Z;
                        cs.bus_rw     = BUS_WRITE;
                        m_step_next   = 4'd2;
                    end

                    4'd2: begin                           // Fetch
                        do_fetch = 1'b1;
                    end
                    default: assert(0) else $error ("wrong value of m_step: %d", m_step);
                endcase

            OP_LD_MEM_R8: begin
                if (m_step == '0) begin                   // mem[r16mem] <- r8
                    cs.addr_sel   = d.addr_sel;
                    cs.wr_idu_dst = d.wr_idu_dst;
                    cs.data_sel   = d.data_lo;
                    cs.bus_rw     = BUS_WRITE;
                    idu_op        = d.idu_op;
                    m_step_next   = 4'b1;

                end else begin                            // Fetch
                    do_fetch      = 1'b1;
                end
            end

            OP_LDH_A_MEM_IM8:                             // ldh A, [im8]
                unique case (m_step)
                    4'd0: begin                           // Z <- mem[PC], PC <- PC + 1
                        do_load_im8 = 1'b1;
                        m_step_next = 4'b1;
                    end

                    4'd1: begin
                        cs.addr_sel   = ADR_FF_Z;         // Z <- mem[FF00+Z]
                        cs.wr_bus_dst = BUS_Z;
                        cs.bus_rw     = BUS_READ;
                        m_step_next   = 4'd2;
                    end

                    4'd2: begin
                        do_alu   = 1'b1;
                        do_fetch = 1'b1;
                    end
                    default: assert(0) else $error ("wrong value of m_step: %d", m_step);
                endcase
            
            OP_LDH_MEM_IM8_A: begin                       // ldh [im8], A
                unique case (m_step)
                    4'd0: begin                           // Z <- mem[PC], PC <- PC + 1
                        do_load_im8 = 1'b1;
                        m_step_next = 4'b1;
                    end

                    4'd1: begin
                        cs.addr_sel   = ADR_FF_Z;         // mem[FF00+Z] <- A
                        cs.data_sel   = DAT_A;
                        cs.bus_rw     = BUS_WRITE;
                        m_step_next   = 4'd2;
                    end

                    4'd2: begin
                        do_fetch = 1'b1;
                    end
                    default: assert(0) else $error ("wrong value of m_step: %d", m_step);
                endcase
            end
            
            OP_LD_A_MEM_IM16:  begin                      // ld A, [im16]
                unique case (m_step)
                    4'd0: begin                           // Z <- mem[PC], PC <- PC + 1
                        do_load_im8 = 1'b1;
                        m_step_next = 4'b1;
                    end

                    4'd1: begin                            // W <- mem[PC], PC <- PC + 1
                        do_load_im16 = 1'b1;
                        m_step_next  = 4'd2;
                    end

                    4'd2: begin                            // Z <- mem[WZ]
                        cs.addr_sel   = ADR_WZ;  
                        cs.wr_bus_dst = BUS_Z;
                        cs.bus_rw     = BUS_READ;
                        m_step_next   = 4'd3;
                    end

                    4'd3: begin                            // ALU, Fetch
                        do_alu   = 1'b1;
                        do_fetch = 1'b1;
                    end
                    default: assert(0) else $error ("wrong value of m_step: %d", m_step);
                endcase
            end
            
            OP_LD_MEM_IM16_A: begin                       // ld [im16], A
                unique case (m_step)
                    4'd0: begin                           // Z <- mem[PC], PC <- PC + 1
                        do_load_im8 = 1'b1;
                        m_step_next = 4'b1;
                    end

                    4'd1: begin                            // W <- mem[PC], PC <- PC + 1
                        do_load_im16 = 1'b1;
                        m_step_next  = 4'd2;
                    end

                    4'd2: begin                            // mem[WZ] <- A
                        cs.addr_sel   = ADR_WZ;  
                        cs.data_sel   = DAT_A;
                        cs.bus_rw     = BUS_WRITE;
                        m_step_next   = 4'd3;
                    end

                    4'd3: begin
                        do_fetch = 1'b1;
                    end
                    default: assert(0) else $error ("wrong value of m_step: %d", m_step);
                endcase
            end

            OP_LD_R16_IM16:                           // ld r16, im16
                unique case (m_step)
                    4'd0: begin                       // Z <- mem[PC], PC <- PC + 1
                        do_load_im8 = 1'b1;
                        m_step_next = 4'd1;
                    end
                    4'd1: begin                       // W <- mem[PC], PC <- PC + 1
                        do_load_im16 = 1'b1;
                        m_step_next  = 4'd2;
                    end
                    4'd2: begin                       // r16 <- WZ, Fetch
                        cs.wr_r16_sel = d.dst_r16;
                        do_fetch      = 1'b1;
                    end
                    default : assert(0) else $error("wrong value of m_step: %d", m_step);
                endcase

            OP_LD_R16_IDU:                           
                if (m_step == 0) begin                // r16 <- r16 idu_op 1
                    cs.addr_sel   = d.addr_sel;
                    cs.wr_idu_dst = d.wr_idu_dst;
                    idu_op        = d.idu_op;
                    m_step_next   = 4'd1;
                end else 
                    do_fetch = 1'b1;

            OP_LD_MEM_IM16_SP: 
                unique case (m_step)
                    4'd0: begin                       // Z <- mem[PC], PC <- PC + 1
                        do_load_im8 = 1'b1;
                        m_step_next = 4'd1;
                    end
                    4'd1: begin                       // W <- mem[PC], PC <- PC + 1
                        do_load_im16 = 1'b1;
                        m_step_next  = 4'd2;
                    end
                    4'd2: begin                       // mem[WZ] <- SPL, WZ <- WZ + 1
                        cs.addr_sel   = ADR_WZ;
                        cs.data_sel   = DAT_SPL;
                        cs.wr_idu_dst = IDU_WZ;
                        cs.bus_rw     = BUS_WRITE;
                        idu_op        = IDU_OP_INC;
                        m_step_next   = 4'd3;
                    end
                    4'd3: begin                       // mem[WZ] <- SPH
                        cs.addr_sel   = ADR_WZ;
                        cs.data_sel   = DAT_SPH;
                        cs.bus_rw     = BUS_WRITE;
                        m_step_next   = 4'd4;
                    end
                    4'd4: do_fetch      = 1'b1;
                    default : assert(0) else $error("wrong value of m_step: %d", m_step);
                endcase

            OP_PUSH:
                unique case (m_step)
                    4'd0: begin                       // SP <- SP - 1 
                        cs.addr_sel   = ADR_SP;
                        cs.wr_idu_dst = IDU_SP;
                        idu_op        = IDU_OP_DEC;
                        m_step_next   = 4'd1;
                    end
                    4'd1: begin                       // mem[SP] <- msb(r16), SP <- SP - 1 
                        cs.addr_sel   = ADR_SP;
                        cs.wr_idu_dst = IDU_SP;
                        cs.data_sel   = d.data_hi;
                        cs.bus_rw     = BUS_WRITE;
                        idu_op        = IDU_OP_DEC;
                        m_step_next   = 4'd2;
                    end
                    4'd2: begin                       // mem[SP] <- lsb(r16)
                        cs.addr_sel   = ADR_SP;
                        cs.data_sel   = d.data_lo;
                        cs.bus_rw     = BUS_WRITE;
                        m_step_next   = 4'd3;
                    end
                    4'd3: do_fetch      = 1'b1;       
                    default : assert(0) else $error("wrong value of m_step: %d", m_step);
                endcase

            OP_POP:
                unique case (m_step)
                    4'd0: begin                       // Z <- mem[SP], SP <- SP + 1 
                        cs.addr_sel   = ADR_SP;
                        cs.wr_bus_dst = BUS_Z;
                        cs.bus_rw     = BUS_READ;
                        cs.wr_idu_dst = IDU_SP;
                        idu_op        = IDU_OP_INC;
                        m_step_next   = 4'd1;
                    end
                    4'd1: begin                       // W <- mem[SP], SP <- SP + 1 
                        cs.addr_sel   = ADR_SP;
                        cs.wr_bus_dst = BUS_W;
                        cs.bus_rw     = BUS_READ;
                        cs.wr_idu_dst = IDU_SP;
                        idu_op        = IDU_OP_INC;
                        m_step_next   = 4'd2;
                    end
                    4'd2: begin                       // r16 <- WZ, Fetch
                        cs.wr_r16_sel = d.dst_r16;
                        do_fetch      = 1'b1;  
                    end
                    default : assert(0) else $error("wrong value of m_step: %d", m_step);
                endcase

            OP_LD_HL_SP_E:
                unique case (m_step)
                    4'd0: begin                       // Z <- mem[PC], PC <- PC + 1 
                        do_load_im8   = 1'b1;
                        m_step_next   = 4'd1;
                    end
                    4'd1: begin                       // L <- SPL + Z
                        cs.addr_sel   = ADR_ZERO;
                        alu_op        = ALU_ADD;
                        cs.wr_reg_sel = WR_L;
                        cs.op1_sel    = OP_SPL;
                        cs.op2_sel    = OP_Z;
                        cs.flags_mask = 4'b1111;
                        m_step_next   = 4'd2;
                    end                               // H <- SPH +c ADJ, Fetch
                    4'd2: begin                       
                        do_alu        = 1'b1;
                        do_fetch      = 1'b1;  
                    end
                    default : assert(0) else $error("wrong value of m_step: %d", m_step);
                endcase

            OP_ADD_HL_R16:
                if (m_step == 0) begin            // L <- L + lsb(r16)
                    cs.addr_sel   = ADR_ZERO;     // addr bus value, as in Gekkio
                    alu_op        = ALU_ADD;      
                    cs.wr_reg_sel = WR_L;
                    cs.op1_sel    = OP_L;
                    cs.op2_sel    = d.src2_r8;
                    cs.flags_mask = 4'b0111;
                    m_step_next   = 4'd1;
                end else begin                   // H <- H +c msb(r16)
                    alu_op        = ALU_ADC;
                    cs.wr_reg_sel = WR_H;
                    cs.op1_sel    = OP_H;
                    cs.op2_sel    = d.src1_r8;
                    cs.flags_mask = 4'b0111;
                    do_fetch      = 1'b1;  
                end        

            OP_ADD_SP_IM8:
                unique case (m_step)
                    4'd0: begin                       // Z <- mem[PC], PC <- PC + 1 
                        do_load_im8   = 1'b1;
                        m_step_next   = 4'd1;
                    end
                    4'd1: begin                       // Z <- SPL + Z
                        cs.addr_sel   = ADR_ZERO;     // addr bus value, as in Gekkio
                        alu_op        = ALU_ADD;
                        cs.data_sel   = DAT_ALU;      // data bus value, as in Gekkio
                        cs.wr_reg_sel = WR_Z;
                        cs.op1_sel    = OP_SPL;
                        cs.op2_sel    = OP_Z;
                        cs.flags_mask = 4'b1111;
                        m_step_next   = 4'd2;
                    end                               
                    4'd2: begin                       // W <- SPH +c ADJ   
                        cs.data_sel   = DAT_ALU;      // data bus value, as in Gekkio
                        do_alu        = 1'b1;
                        m_step_next   = 4'd3;
                    end                       
                    4'd3: begin                       // SP <- WZ
                        cs.wr_r16_sel = R16_SP;
                        do_fetch      = 1'b1;  
                    end
                    default : assert(0) else $error("wrong value of m_step: %d", m_step);
                endcase                   

            OP_JP_IM16:                              // jp im16
                unique case (m_step)
                    4'd0: begin                      // Z <- lsb(im16), PC <- PC + 1
                        do_load_im8 = 1'b1;
                        m_step_next = 4'd1;
                    end
                    4'd1: begin                      // W <- msb(im16), PC <- PC + 1
                        do_load_im16 = 1'b1;
                        m_step_next  = 4'd2;
                    end
                    4'd2: begin                      
                        if (cond_ok) begin           // cond ok: PC <- WZ
                            cs.addr_sel   = ADR_ZERO;
                            cs.wr_r16_sel = R16_PC;
                            m_step_next   = 4'd3;
                        end else begin               // cond nok: PC <- PC + 1
                            do_fetch = 1'b1;
                        end
                    end
                    4'd3: do_fetch = 1'b1;
                    default : assert(0) else $error("wrong value of m_step: %d", m_step);
                endcase

            OP_JP_HL: begin                        // jp hl
                fetch_addr = ADR_HL;
                do_fetch   = 1'b1;
            end

            OP_JR_IM8:  begin
                unique case (m_step)
                    4'd0: begin                           // Z <- im8, PC <- PC + 1
                        do_load_im8 = 1'b1;
                        m_step_next = 4'd1;
                    end
                    4'd1: begin
                        if (cond_ok) begin                // W <- adj PCH (IDU), Z <- PCL + Z
                            cs.addr_sel   = ADR_PCH;  
                            cs.data_sel   = DAT_ALU;
                            cs.wr_idu_dst = IDU_W;
                            cs.op1_sel    = OP_PCL;
                            cs.op2_sel    = OP_Z;
                            cs.wr_reg_sel = WR_Z;
                            idu_op        = IDU_OP_ADJ;
                            alu_op        = ALU_ADD;
                            m_step_next   = 4'd2;
                        end else begin
                            do_fetch = 1'b1;
                        end
                    end
                    4'd2: begin
                        fetch_addr = ADR_WZ;
                        do_fetch   = 1'b1;
                    end
                    default : assert(0) else $error("wrong value of m_step: %d", m_step);
                endcase
            end

            OP_CALL_IM16:
                unique case (m_step)
                    4'd0: begin                       // Z <- lsb(im16), PC <- PC + 1
                        do_load_im8 = 1'b1;
                        m_step_next = 4'd1;
                    end
                    4'd1: begin                       // W <- msb(im16), PC <- PC + 1
                        do_load_im16 = 1'b1;
                        m_step_next  = 4'd2;
                    end
                    4'd2: begin                      
                        if (cond_ok) begin            // cond ok: SP <- SP - 1
                            cs.addr_sel   = ADR_SP;
                            cs.wr_idu_dst = IDU_SP;
                            idu_op        = IDU_OP_DEC;
                            m_step_next   = 4'd3;
                        end else begin                // cond nok: fetch next instruction
                            do_fetch = 1'b1;
                        end
                    end
                    4'd3: begin                       // mem[SP] <- PCH, SP <- SP - 1
                        cs.data_sel   = DAT_PCH;
                        cs.addr_sel   = ADR_SP;
                        cs.wr_idu_dst = IDU_SP;
                        cs.bus_rw     = BUS_WRITE;
                        idu_op        = IDU_OP_DEC;
                        m_step_next   = 4'd4;
                    end
                    4'd4: begin                       // mem[SP] <- PCL, PC <- WZ
                        cs.data_sel   = DAT_PCL;
                        cs.addr_sel   = ADR_SP;
                        cs.bus_rw     = BUS_WRITE;
                        cs.wr_r16_sel = R16_PC;
                        m_step_next   = 4'd5;
                    end
                    4'd5: do_fetch = 1'b1;
                    default : assert(0) else $error("wrong value of m_step: %d", m_step);
                endcase

            OP_RET_RETI:
                unique case (m_step)
                    4'd0: begin                       // Z <- mem[SP], SP <- SP + 1 
                        cs.addr_sel   = ADR_SP;
                        cs.wr_bus_dst = BUS_Z;
                        cs.bus_rw     = BUS_READ;
                        cs.wr_idu_dst = IDU_SP;
                        idu_op        = IDU_OP_INC;
                        m_step_next   = 4'd1;
                    end
                    4'd1: begin                       // W <- mem[SP], SP <- SP + 1 
                        cs.addr_sel   = ADR_SP;
                        cs.wr_bus_dst = BUS_W;
                        cs.bus_rw     = BUS_READ;
                        cs.wr_idu_dst = IDU_SP;
                        idu_op        = IDU_OP_INC;
                        m_step_next   = 4'd2;
                    end
                    4'd2: begin                       // PC <- WZ
                        cs.addr_sel   = ADR_ZERO;     // addr bus value, as in Gekkio
                        cs.wr_r16_sel = R16_PC;
                        ime_next      = (d.set_ime) ? 1'b1 : ime;  // set ime if reti
                        m_step_next   = 4'd3;
                    end
                    4'd3: begin 
                        do_fetch    = 1'b1; 
                    end 
                    default : assert(0) else $error("wrong value of m_step: %d", m_step);
                endcase

            OP_RET_CC:
                unique case (m_step)
                    4'd0: begin
                        cs.addr_sel = ADR_ZERO;       // addr bus value, as in Gekkio
                        m_step_next = 4'd1;
                    end
                    4'd1: begin                       // cond ok: Z <- mem[SP], SP <- SP + 1
                        if (cond_ok) begin
                            cs.addr_sel   = ADR_SP;
                            cs.wr_bus_dst = BUS_Z;
                            cs.bus_rw     = BUS_READ;
                            cs.wr_idu_dst = IDU_SP;
                            idu_op        = IDU_OP_INC;
                            m_step_next   = 4'd2;
                        end else begin                // cond nok: fetch next instruction
                            do_fetch = 1'b1;
                        end
                    end
                    4'd2: begin                       // W <- mem[SP], SP <- SP + 1 
                        cs.addr_sel   = ADR_SP;
                        cs.wr_bus_dst = BUS_W;
                        cs.bus_rw     = BUS_READ;
                        cs.wr_idu_dst = IDU_SP;
                        idu_op        = IDU_OP_INC;
                        m_step_next   = 4'd3;
                    end
                    4'd3: begin                       // PC <- WZ
                        cs.addr_sel   = ADR_ZERO;     // addr bus value, as in Gekkio
                        cs.wr_r16_sel = R16_PC;
                        m_step_next   = 4'd4;
                    end
                    4'd4: begin 
                        do_fetch    = 1'b1; 
                    end 
                    default : assert(0) else $error("wrong value of m_step: %d", m_step);
                endcase

            OP_RST:
                unique case (m_step)
                    4'd0: begin                      
                        cs.addr_sel   = ADR_SP;
                        cs.wr_idu_dst = IDU_SP;
                        idu_op        = IDU_OP_DEC;
                        m_step_next   = 4'd1;
                    end
                    4'd1: begin                       // mem[SP] <- PCH, SP <- SP - 1
                        cs.data_sel   = DAT_PCH;
                        cs.addr_sel   = ADR_SP;
                        cs.wr_idu_dst = IDU_SP;
                        cs.bus_rw     = BUS_WRITE;
                        idu_op        = IDU_OP_DEC;
                        m_step_next   = 4'd2;
                    end
                    4'd2: begin                       // mem[SP] <- PCL, PC <- addr_val
                        cs.data_sel   = DAT_PCL;
                        cs.addr_sel   = ADR_SP;
                        cs.bus_rw     = BUS_WRITE;
                        cs.addr_val   = d.addr_val;
                        cs.wr_pc_addr = 1'b1;
                        m_step_next   = 4'd3;
                    end
                    4'd3: do_fetch = 1'b1;
                    default : assert(0) else $error("wrong value of m_step: %d", m_step);
                endcase

            OP_CB_PREFIX: begin
                cb_mode_next  = 1'b1;
                do_fetch      = 1'b1;
            end

            OP_EI: begin
                ime_next = 1'b1;
                do_fetch = 1'b1;
            end

            OP_DI: begin
                ime_next = 1'b0;
                do_fetch = 1'b1;
            end

            OP_HALT: begin
                if(|irq_req) do_fetch = 1'b1;         // stop and do not fetch until a irq is received
            end   
            
            OP_STOP: begin                            // placeholder until joypad is implemented
                do_fetch = 1'b1;       
                assert (0) else $error("stop instruction not handled.");
            end

            default : assert(0) else $error("invalid family: %h", d.opcode);
        endcase

        /* ALU operation requested */
        if (do_alu) begin
            alu_op        = d.alu_op;
            cs.wr_reg_sel = d.dst_r8;
            cs.op1_sel    = d.src1_r8;
            cs.op2_sel    = d.src2_r8;
            cs.clr_z      = d.clr_z;
            cs.flags_mask = d.flags_mask;
        end

        /* Load Im8 or Im16requested */
        if (do_load_im8 || do_load_im16) begin
            cs.addr_sel   = ADR_PC;
            cs.wr_idu_dst = IDU_PC;
            idu_op        = IDU_OP_INC;
            cs.bus_rw     = BUS_READ;
            cs.wr_bus_dst = (do_load_im8) ? BUS_Z : BUS_W;
        end

        /* Fetch requested */
        if (do_fetch) begin
            if (|irq_req && ime && (opcode != OP_DI) && (!cb_mode_next)) begin     // dispatch irq begins if IME is set but not if DI is executed.
                in_irq_next = 1'b1;
                ime_next = 1'b0;
                cs.addr_sel   = fetch_addr;                     // prepare pc for after the interrupt handling if not equal to itself     
                cs.wr_idu_dst = IDU_PC;                 
            end else begin
                // Fetch Next Instruction
                cs.wr_bus_dst = BUS_IR;
                cs.wr_idu_dst = IDU_PC;
                idu_op        = IDU_OP_INC;
                cs.bus_rw     = BUS_READ;
                cs.addr_sel   = fetch_addr;
            end
        end 
    end 

    /* Jump Condition Evaluation */
    always_comb begin
        unique case (d.cond_sel)
            CC_ALWAYS: cond_ok = 1'b1;
            CC_NZ:     cond_ok = ~flags[3];
            CC_Z:      cond_ok = flags[3];
            CC_NC:     cond_ok = ~flags[0];
            CC_C:      cond_ok = flags[0];
            default:   begin cond_ok = 'x; assert(0) else $error("invalid cond_sel: %d", d.cond_sel); end
        endcase
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_step       <= '0;
            in_irq       <= '0;
            ime          <= '0;
            cb_mode      <= '0;
        end else if (mcycle_en) begin
            m_step       <= m_step_next;
            in_irq       <= in_irq_next;
            ime          <= ime_next;
            cb_mode      <= cb_mode_next;
        end
    end


endmodule

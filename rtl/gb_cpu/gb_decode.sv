
module gb_decode
    import gb_cpu_pkg::*;
(
    input  logic [7:0] ir,
    input  logic       cb_mode,
    output dec_sig_t   d
);

    always_comb begin
        d.src1_r8 = OP_ZERO;
        d.src2_r8 = OP_ZERO;
        d.dst_r8 = WR_NONE;
        d.alu_op = ALU_ADD;
        d.flags_mask = '0;
        d.opcode = OP_NOP;
        d.clr_z = '0;
        d.addr_sel = ADR_ZERO;
        d.idu_op = IDU_OP_OFF;
        d.wr_idu_dst = IDU_NONE;
        d.dst_r16 = R16_NONE;
        d.data_hi = DAT_ZERO;
        d.data_lo = DAT_ZERO;
        d.cond_sel = CC_ALWAYS;
        d.set_ime  = '0;
        d.addr_val = '0;


        /*** Non-CB Prefix ***/
        if (!cb_mode)
            unique casez(ir) 
                /* Block 0 */
                8'b0:                                       // NOP
                    d.opcode = OP_NOP;
                
                8'b00??0001: begin                         // ld r16, imm16
                    d.dst_r16 = wrr16sel_t'(ir[5:4]);
                    d.opcode  = OP_LD_R16_IM16;
                end

                8'b00???010: begin                       // ld A, [rr] / ld [rr], A
                    unique case (ir[5:4])
                        2'd0: d.addr_sel = ADR_BC;
                        2'd1: d.addr_sel = ADR_DE;
                        2'd2: begin
                            d.addr_sel   = ADR_HL;
                            d.idu_op     = IDU_OP_INC;
                            d.wr_idu_dst = IDU_HL;
                        end
                        2'd3: begin
                            d.addr_sel   = ADR_HL;
                            d.idu_op     = IDU_OP_DEC;
                            d.wr_idu_dst = IDU_HL;
                        end
                    endcase

                    if (ir[3]) begin                     // ld A, [rr]
                        d.src2_r8 = OP_Z;
                        d.dst_r8 = WR_A;
                        d.opcode = OP_ALU8_MEM;
                    end else begin                      // ld [rr], A
                        d.data_lo = DAT_A;
                        d.opcode  = OP_LD_MEM_R8;
                    end
                end

                8'b00001000: d.opcode = OP_LD_MEM_IM16_SP;           // ld [im16], sp
                   
                8'b00???011: begin                                   // inc/dec r16
                    d.opcode     = OP_LD_R16_IDU;
                    d.addr_sel   = addrsel_t'(ir[5:4]);
                    d.wr_idu_dst = wridudst_t'(ir[5:4]);

                    if (ir[3]) begin
                        d.idu_op = IDU_OP_DEC;
                    end else begin
                        d.idu_op = IDU_OP_INC;
                    end
                end

                8'b00??1001: begin                                   // add hl, r16
                    d.opcode     = OP_ADD_HL_R16;
                    
                    unique case(ir[5:4])
                        2'd0: begin
                            d.src1_r8 = OP_B;
                            d.src2_r8 = OP_C;
                        end
                        2'd1: begin
                            d.src1_r8 = OP_D;
                            d.src2_r8 = OP_E;
                        end
                        2'd2: begin
                            d.src1_r8 = OP_H;
                            d.src2_r8 = OP_L;
                        end
                        2'd3: begin
                            d.src1_r8 = OP_SPH;
                            d.src2_r8 = OP_SPL;
                        end
                    endcase
                end
                
                8'b00???10?: begin                                   // inc/dec r8, inc/dec [HL]
                    d.flags_mask = 4'b1110;

                    if (ir[0]) begin
                        d.alu_op = ALU_DEC;
                    end else begin
                        d.alu_op = ALU_INC;
                    end

                    if (ir[5:3] == 3'd6) begin                        // inc/dec [HL]
                        d.src1_r8  = OP_Z;
                        d.addr_sel = ADR_HL;
                        d.opcode   = OP_ALU8_MEM_2_MEM;
                    end else begin                                    // inc/dec r8
                        d.src1_r8 = opsel_t'(ir[5:3]);
                        d.dst_r8  = wrregsel_t'(ir[5:3]);
                        d.opcode  = OP_ALU8;
                    end

                end


                8'b00???110: begin                 
                    if (ir[5:3] == 3'd6) begin                       // ld [HL], imm8
                        d.opcode = OP_LD_HL_IM8;
                    end else begin
                        d.dst_r8  = wrregsel_t'(ir[5:3]);
                        d.src2_r8 = OP_Z;                            // Used to store imm               
                        d.opcode  = OP_ALU_IM8;
                    end
                end

                8'b00???111: begin         
                    d.src1_r8 = OP_A;
                    d.opcode = OP_ALU8;
                    d.flags_mask = 4'b1111; 
                    if (!ir[5]) begin                            // RLCA, RRCA, RLA, RRA (Set Z = 0 here)
                        d.clr_z = 1'b1;      
                        d.alu_op = aluop_t'({3'b010, ir[4:3]});      
                        d.dst_r8 = WR_A;        
                    end else begin
                        if(ir[4:3] == 2'b0) begin                // DAA, CPL, SCF, CCF (Thanks CISC)
                            d.alu_op = ALU_DAA;
                            d.dst_r8 = WR_A;
                        end else if(ir[4:3] == 2'd1) begin
                            d.alu_op = ALU_CPL;
                            d.dst_r8 = WR_A;
                        end else if(ir[4:3] == 2'd2) begin
                            d.alu_op = ALU_SCF;
                            d.dst_r8 = WR_NONE;
                        end else if(ir[4:3] == 2'd3) begin
                            d.alu_op = ALU_CCF;
                            d.dst_r8 = WR_NONE;
                        end
                    end
                end

                8'b00011000: d.opcode  = OP_JR_IM8;               // jr im8

                8'b001??000: begin                                // jr cc, im8
                    d.cond_sel = cc_t'(ir[4:3]);
                    d.opcode  = OP_JR_IM8;
                end

                8'b00010000: d.opcode = OP_STOP;                  // stop
 
                /* Block 1 */
                8'b01??????: begin  
                    d.src1_r8 = OP_ZERO;               
                    d.src2_r8 = opsel_t'(ir[2:0]);     
                    if (ir[5:0] == 6'b110110)             // HALT (LD hl, hl)
                        d.opcode = OP_HALT;
                    else if (ir[5:3] == 3'd6) begin       // LD [HL], rs
                        d.addr_sel = ADR_HL;
                        d.data_lo  = datasel_t'(ir[2:0]); 
                        d.opcode   = OP_LD_MEM_R8;
                    end else if (ir[2:0] == 3'd6) begin   // LD rd, [HL]
                        d.dst_r8  = wrregsel_t'(ir[5:3]);
                        d.src2_r8 = OP_Z;  
                        d.addr_sel = ADR_HL;   
                        d.opcode  = OP_ALU8_MEM;
                    end else begin                        // LD rd, rs
                        d.dst_r8 = wrregsel_t'(ir[5:3]);
                        d.opcode = OP_ALU8;
                    end
                end

                /* Block 2 */
                8'b10??????: begin                      
                    d.src1_r8 = OP_A;
                    d.alu_op = aluop_t'(ir[5:3]);
                    if (ir[5:3] == 3'd7) d.dst_r8 = WR_NONE;   // do not write A with CP
                    else d.dst_r8 = WR_A;  
                    d.flags_mask = 4'b1111;

                    if (ir[2:0] == 3'd6) begin                     // ALU8 A, [HL]
                        d.addr_sel = ADR_HL;
                        d.src2_r8 = OP_Z;
                        d.opcode = OP_ALU8_MEM;
                    end else begin                                 // ALU8 A, rs                   
                        d.src2_r8 = opsel_t'(ir[2:0]);
                        d.opcode = OP_ALU8;
                    end
                end

                /* Block 3 */
                8'b11???110: begin                      // ALU A, imm
                    d.alu_op = aluop_t'(ir[5:3]);
                    d.flags_mask = 4'b1111;
                    if (ir[5:3] == 3'd7) d.dst_r8 = WR_NONE;   
                    else d.dst_r8 = WR_A;      
                    d.src1_r8 = OP_A;
                    d.src2_r8 = OP_Z;                   // Used to store imm               
                    d.opcode  = OP_ALU_IM8;
                end

                8'b110??000: begin                      // ret cc
                    d.cond_sel = cc_t'(ir[4:3]); 
                    d.opcode   = OP_RET_CC;
                end

                8'b110?1001: begin                      // reti, ret
                    d.set_ime  = ir[4];
                    d.opcode   = OP_RET_RETI;
                end
                
                8'b110??010: begin                      // jp cc im16
                    d.cond_sel = cc_t'(ir[4:3]); 
                    d.opcode   = OP_JP_IM16;
                end

                8'b11000011: begin                      // jp im16
                    d.cond_sel = CC_ALWAYS;        
                    d.opcode   = OP_JP_IM16;
                end

                8'b11101001: d.opcode = OP_JP_HL;       // jp hl

                8'b110??100: begin                      // call cc, im16
                    d.cond_sel = cc_t'(ir[4:3]);
                    d.opcode   = OP_CALL_IM16;
                end
                
                8'b11001101: d.opcode = OP_CALL_IM16;   // call im16

                8'b11???111: begin                               // rst tgt3
                    d.addr_val = {2'b00, ir[5:3], 3'b000};
                    d.opcode   = OP_RST;
                end

                8'b11??0?01: begin                               // PUSH, POP
                    d.opcode  = (ir[2]) ? OP_PUSH : OP_POP;

                    if (ir[5:4] == 2'b11) d.dst_r16 = R16_AF;    // in this coding 3 means AF not SP.
                    else d.dst_r16 = wrr16sel_t'(ir[5:4]);        

                    unique case (ir[5:4])
                        2'd0: begin
                            d.data_hi = DAT_B;
                            d.data_lo = DAT_C;
                        end
                        2'd1: begin
                            d.data_hi = DAT_D;
                            d.data_lo = DAT_E;
                        end
                        2'd2: begin
                            d.data_hi = DAT_H;
                            d.data_lo = DAT_L;
                        end
                        2'd3: begin
                            d.data_hi = DAT_A;
                            d.data_lo = DAT_F;
                        end
                    endcase
                end

                8'b11001011: d.opcode = OP_CB_PREFIX;   // cb prefix

                8'b111?0010: begin
                    d.addr_sel = ADR_FF_C;
                    if (ir[4]) begin                    // ldh a, [c]
                        d.src2_r8 = OP_Z;
                        d.dst_r8  = WR_A;
                        d.opcode  = OP_ALU8_MEM;
                    end else begin                      // ldh [c], a 
                        d.data_lo = DAT_A;
                        d.opcode  = OP_LD_MEM_R8;
                    end
                end

                8'b111?0000: 
                    if (ir[4]) begin                   // ldh a, [imm8]
                        d.src2_r8 = OP_Z;
                        d.dst_r8  = WR_A;
                        d.opcode  = OP_LDH_A_MEM_IM8;
                    end else begin                     // ldh [im8], a 
                        d.opcode = OP_LDH_MEM_IM8_A;
                    end              

                8'b111?1010: begin
                    if (ir[4]) begin                   // ld a, [imm16]
                        d.src2_r8 = OP_Z;
                        d.dst_r8  = WR_A;
                        d.opcode  = OP_LD_A_MEM_IM16;
                    end else begin                     // ld [im16], a 
                        d.opcode = OP_LD_MEM_IM16_A;
                    end     
                end      

                8'b11101000: begin                     // add sp, e
                    d.opcode     = OP_ADD_SP_IM8;
                    d.alu_op     = ALU_ADC;
                    d.dst_r8     = WR_W;
                    d.src1_r8    = OP_SPH;
                    d.src2_r8    = OP_ADJ_OLD;
                    d.clr_z      = 1'b1;
                    d.flags_mask = 4'b1100;
                end

                8'b11111000: begin                     // ld hl, sp+e
                    d.opcode     = OP_LD_HL_SP_E;
                    d.alu_op     = ALU_ADC;
                    d.dst_r8     = WR_H;
                    d.src1_r8    = OP_SPH;
                    d.src2_r8    = OP_ADJ;
                    d.clr_z      = 1'b1;
                    d.flags_mask = 4'b1100;
                end

                8'b11111001: begin                     // ld sp, hl
                    d.addr_sel   = ADR_HL;
                    d.wr_idu_dst = IDU_SP;
                    d.opcode     = OP_LD_R16_IDU;
                end 

                8'b11111011: d.opcode = OP_EI;
                
                8'b11110011: d.opcode = OP_DI;
                

                default: assert(0) else $error("invalid opcode: %08h", ir);
            endcase

        /*** CB Prefix ***/
        else begin                        
            d.flags_mask = 4'b1111; 
            d.src2_r8    = OP_IR53;

            unique case (ir[7:6])
                2'b00: d.alu_op = aluop_t'({2'b01, ir[5:3]});   //rlc, rr, ...
                2'b01: d.alu_op = ALU_BIT;
                2'b10: d.alu_op = ALU_RES;
                2'b11: d.alu_op = ALU_SET;
            endcase

            if (ir[2:0] == 3'd6) begin                         // ALU8 [HL]
                d.addr_sel = ADR_HL;
                d.src1_r8  = OP_Z;
                d.opcode   = (d.alu_op == ALU_BIT) ? OP_ALU8_MEM : OP_ALU8_MEM_2_MEM;     // if BIT, don't write back to mem
            end else begin                                     // ALU8 r8                   
                d.src1_r8 = opsel_t'(ir[2:0]);
                d.dst_r8  = wrregsel_t'(ir[2:0]);
                d.opcode = OP_ALU8;
            end
        end
    end

endmodule

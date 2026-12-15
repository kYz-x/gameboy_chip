
module gb_reg_file 
    import gb_cpu_pkg::*;
(

    /* Clock & Reset */
    input logic clk,
    input logic rst_n,

    /* Controller Control Signals */
    input ctrl_sig_t cs,  

    /* Controller Status Signals */
    output logic [3:0] flags,
    output logic [7:0] ir,

    /* ALU */
    input  logic [7:0] res,
    input  logic [3:0] flags_in,
    output logic [3:0] flags_out,
    output logic [7:0] op1,
    output logic [7:0] op2,

    /* Bus Interface */
    input  bus_in_if_t bi,
    output bus_out_if_t  bo,

    /* IDU  */
    input  logic [15:0] idu_val,
    output logic e_sign,
    output logic carry
);
    reg_file_t rf;
    logic [7:0] spl, sph, pcl, pch;
    logic [15:0] sp, pc;

    assign spl = rf.sp[7:0];
    assign sph = rf.sp[15:8];
    assign pcl = rf.pc[7:0];
    assign pch = rf.pc[15:8];

    assign op1 = opsel(cs.op1_sel, rf);
    assign op2 = opsel(cs.op2_sel, rf);
    assign flags_out = rf.f[3:0];          // To ALU
    assign flags     = rf.f[3:0];          // To Controller
    assign ir        = rf.ir;
    assign carry     = rf.f[4];
    assign e_sign    = '1;
    assign bo.rw     = cs.bus_rw;

    /* Register File */ 
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rf <= '0;
        end else begin

            /* 8-bit Register <== ALU Result */
            unique case (cs.wr_reg_sel) 
                WR_B: rf.b <= res;
                WR_C: rf.c <= res;
                WR_D: rf.d <= res;
                WR_E: rf.e <= res;
                WR_H: rf.h <= res;
                WR_L: rf.l <= res;
                WR_A: rf.a <= res;
                WR_W: rf.w <= res;
                WR_Z: rf.z <= res;
                WR_NONE: ;
                default: assert(0) else $error("illegal wr_reg_sel: %0d", cs.wr_reg_sel); 
            endcase
            rf.f <= {4'b0, flags_in & cs.flags_mask};

            /* 16-bit Register <== WZ */
            unique case (cs.wr_r16_sel) 
                R16_SP: rf.sp <= {rf.w,rf.z};
                R16_BC: begin rf.b <= rf.w; rf.c <= rf.z; end
                R16_DE: begin rf.d <= rf.w; rf.e <= rf.z; end
                R16_HL: begin rf.h <= rf.w; rf.l <= rf.z; end
                R16_AF: begin rf.a <= rf.w; rf.f <= rf.z; end
                R16_PC: rf.pc <= {rf.w,rf.z};
                R16_NONE: ;
                default: assert(0) else $error("illegal wr_reg_sel: %0d", cs.wr_reg_sel); 
            endcase
        end
    end
    

    always_comb begin
        unique case (cs.data_sel)
            DAT_B:   bo.data = rf.b;
            DAT_C:   bo.data = rf.c;
            DAT_D:   bo.data = rf.d;
            DAT_E:   bo.data = rf.e;
            DAT_H:   bo.data = rf.h;
            DAT_L:   bo.data = rf.l;
            DAT_A:   bo.data = rf.a;
            DAT_SPH: bo.data = sph;
            DAT_SPL: bo.data = spl;
            DAT_PCH: bo.data = pch;
            DAT_PCL: bo.data = pcl;
            DAT_ZERO: bo.data = 8'h00;
            default: begin bo.data = 'x; assert(0) else $error("illegal data_sel: %0d", cs.data_sel); end
        endcase
    end

    always_comb begin
        unique case (cs.addr_sel)
            ADR_PC:   bo.addr = rf.pc;
            ADR_SP:   bo.addr = rf.sp;
            ADR_BC:   bo.addr = {rf.b, rf.c};
            ADR_DE:   bo.addr = {rf.d, rf.e};
            ADR_HL:   bo.addr = {rf.h, rf.l};
            ADR_WZ:   bo.addr = {rf.w, rf.z};
            ADR_FF_C: bo.addr = {8'hFF, rf.c};
            ADR_FF_Z: bo.addr = {8'hFF, rf.z};
            ADR_ZERO: bo.addr = 16'h0000;
            ADR_PCH:  bo.addr = {8'h00, pch};
            ADR_PCL:  bo.addr = {8'h00, pcl};
            ADR_AF:   bo.addr = 16'h0000; // TODO ?
            default: begin bo.addr = 'x; assert(0) else $error("illegal addr_sel: %0d", cs.addr_sel); end
        endcase
    end

endmodule

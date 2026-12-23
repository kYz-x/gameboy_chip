
module gb_reg_file 
    import gb_cpu_pkg::*;
(
    /* Clock & Reset */
    input logic clk,
    input logic rst_n,

    /* M-Cycle Enable */
    input logic mcycle_en,

    /* Controller Control Signals */
    input ctrl_sig_t cs,  

    /* Controller Status Signals */
    output logic [3:0] flags,          // {Z, N, H, C}
    output logic [7:0] ir,

    /* ALU */
    input  logic [7:0] res,
    input  logic [3:0] flags_in,        // {Z, N, H, C}
    output logic [3:0] flags_out,       // {Z, N, H, C}
    output logic [7:0] op1,
    output logic [7:0] op2,

    /* Bus Interface */
    input  bus_miso_if_t  bi,
    output bus_mosi_if_t  bo,

    /* IDU  */
    input  logic [15:0] idu_val,
    output logic z_sign,
    output logic carry
);

    reg_file_t rf;
    logic [7:0] spl, sph, pcl, pch;
    logic z_sign_old;

    assign spl = rf.sp[7:0];
    assign sph = rf.sp[15:8];
    assign pcl = rf.pc[7:0];
    assign pch = rf.pc[15:8];

    assign op1 = opsel(cs.op1_sel, rf, z_sign_old);
    assign op2 = opsel(cs.op2_sel, rf, z_sign_old);
    assign flags_out = rf.f[7:4];          // To ALU
    assign flags     = rf.f[7:4];          // To Controller
    assign ir        = rf.ir;
    assign carry     = flags_in[0];
    assign z_sign    = rf.z[7];              
    assign bo.rw     = cs.bus_rw;

    /* Register File */ 
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rf         <= '0;
            z_sign_old <= '0;
        end else if (mcycle_en) begin
            z_sign_old <= rf.z[7];                                   // Keeping old 1 cycle old Z sign for "add sp im8" instruction

            /* 8-bit Register <== ALU Result (Priority 5) */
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
            
            rf.f <= {(rf.f[7:4] & ~cs.flags_mask[3:0]) | (flags_in[3:0] & cs.flags_mask[3:0]), 4'b0} & {~cs.clr_z, 7'b1111111};       // set flags only if mask is set, reset z if requested

            /* 16-bit Register <== WZ (Priority 4) */
            unique case (cs.wr_r16_sel) 
                R16_SP: rf.sp <= {rf.w,rf.z};
                R16_BC: {rf.b, rf.c} <= {rf.w, rf.z}; 
                R16_DE: {rf.d, rf.e} <= {rf.w, rf.z};
                R16_HL: {rf.h, rf.l} <= {rf.w, rf.z};
                R16_AF: {rf.a, rf.f} <= {rf.w, {rf.z[7:4], 4'b0}};
                R16_PC: rf.pc <= {rf.w,rf.z};
                R16_NONE: ;
                default: assert(0) else $error("illegal wr_r16_sel: %0d", cs.wr_r16_sel); 
            endcase

            /* Register <== IDU (Priority 3) */
            unique case (cs.wr_idu_dst) 
                IDU_PC: rf.pc <= idu_val;
                IDU_SP: rf.sp <= idu_val;
                IDU_BC: {rf.b, rf.c} <= idu_val;
                IDU_DE: {rf.d, rf.e} <= idu_val;
                IDU_HL: {rf.h, rf.l} <= idu_val;
                IDU_WZ: {rf.w, rf.z} <= idu_val;
                IDU_W:  rf.w <= idu_val[7:0];
                IDU_NONE: ;
                default: assert(0) else $error("illegal wr_idu_dst: %0d", cs.wr_idu_dst); 
            endcase

            /* Register <== Bus Data (Priority 2) */
            unique case (cs.wr_bus_dst)
                BUS_IR:   rf.ir <= bi.data;
                BUS_Z:    rf.z  <= bi.data;
                BUS_W:    rf.w  <= bi.data;
                BUS_NONE: ;
                default: assert(0) else $error("illegal wr_bus_dst: %0d", cs.wr_bus_dst); 
            endcase

            /* PC <= Vector (Priority 1) */
            if (cs.wr_pc_addr) rf.pc <= {8'b0, cs.addr_val};
        end
    end
    
    /* Data Bus */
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
            DAT_F:   bo.data = rf.f;
            DAT_ALU: bo.data = res;
            DAT_Z:   bo.data = rf.z;
            DAT_ZERO: bo.data = 8'h00;
            default: begin bo.data = 'x; assert(0) else $error("illegal data_sel: %0d", cs.data_sel); end
        endcase
    end


    /* Address Bus */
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

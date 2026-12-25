package gb_cpu_pkg;

    /* IE & IF Address */
    localparam logic [15:0] IE_ADDR = 16'hFFFF;
    localparam logic [15:0] IF_ADDR = 16'hFF0F;

    /* ---- ALU op codes ---- */

    typedef enum logic [4:0] {
        ALU_ADD  = 5'd0,
        ALU_ADC  = 5'd1,
        ALU_SUB  = 5'd2,
        ALU_SBC  = 5'd3,
        ALU_AND  = 5'd4,
        ALU_XOR  = 5'd5,
        ALU_OR   = 5'd6,
        ALU_CP   = 5'd7,
        ALU_RLC  = 5'd8,
        ALU_RRC  = 5'd9,
        ALU_RL   = 5'd10,
        ALU_RR   = 5'd11,
        ALU_SLA  = 5'd12,
        ALU_SRA  = 5'd13,
        ALU_SWAP = 5'd14,
        ALU_SRL  = 5'd15,
        ALU_BIT  = 5'd16,
        ALU_RES  = 5'd17,
        ALU_SET  = 5'd18,
        ALU_INC  = 5'd19,
        ALU_DEC  = 5'd20,
        ALU_DAA  = 5'd21,
        ALU_CPL  = 5'd22,
        ALU_SCF  = 5'd23,
        ALU_CCF  = 5'd24
    } aluop_t;


    /* Select Values */
    typedef enum logic [4:0] {
        OP_B, OP_C, OP_D, OP_E,
        OP_H, OP_L, OP_A=5'h7, OP_Z, 
        OP_W, OP_SPH, OP_SPL, OP_PCL,
        OP_IR53, OP_ADJ, OP_ADJ_OLD, OP_ZERO
    } opsel_t;

    typedef enum logic [3:0] {
        ADR_BC, ADR_DE, ADR_HL, ADR_SP, 
        ADR_PC, ADR_PCH, ADR_PCL, ADR_AF,
        ADR_WZ, ADR_FF_C, ADR_FF_Z, ADR_ZERO
    } addrsel_t;

    typedef enum logic [3:0] {          // data_sel: what goes on the data bus
        DAT_B, DAT_C, DAT_D, DAT_E,
        DAT_H, DAT_L, DAT_A=4'h7, DAT_F, DAT_Z,
        DAT_SPH, DAT_SPL, DAT_PCH, DAT_PCL,
        DAT_ALU, DAT_ZERO
    } datasel_t;

    typedef enum logic [3:0] {          // wr_reg_sel: 8-bit write target
        WR_B, WR_C, WR_D, WR_E,
        WR_H, WR_L, WR_A=4'h7, WR_Z, WR_W, WR_NONE
    } wrregsel_t;

    typedef enum logic [1:0] {          // wr_bus_dst
        BUS_IR, BUS_Z, BUS_W, BUS_NONE
    } wrbusdst_t;

    typedef enum logic [2:0] {          // wr_r16_sel: WZ goes into this pair
        R16_BC, R16_DE, R16_HL, R16_SP, R16_AF, R16_PC, R16_NONE
    } wrr16sel_t;

    typedef enum logic [2:0] {          // wr_idu_dst: IDU result goes here
        IDU_BC, IDU_DE, IDU_HL, IDU_SP, IDU_PC, IDU_WZ, IDU_W, IDU_NONE  
    } wridudst_t;

    typedef enum logic [1:0] {
        BUS_IDLE, BUS_WRITE, BUS_READ
    } busrw_t;

    typedef enum logic [1:0] {          
        IDU_OP_OFF,
        IDU_OP_DEC,
        IDU_OP_INC,
        IDU_OP_ADJ 
    } iduop_t;

    typedef enum logic [2:0] {          
        CC_NZ, CC_Z, CC_NC, CC_C, CC_ALWAYS
    } cc_t;

    typedef enum logic [7:0] {          
        OP_NOP, 
        OP_IRQ,
        OP_EI,
        OP_DI,
        OP_HALT,
        OP_STOP,
        OP_LD_MEM_R8,
        OP_LD_HL_IM8,
        OP_ALU8_MEM,
        OP_ALU8,
        OP_ALU_IM8,
        OP_LDH_A_MEM_IM8,
        OP_LDH_MEM_IM8_A,
        OP_LD_A_MEM_IM16,
        OP_LD_MEM_IM16_A,
        OP_LD_R16_IM16,
        OP_LD_R16_IDU,
        OP_LD_MEM_IM16_SP,
        OP_PUSH,
        OP_POP,
        OP_LD_HL_SP_E,
        OP_ALU8_MEM_2_MEM,
        OP_ADD_HL_R16,
        OP_ADD_SP_IM8,
        OP_JP_IM16,
        OP_JP_HL,
        OP_JR_IM8,
        OP_CALL_IM16,
        OP_RET_RETI,
        OP_RET_CC,
        OP_RST,
        OP_CB_PREFIX
    } opcode_t;

    /* ---- Control / bus types ---- */

    /* Slave In/Master Out Interface */
    typedef struct packed {
        logic [15:0] addr;
        logic [7:0]  data;
        busrw_t rw; 
    } bus_mosi_if_t; 

    /* Slave Out/Master In Interface */
    typedef struct packed {
        logic [7:0]  data;
    } bus_miso_if_t;

    /* Control Sigals to the Register File */
    typedef struct packed {      
        addrsel_t    addr_sel;
        datasel_t    data_sel;
        opsel_t      op1_sel;
        opsel_t      op2_sel;
        wrregsel_t   wr_reg_sel;
        wrbusdst_t   wr_bus_dst;
        logic [3:0]  flags_mask;
        logic        clr_z;
        busrw_t      bus_rw;
        wrr16sel_t   wr_r16_sel;
        logic        wr_pc_addr;
        wridudst_t   wr_idu_dst;
        logic [7:0]  addr_val;
    } ctrl_sig_t; 

    typedef struct packed {   
        opsel_t     src1_r8;
        opsel_t     src2_r8;
        wrregsel_t  dst_r8;
        wrr16sel_t  dst_r16;
        datasel_t   data_hi;
        datasel_t   data_lo;
        aluop_t     alu_op;
        logic [3:0] flags_mask;
        logic       clr_z;
        logic       set_ime;
        logic [7:0] addr_val;
        addrsel_t   addr_sel;
        iduop_t     idu_op;
        wridudst_t  wr_idu_dst;
        cc_t        cond_sel;
        opcode_t    opcode;
    } dec_sig_t; 
 

    typedef struct packed {
        logic [7:0] a, f, b, c, d, e, h, l, w, z, ir;
        logic [15:0] pc, sp; 
    } reg_file_t;


    /* verilator lint_off UNUSEDSIGNAL */   // opsel reads only some rf fields
    function automatic logic [7:0] opsel (     // op*_sel selection
        input opsel_t   sel,
        input reg_file_t  rf, 
        input logic z_sign_old
    );
        unique case (sel)
            OP_A:    return rf.a;
            OP_B:    return rf.b;
            OP_C:    return rf.c;
            OP_D:    return rf.d;
            OP_E:    return rf.e;
            OP_H:    return rf.h;
            OP_L:    return rf.l;
            OP_W:    return rf.w;
            OP_Z:    return rf.z;
            OP_SPH:  return rf.sp[15:8];
            OP_SPL:  return rf.sp[7:0];
            OP_PCL:  return rf.pc[7:0];
            OP_IR53: return {5'b0, rf.ir[5:3]};
            OP_ADJ:  return (rf.z[7]) ? 8'hFF : '0;
            OP_ADJ_OLD: return (z_sign_old) ? 8'hFF : '0;
            OP_ZERO: return '0;
            default: return 'x;
        endcase
    endfunction
    /* verilator lint_on UNUSEDSIGNAL */

endpackage

package gb_cpu_pkg;

    /* ---- ALU op codes ---- */

    localparam int ALU_OP_WIDTH = 5;

    localparam logic [ALU_OP_WIDTH-1:0] ALU_ADD  = 'd0;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_ADC  = 'd1;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_SUB  = 'd2;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_SBC  = 'd3;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_AND  = 'd4;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_XOR  = 'd5; 
    localparam logic [ALU_OP_WIDTH-1:0] ALU_OR   = 'd6; 
    localparam logic [ALU_OP_WIDTH-1:0] ALU_CP   = 'd7; 
    localparam logic [ALU_OP_WIDTH-1:0] ALU_RLC  = 'd8;  
    localparam logic [ALU_OP_WIDTH-1:0] ALU_RRC  = 'd9; 
    localparam logic [ALU_OP_WIDTH-1:0] ALU_RL   = 'd10;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_RR   = 'd11;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_SLA  = 'd12;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_SRA  = 'd13;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_SWAP = 'd14;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_SRL  = 'd15;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_BIT  = 'd16;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_RES  = 'd17;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_SET  = 'd18;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_INC  = 'd19;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_DEC  = 'd20;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_DAA  = 'd21;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_CPL  = 'd22;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_SCF  = 'd23;
    localparam logic [ALU_OP_WIDTH-1:0] ALU_CCF  = 'd24;


    /* Select Values */
    typedef enum logic [3:0] {
        OP_B, OP_C, OP_D, OP_E,
        OP_H, OP_L, OP_A, OP_Z, 
        OP_W, OP_SPH, OP_SPL, OP_PCL,
        OP_IR53, OP_ZERO
    } opsel_t;

    typedef enum logic [3:0] {
        ADR_PC, ADR_SP, ADR_BC, ADR_DE,
        ADR_HL, ADR_PCH, ADR_PCL, ADR_AF,
        ADR_WZ, ADR_FF_C, ADR_FF_Z, ADR_ZERO
    } addrsel_t;

    typedef enum logic [3:0] {          // data_sel: what goes on the data bus
        DAT_B, DAT_C, DAT_D, DAT_E,
        DAT_H, DAT_L, DAT_A,
        DAT_SPH, DAT_SPL, DAT_PCH, DAT_PCL,
        DAT_F, DAT_ALU, DAT_Z, DAT_ZERO
    } datasel_t;

    typedef enum logic [3:0] {          // wr_reg_sel: 8-bit write target
        WR_B, WR_C, WR_D, WR_E,
        WR_H, WR_L, WR_A, WR_Z, WR_W, WR_NONE
    } wrregsel_t;

    typedef enum logic [1:0] {          // wr_bus_dst
        BUS_IR, BUS_Z, BUS_W, BUS_NONE
    } wrbusdst_t;

    typedef enum logic [2:0] {          // wr_r16_sel: WZ goes into this pair
        R16_SP, R16_BC, R16_DE, R16_HL, R16_AF, R16_PC, R16_NONE
    } wrr16sel_t;

    typedef enum logic [2:0] {          // wr_idu_dst: IDU result goes here
        IDU_PC, IDU_SP, IDU_BC, IDU_DE, IDU_HL, IDU_WZ, IDU_W, IDU_NONE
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
        busrw_t      bus_rw;
        wrr16sel_t   wr_r16_sel;
        logic        wr_pc_addr;
        wridudst_t   wr_idu_dst;
        logic [7:0]  addr_val;
        logic        cb_mode;
    } ctrl_sig_t; 
 

    typedef struct packed {
        logic [7:0] a, f, b, c, d, e, h, l, w, z, ir;
        logic [15:0] pc, sp; 
    } reg_file_t;


    /* verilator lint_off UNUSEDSIGNAL */   // opsel reads only some rf fields
    function automatic logic [7:0] opsel (     // op*_sel selection
        input opsel_t   sel,
        input reg_file_t  rf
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
            OP_ZERO: return '0;
            default: return 'x;
        endcase
    endfunction
    /* verilator lint_on UNUSEDSIGNAL */

endpackage

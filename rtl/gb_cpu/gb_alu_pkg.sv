package gb_alu_pkg;
    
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
endpackage

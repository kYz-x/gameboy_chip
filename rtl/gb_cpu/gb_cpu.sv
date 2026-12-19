/*
 * GameBoy CPU Top Level
 */


module gb_cpu 
    import gb_cpu_pkg::*;
(
    /* Clock & Reset */
    input logic clk,
    input logic rst_n,

    /* IRQ */
    input logic vblank,
    input logic lcd,
    input logic timer,
    input logic serial,
    input logic joypad,

    /* Bus Interface */
    input  bus_miso_if_t bi,
    output bus_mosi_if_t bo
);
    logic mcycle_en;
    ctrl_sig_t cs;
    logic [7:0] ir;
    logic [3:0] flags;
    iduop_t idu_op;
    logic [4:0] irq_req;
    logic [4:0] irq_ack;
    logic [4:0] alu_op;
    logic [7:0] res;
    logic [3:0] flags_alu_in;
    logic [3:0] flags_alu_out;
    logic [7:0] op1;
    logic [7:0] op2;
    logic z_sign;
    logic carry;
    logic [15:0] idu_val;
    logic [15:0] val_in;
    bus_mosi_if_t irq_bi;
    bus_miso_if_t irq_bo;
    bus_mosi_if_t reg_bo;
    bus_miso_if_t reg_bi;


    assign irq_bi = reg_bo;
    assign bo = reg_bo;
    assign reg_bi.data = (reg_bo.addr == IE_ADDR || reg_bo.addr == IF_ADDR) ? irq_bo.data : bi.data;

    assign val_in = reg_bo.addr;

    /* M-Cycle */
    gb_mcycle u_gb_mcycle (
        .clk(clk),
        .rst_n(rst_n),
        .mcycle_en(mcycle_en)
    );

    /* Controller */
    gb_ctrl u_gb_ctrl (
        .clk(clk),
        .rst_n(rst_n),
        .mcycle_en(mcycle_en),
        .cs(cs),
        .ir(ir),
        .flags(flags),
        .idu_op(idu_op),
        .irq_req(irq_req),
        .irq_ack(irq_ack),
        .alu_op(alu_op)
    );

    /* Register File */
    gb_reg_file u_gb_reg_file (
        .clk(clk),
        .rst_n(rst_n),
        .mcycle_en(mcycle_en),
        .cs(cs),
        .flags(flags),
        .ir(ir),
        .res(res),
        .flags_in(flags_alu_out),
        .flags_out(flags_alu_in),
        .op1(op1),
        .op2(op2),
        .bi(reg_bi),
        .bo(reg_bo),
        .idu_val(idu_val),
        .z_sign(z_sign),
        .carry(carry)
    );

    /* IRQ */
    gb_irq u_gb_irq (
        .clk(clk),
        .rst_n(rst_n),
        .m_cycle(mcycle_en),
        .vblank(vblank),
        .lcd(lcd),
        .timer(timer),
        .serial(serial),
        .joypad(joypad),
        .irq_ack(irq_ack),
        .irq_req(irq_req),
        .bi(irq_bi),
        .bo(irq_bo)
    );

    /* ALU */
    gb_alu u_gb_alu (
        .a(op1),
        .b(op2),
        .flags_in(flags_alu_in),
        .op(alu_op),
        .result(res),
        .flags_out(flags_alu_out)
    );

    /* IDU */
    gb_idu u_gb_idu (
        .idu_op(idu_op),
        .carry(carry),
        .z_sign(z_sign),
        .val_in(val_in),
        .val_out(idu_val)
    );


endmodule

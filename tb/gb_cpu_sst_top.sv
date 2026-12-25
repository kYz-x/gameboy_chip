// Wrapper around gb_cpu for the C++ testbenches: SingleStepTests (tb/gb_cpu_sst.cpp) and test
// ROMs (tb/gb_cpu_rom.cpp).
// Written by Claude.
//
// White-box: the CPU state is preset and read through hierarchical names, so the RTL needs
// no debug port. Everything the C++ side knows about the inside of the DUT is in this file.
module gb_cpu_sst_top
    import gb_cpu_pkg::*;
#(
    parameter bit RTL_TIMER = 1'b0      // 1: gb_timer answers at FF04 to FF07 (test ROMs)
) (
    input  logic        clk,
    input  logic        rst_n,

    /* Bus */
    input  logic [7:0]  rdata,
    output logic [15:0] addr,
    output logic [7:0]  wdata,
    output logic        rd,
    output logic        wr,

    /* Progress */
    output logic        mcycle_en,
    output logic        fetch,          // this M-cycle loads IR

    /* State to load, on a rising edge of load */
    input  logic        load,
    input  logic [7:0]  a_i, f_i, b_i, c_i, d_i, e_i, h_i, l_i,
    input  logic [15:0] sp_i, pc_i,
    input  logic        ime_i,

    /* State */
    output logic [7:0]  a, f, b, c, d, e, h, l,
    output logic [15:0] sp, pc,
    output logic        ime
);
    bus_miso_if_t bi;
    bus_mosi_if_t bo;
    logic         timer;

    gb_cpu dut (
        .clk    (clk),
        .rst_n  (rst_n),
        .vblank (1'b0),
        .lcd    (1'b0),
        .timer  (timer),
        .serial (1'b0),
        .joypad (1'b0),
        .bi     (bi),
        .bo     (bo)
    );

    // Without gb_timer, FF04 to FF07 are plain memory, as SingleStepTests expects
    if (RTL_TIMER) begin : g_timer
        bus_miso_if_t timer_bo;

        gb_timer u_gb_timer (
            .clk     (clk),
            .rst_n   (rst_n),
            .m_cycle (dut.mcycle_en),
            .irq     (timer),
            .bi      (bo),
            .bo      (timer_bo)
        );
        assign bi.data = (bo.addr[15:2] == 14'h3FC1) ? timer_bo.data : rdata;
    end else begin : g_no_timer
        assign timer   = 1'b0;
        assign bi.data = rdata;
    end

    assign addr      = bo.addr;
    assign wdata     = bo.data;
    assign rd        = (bo.rw == BUS_READ);
    assign wr        = (bo.rw == BUS_WRITE);

    assign mcycle_en = dut.mcycle_en;
    assign fetch     = (dut.cs.wr_bus_dst == BUS_IR);

    assign a   = dut.u_gb_reg_file.rf.a;
    assign f   = dut.u_gb_reg_file.rf.f;
    assign b   = dut.u_gb_reg_file.rf.b;
    assign c   = dut.u_gb_reg_file.rf.c;
    assign d   = dut.u_gb_reg_file.rf.d;
    assign e   = dut.u_gb_reg_file.rf.e;
    assign h   = dut.u_gb_reg_file.rf.h;
    assign l   = dut.u_gb_reg_file.rf.l;
    assign sp  = dut.u_gb_reg_file.rf.sp;
    assign pc  = dut.u_gb_reg_file.rf.pc;
    assign ime = dut.u_gb_ctrl.ime;

    // Preset the state, right after reset: IR is 0 (NOP), so the first M-cycle fetches from
    // the new PC. Second driver of the DUT's registers, hence MULTIDRIVEN off in the Makefile.
    always @(posedge load) begin
        dut.u_gb_reg_file.rf.a  <= a_i;
        dut.u_gb_reg_file.rf.f  <= f_i;
        dut.u_gb_reg_file.rf.b  <= b_i;
        dut.u_gb_reg_file.rf.c  <= c_i;
        dut.u_gb_reg_file.rf.d  <= d_i;
        dut.u_gb_reg_file.rf.e  <= e_i;
        dut.u_gb_reg_file.rf.h  <= h_i;
        dut.u_gb_reg_file.rf.l  <= l_i;
        dut.u_gb_reg_file.rf.sp <= sp_i;
        dut.u_gb_reg_file.rf.pc <= pc_i;
        dut.u_gb_ctrl.ime       <= ime_i;
    end

endmodule

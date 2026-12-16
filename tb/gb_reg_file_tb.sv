// Placeholder testbench for gb_reg_file.
// TODO: add stimulus and self-checks.
module gb_reg_file_tb
    import gb_cpu_pkg::*;
;

    logic clk;
    logic rst_n;

    /* DUT inputs */
    ctrl_sig_t   cs;
    logic [7:0]  res;
    logic [3:0]  flags_in;
    bus_miso_if_t  bi;
    logic [15:0] idu_val;

    /* DUT outputs */
    logic [3:0]  flags, flags_out;
    logic [7:0]  ir, op1, op2;
    bus_mosi_if_t bo;
    logic        e_sign, carry;

    initial begin
        $dumpfile("./build/gb_reg_file/tb/gb_reg_file_tb.vcd");
        $dumpvars(0, gb_reg_file_tb);
    end

    gb_reg_file dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .cs        (cs),
        .flags     (flags),
        .ir        (ir),
        .res       (res),
        .flags_in  (flags_in),
        .flags_out (flags_out),
        .op1       (op1),
        .op2       (op2),
        .bi        (bi),
        .bo        (bo),
        .idu_val   (idu_val),
        .z_sign    (e_sign),
        .carry     (carry)
    );

    always #5 clk = ~clk;

    initial begin
        clk   = 1'b0;
        rst_n = 1'b0;

        /* Idle: nothing gets written */
        cs            = '0;
        cs.wr_reg_sel = WR_NONE;
        cs.wr_r16_sel = R16_NONE;
        cs.wr_bus_dst = BUS_NONE;
        cs.wr_idu_dst = IDU_NONE;
        res           = '0;
        flags_in      = '0;
        bi            = '0;
        idu_val       = '0;

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        repeat (4) @(posedge clk);
        $display("gb_reg_file_tb: placeholder done");
        $finish;
    end

endmodule

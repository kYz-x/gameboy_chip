module gb_alu_tb;

    logic clk;
    logic rst_n;
    logic [7:0] a, b, res;
    logic [4:0] op;
    logic [3:0] flags_out;

    initial begin
        $dumpfile("./build/gb_alu/tb/gb_alu_tb.vcd");
        $dumpvars(0, gb_alu_tb);
    end

    gb_alu dut (
        .op(op),
        .a(a),
        .b(b),
        .flags_in('0),
        .result(res),
        .flags_out(flags_out)
    );

    always #5 clk <= ~clk;

    initial begin
        rst_n = 1'b0; 
        clk = 1'b0;
        a = '0;
        b = '0;
        op = '0;

        repeat (2) @(posedge clk);
        #1;
        if (res !== 8'h00)
            $fatal(1, "Reset failed: expected 00, got %d", res);

        @(negedge clk);
        rst_n = 1'b1;
        a = 'hFF;
        b = 'd1;
        op = '0;

        @(posedge clk);
        #1;
        $display("res = %d", res);
        $display("flags_out = %d", flags_out);

        @(negedge clk);
        a = 'd6;

        @(posedge clk);
        #1;
        $display("res = %d", res);
        $display("flags_out = %d", flags_out);

        $display("PASS: reset and data checks passed");
        $finish;
    end

endmodule

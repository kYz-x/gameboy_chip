module gameboy_chip_tb;

    logic clk = 1'b0;
    logic rst_n;
    logic [7:0] data_in;
    logic [7:0] data_out;

    gameboy_chip dut (
        .clk(clk),
        .rst_n(rst_n),
        .data_in(data_in),
        .data_out(data_out)
    );

    initial begin
        $dumpfile("./build/tb/gameboy_chip_tb.vcd");
        $dumpvars(0, gameboy_chip_tb);
    end

    always #5 clk <= ~clk;

    initial begin
        rst_n = 1'b0;
        data_in = 8'h00;

        repeat (2) @(posedge clk);
        #1;
        if (data_out !== 8'h00)
            $fatal(1, "Reset failed: expected 00, got %h", data_out);

        @(negedge clk);
        rst_n = 1'b1;
        data_in = 8'hA5;

        @(posedge clk);
        #1;
        if (data_out !== 8'hA5)
            $fatal(1, "A5 check failed: got %h", data_out);

        @(negedge clk);
        data_in = 8'h3C;

        @(posedge clk);
        #1;
        if (data_out !== 8'h3C)
            $fatal(1, "3C check failed: got %h", data_out);

        $display("PASS: reset and data checks passed");
        $finish;
    end

endmodule

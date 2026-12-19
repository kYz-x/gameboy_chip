// Self-checking testbench for gb_mcycle.            *** Written by Claude. ***
// Run with:  make run DUT_NAME=gb_mcycle
//
// Behaviour assumed here:
//   - mcycle_en is high for exactly one clk out of every four.
//   - After reset is released, it is high during the 4th clk (after 3 rising edges), so the
//     first enabled edge closes a full 4-clk M-cycle.
//   - An async reset in the middle of an M-cycle restarts that phase.
module gb_mcycle_tb;

    localparam int N_CLKS      = 64;
    localparam int MAX_REPORTS = 10;

    logic clk;
    logic rst_n;
    logic mcycle_en;

    int checks, errors;

    gb_mcycle dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .mcycle_en (mcycle_en)
    );

    always #5 clk = ~clk;

    // Sample at each falling edge: after k rising edges since reset, expect k % 4 == 3.
    task automatic check_run(string name, int n);
        int highs = 0;
        for (int k = 0; k < n; k++) begin
            checks++;
            if (mcycle_en !== ((k % 4) == 3)) begin
                errors++;
                if (errors <= MAX_REPORTS)
                    $display("FAIL %s: after %0d rising edges mcycle_en=%b, expected %b",
                             name, k, mcycle_en, (k % 4) == 3);
            end
            if (mcycle_en === 1'b1) highs++;
            @(negedge clk);
        end
        checks++;
        if (highs != n / 4) begin
            errors++;
            $display("FAIL %s: mcycle_en high %0d times in %0d clks, expected %0d",
                     name, highs, n, n / 4);
        end
    endtask

    initial begin
        checks = 0;
        errors = 0;

        clk   = 1'b0;
        rst_n = 1'b0;
        repeat (2) @(negedge clk);
        checks++;
        if (mcycle_en !== 1'b0) begin
            errors++;
            $display("FAIL reset: mcycle_en=%b during reset, expected 0", mcycle_en);
        end

        rst_n = 1'b1;
        check_run("after reset", N_CLKS);

        // Reset again in the middle of an M-cycle (2 edges in), then check the phase restarts.
        repeat (2) @(negedge clk);
        rst_n = 1'b0;
        @(negedge clk);
        rst_n = 1'b1;
        check_run("after mid-M-cycle reset", N_CLKS);

        if (errors != 0) $fatal(1, "gb_mcycle_tb: %0d of %0d checks FAILED", errors, checks);
        $display("gb_mcycle_tb: all %0d checks passed", checks);
        $finish;
    end

endmodule

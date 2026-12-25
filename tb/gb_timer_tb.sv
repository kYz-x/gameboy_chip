// Self-checking testbench for gb_timer (DIV, TIMA, TMA, TAC at FF04 to FF07).
// Written by Claude.
// Run with:  make run DUT_NAME=gb_timer
//
// Interface assumed here, the same as gb_irq's:
//   - clk, rst_n, m_cycle (high on the last of every four clk cycles).
//   - bi (address, data, read/write) is held for one whole M-cycle; a write lands on the edge
//     where m_cycle is high. Read data on bo is combinational.
//   - irq is the timer interrupt request: one rising edge per TIMA overflow.
//
// Checked: register read/write, the four TIMA speeds, DIV's speed, reload from TMA, one
// interrupt per overflow, DIV writes and TAC writes that make the selected bit fall.
// Periods are measured between two increments, so a constant latency of the DUT is accepted.
//
// Not checked (exact M-cycle behaviour): how long TIMA reads 00 after an overflow, and writes
// to TIMA or TMA during the reload.
module gb_timer_tb
    import gb_cpu_pkg::*;
;

    localparam logic [15:0] DIV  = 16'hFF04;
    localparam logic [15:0] TIMA = 16'hFF05;
    localparam logic [15:0] TMA  = 16'hFF06;
    localparam logic [15:0] TAC  = 16'hFF07;
    localparam logic [15:0] IDLE = 16'hC000;

    logic         clk, rst_n, m_cycle, irq;
    logic [1:0]   phase;
    bus_mosi_if_t bi;
    bus_miso_if_t bo;

    int checks, errors, n_irq;

    gb_timer dut (
        .clk     (clk),
        .rst_n   (rst_n),
        .m_cycle (m_cycle),
        .bi      (bi),
        .bo      (bo),
        .irq     (irq)
    );

    always #5 clk = ~clk;

    assign m_cycle = (phase == 2'd3);

    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) phase <= '0;
        else        phase <= phase + 2'd1;

    /* Rising edges of irq, as gb_irq sees them: sampled on clk */
    logic irq_r;
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) begin
            irq_r <= 1'b0;
            n_irq <= 0;
        end else begin
            irq_r <= irq;
            if (irq && !irq_r) n_irq <= n_irq + 1;
        end

    /* ---- Helpers. Every task starts and ends on the negedge that begins an M-cycle ---- */
    task automatic check(string what, int got, int exp);
        checks++;
        if (got !== exp) begin
            errors++;
            $display("FAIL %s: got %0d (%02h), expected %0d (%02h)", what, got, got, exp, exp);
        end
    endtask

    task automatic idle(int n);
        bi.rw   = BUS_IDLE;
        bi.addr = IDLE;
        bi.data = 8'h00;
        repeat (4 * n) @(negedge clk);
    endtask

    task automatic wr(logic [15:0] addr, logic [7:0] data);
        bi.rw   = BUS_WRITE;
        bi.addr = addr;
        bi.data = data;
        repeat (4) @(negedge clk);
        bi.rw   = BUS_IDLE;
    endtask

    // Samples at the end of the M-cycle, like the CPU
    task automatic rd(logic [15:0] addr, output logic [7:0] data);
        bi.rw   = BUS_READ;
        bi.addr = addr;
        repeat (3) @(negedge clk);
        data    = bo.data;
        @(negedge clk);
        bi.rw   = BUS_IDLE;
    endtask

    task automatic expect_rd(string what, logic [15:0] addr, logic [7:0] exp);
        logic [7:0] v;
        rd(addr, v);
        check(what, int'(v), int'(exp));
    endtask

    task automatic reset();
        rst_n   = 1'b0;
        bi.rw   = BUS_IDLE;
        bi.addr = IDLE;
        bi.data = 8'h00;
        repeat (3) @(negedge clk);
        rst_n   = 1'b1;
    endtask

    // Reads addr every M-cycle until its value changes. n = M-cycles waited (max: gave up).
    task automatic wait_change(logic [15:0] addr, int max, output int n);
        logic [7:0] first, v;
        rd(addr, first);
        n = 0;
        do begin
            rd(addr, v);
            n++;
        end while (v === first && n < max);
    endtask

    /* ---- Tests ---- */
    task automatic test_registers();
        logic [7:0] v;
        reset();
        expect_rd("TIMA after reset", TIMA, 8'h00);
        expect_rd("TMA after reset",  TMA,  8'h00);
        expect_rd("TAC after reset (unused bits read 1)", TAC, 8'hF8);
        wr(TMA, 8'h5A);
        wr(TIMA, 8'hC3);
        expect_rd("TMA read back",  TMA,  8'h5A);
        expect_rd("TIMA read back (timer off)", TIMA, 8'hC3);
        wr(TAC, 8'hFB);                                    // off, speed 3
        expect_rd("TAC keeps bits 2:0 only", TAC, 8'hFB);
        wr(TAC, 8'h02);
        expect_rd("TAC unused bits read 1", TAC, 8'hFA);
        idle(300);
        expect_rd("TIMA does not count while TAC bit 2 is 0", TIMA, 8'hC3);
        wr(IDLE, 8'h77);                                   // not our address
        expect_rd("TMA after a write elsewhere", TMA, 8'h5A);
        rd(DIV, v);
        checks++;
        if (v == 8'h00) begin
            errors++;
            $display("FAIL DIV never moved: it must count even when TIMA is off");
        end
    endtask

    task automatic test_div();
        int n;
        reset();
        wait_change(DIV, 200, n);
        wait_change(DIV, 200, n);
        // wait_change's own first read uses one M-cycle after the change
        check("DIV period in M-cycles", n + 1, 64);
        idle(500);
        wr(DIV, 8'hA5);
        expect_rd("DIV after a write of A5 (any write clears it)", DIV, 8'h00);
        wait_change(DIV, 200, n);
        checks++;
        if (n < 61 || n > 64) begin
            errors++;
            $display("FAIL DIV write must clear the hidden low byte too: next DIV step after about %0d M-cycles, expected about 63", n);
        end
    endtask

    task automatic test_speeds();
        static int period [4] = '{256, 4, 16, 64};
        int n;
        logic [7:0] a, b;
        for (int s = 0; s < 4; s++) begin
            reset();
            wr(TAC, 8'(4 + s));
            wait_change(TIMA, 600, n);
            rd(TIMA, a);
            idle(20 * period[s] - 1);
            rd(TIMA, b);
            check($sformatf("TIMA steps in 20 periods of %0d M-cycles (TAC = %0d)", period[s], 4 + s),
                  int'(8'(b - a)), 20);
        end
    endtask

    task automatic test_overflow();
        logic [7:0] v;
        int n0;
        reset();
        wr(TMA,  8'hF0);
        wr(TIMA, 8'hFD);
        wr(DIV,  8'h00);
        wr(TAC,  8'h06);                                   // 16 M-cycles per step
        idle(16 * 2);                                      // TIMA = FF
        expect_rd("TIMA before the overflow", TIMA, 8'hFF);
        check("no interrupt before the overflow", n_irq, 0);
        idle(16 + 4);                                      // overflow, and time to reload
        expect_rd("TIMA after the overflow (reloaded from TMA)", TIMA, 8'hF0);
        check("interrupts after one overflow", n_irq, 1);
        idle(16 * 16 * 3);                                 // 16 steps per overflow now
        check("interrupts after three more overflows", n_irq, 4);

        /* Fastest case: an overflow every 4 M-cycles, so irq has to go back to 0 in between */
        wr(TAC,  8'h00);
        wr(TMA,  8'hFF);
        wr(TIMA, 8'hFF);
        idle(8);
        wr(TAC,  8'h05);
        idle(40);
        n0 = n_irq;
        idle(4 * 50);
        check("interrupts in 200 M-cycles with TMA = FF, TAC = 5", n_irq - n0, 50);
        wr(TAC,  8'h00);
        idle(8);
        n0 = n_irq;
        idle(100);
        check("interrupts with the timer off", n_irq - n0, 0);
        rd(TIMA, v);
        check("TIMA with the timer off", int'(v), 255);
    endtask

    // TIMA counts when (selected bit of the 16-bit counter AND enable) falls, whatever the cause.
    task automatic test_falling_edges();
        /* DIV write while the selected bit is 1 / 0. TAC = 6: the bit is 1 in the second half
           of each 16 M-cycle period */
        for (int half = 0; half < 2; half++) begin
            reset();
            wr(TAC, 8'h06);
            wr(TIMA, 8'h10);
            wr(DIV, 8'h00);
            wr(TIMA, 8'h10);
            idle(half * 8 + 3);
            wr(DIV, 8'h00);
            idle(2);
            expect_rd(half == 1 ? "TIMA after a DIV write with the selected bit at 1 (counts once)"
                                : "TIMA after a DIV write with the selected bit at 0 (does not count)",
                      TIMA, half == 1 ? 8'h11 : 8'h10);
        end
        /* Turning the timer off while the selected bit is 1 / 0 */
        for (int half = 0; half < 2; half++) begin
            reset();
            wr(TAC, 8'h06);
            wr(DIV, 8'h00);
            wr(TIMA, 8'h10);
            idle(half * 8 + 3);
            wr(TAC, 8'h02);
            idle(40);
            expect_rd(half == 1 ? "TIMA after turning the timer off with the selected bit at 1 (counts once)"
                                : "TIMA after turning the timer off with the selected bit at 0 (does not count)",
                      TIMA, half == 1 ? 8'h11 : 8'h10);
        end
        /* A DIV write restarts the period */
        reset();
        wr(TAC, 8'h06);
        wr(DIV, 8'h00);
        wr(TIMA, 8'h10);
        repeat (10) begin
            idle(5);
            wr(DIV, 8'h00);
        end
        expect_rd("TIMA when DIV is cleared every 6 M-cycles (never counts)", TIMA, 8'h10);
    endtask

    initial begin
        if ($test$plusargs("dump")) begin
            $dumpfile("./build/gb_timer/tb/gb_timer_tb.vcd");
            $dumpvars(0, gb_timer_tb);
        end
        clk    = 1'b0;
        checks = 0;
        errors = 0;

        test_registers();
        test_div();
        test_speeds();
        test_overflow();
        test_falling_edges();

        if (errors != 0) $fatal(1, "gb_timer_tb: %0d of %0d checks FAILED", errors, checks);
        $display("gb_timer_tb: all %0d checks passed", checks);
        $finish;
    end

endmodule

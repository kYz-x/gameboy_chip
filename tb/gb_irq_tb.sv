// Self-checking testbench for gb_irq.
// Run with:  make run DUT_NAME=gb_irq
//
// Timing assumed here:
//   - m_cycle is high on the last of every four clk cycles.
//   - Bus accesses and irq_ack are held for one whole M-cycle.
//   - Read data is combinational.
//   - A source may change on any clk. Each rising edge sets its IF bit once,
//     within a few M-cycles. The exact latency is not checked.
//
// Not checked (latency dependent or undecided): a new edge colliding with an
// ack or CPU write of the same IF bit, and a source already high at reset.
module gb_irq_tb
    import gb_cpu_pkg::*;
;

    localparam logic [15:0] ADDR_IF    = 16'hFF0F;
    localparam logic [15:0] ADDR_IE    = 16'hFFFF;
    localparam logic [15:0] ADDR_OTHER = 16'hC000;

    localparam int SETTLE = 4;  // M-cycles for a short event to reach IF

    logic          clk;
    logic          rst_n;
    logic [1:0]    phase;       // clk position inside the M-cycle

    /* DUT inputs */
    logic          m_cycle;
    logic [4:0]    src;         // {joypad, serial, timer, lcd, vblank}
    logic [4:0]    irq_ack;
    bus_mosi_if_t  bi;

    /* DUT outputs */
    logic [4:0]    irq_req;
    bus_miso_if_t  bo;

    /* Pending source events, in clk cycles */
    int ev_delay [5];
    int ev_width [5];

    int checks, errors;

    initial begin
        $dumpfile("./build/gb_irq/tb/gb_irq_tb.vcd");
        $dumpvars(0, gb_irq_tb);
    end

    gb_irq dut (
        .clk     (clk),
        .rst_n   (rst_n),
        .m_cycle (m_cycle),
        .vblank  (src[0]),
        .lcd     (src[1]),
        .timer   (src[2]),
        .serial  (src[3]),
        .joypad  (src[4]),
        .irq_ack (irq_ack),
        .irq_req (irq_req),
        .bi      (bi),
        .bo      (bo)
    );

    always #5 clk <= ~clk;

    assign m_cycle = (phase == 2'd3);

    /* ---- Helpers ---- */

    task automatic check(input string what, input logic [7:0] got, input logic [7:0] exp);
        checks++;
        if (got !== exp) begin
            errors++;
            $display("FAIL @%0t  %s: got %02h, expected %02h", $time, what, got, exp);
        end
    endtask

    // One clk. All inputs change on the falling edge.
    task automatic tick();
        @(negedge clk);
        phase = phase + 2'd1;
        for (int i = 0; i < 5; i++) begin
            src[i] = 1'b0;
            if (ev_delay[i] > 0) begin
                ev_delay[i]--;
            end else if (ev_width[i] > 0) begin
                src[i] = 1'b1;
                ev_width[i]--;
            end
        end
    endtask

    task automatic idle_bus();
        irq_ack = '0;
        bi      = '0;
        bi.rw   = BUS_IDLE;
    endtask

    // One M-cycle with whatever is on the bus, then go idle.
    task automatic mcycle();
        repeat (4) tick();
        idle_bus();
    endtask

    task automatic wait_mcycles(input int n);
        repeat (n) mcycle();
    endtask

    // Schedule a high period on every source in the mask.
    task automatic start_event(input logic [4:0] mask, input int delay, input int width);
        for (int i = 0; i < 5; i++) begin
            if (mask[i]) begin
                ev_delay[i] = delay;
                ev_width[i] = width;
            end
        end
    endtask

    task automatic bus_write(input logic [15:0] addr, input logic [7:0] data);
        bi.addr = addr;
        bi.data = data;
        bi.rw   = BUS_WRITE;
        mcycle();
    endtask

    task automatic ack(input logic [4:0] a);
        irq_ack = a;
        mcycle();
    endtask

    task automatic read_check(input string what, input logic [15:0] addr, input logic [7:0] exp);
        bi.addr = addr;
        bi.rw   = BUS_READ;
        #1;
        check(what, bo.data, exp);
        mcycle();
    endtask

    task automatic do_reset();
        idle_bus();
        for (int i = 0; i < 5; i++) begin
            ev_delay[i] = 0;
            ev_width[i] = 0;
        end
        src   = '0;
        rst_n = 1'b0;
        repeat (2) @(negedge clk);
        rst_n = 1'b1;
        phase = 2'd0;
    endtask

    /* ---- Tests ---- */

    task automatic test_reset();
        read_check("IF after reset", ADDR_IF, 8'hE0);
        read_check("IE after reset", ADDR_IE, 8'h00);
        check("irq_req after reset", {3'b0, irq_req}, 8'h00);
    endtask

    task automatic test_bus();
        bus_write(ADDR_IE, 8'hA5);
        bus_write(ADDR_IF, 8'h0A);
        read_check("read of another address", ADDR_OTHER, 8'hFF);   // not IE/IF: open bus
        bi.addr = ADDR_IF;      // address without a read
        #1;
        check("idle bus, IF address", bo.data, 8'hFF);          // no read: open bus
        mcycle();
        bus_write(ADDR_OTHER, 8'hFF);
        read_check("IF after write elsewhere", ADDR_IF, 8'hEA);
        read_check("IE after write elsewhere", ADDR_IE, 8'hA5);

        bus_write(ADDR_IE, 8'hFF);
        read_check("IE all ones", ADDR_IE, 8'hFF);
        bus_write(ADDR_IE, 8'hE0);
        read_check("IE upper bits", ADDR_IE, 8'hE0);
        check("upper IE bits request nothing", {3'b0, irq_req}, 8'h00);

        bus_write(ADDR_IF, 8'h1F);
        read_check("CPU sets IF", ADDR_IF, 8'hFF);
        bus_write(ADDR_IF, 8'h00);
        read_check("CPU clears IF", ADDR_IF, 8'hE0);
    endtask

    task automatic test_request_masking();
        bus_write(ADDR_IF, 8'h15);
        for (int e = 0; e < 32; e++) begin
            bus_write(ADDR_IE, 8'(e));
            check($sformatf("irq_req, IE=%02h", e), {3'b0, irq_req}, 8'(e) & 8'h15);
        end
    endtask

    // Every source, starting at every phase, several widths: set exactly once.
    task automatic test_edges();
        int widths [6] = '{1, 2, 3, 4, 5, 9};
        for (int i = 0; i < 5; i++) begin
            for (int d = 0; d < 4; d++) begin
                foreach (widths[w]) begin
                    string name = $sformatf("source %0d, delay %0d, width %0d", i, d, widths[w]);
                    start_event(5'b1 << i, d, widths[w]);
                    wait_mcycles(SETTLE);
                    read_check({name, ": set"}, ADDR_IF, 8'hE0 | (8'h1 << i));
                    ack(5'b1 << i);
                    wait_mcycles(SETTLE);
                    read_check({name, ": only once"}, ADDR_IF, 8'hE0);
                end
            end
        end
    endtask

    // A source that stays high counts once. A new rise counts again.
    task automatic test_held_source();
        for (int d = 0; d < 4; d++) begin
            start_event(5'b00100, d, 60);
            wait_mcycles(SETTLE);
            read_check("held source sets IF", ADDR_IF, 8'hE4);
            ack(5'b00100);
            wait_mcycles(SETTLE);
            read_check("still high after ack", ADDR_IF, 8'hE0);
            wait_mcycles(10);
            read_check("after the fall", ADDR_IF, 8'hE0);

            start_event(5'b00100, d, 1);
            wait_mcycles(SETTLE);
            read_check("second rise", ADDR_IF, 8'hE4);
            ack(5'b00100);
        end
    endtask

    task automatic test_ack();
        bus_write(ADDR_IF, 8'h1F);
        ack(5'b00100);
        read_check("ack clears only its bit", ADDR_IF, 8'hFB);

        // An edge on one source must survive an ack of another, at any offset.
        for (int d = 0; d < 12; d++) begin
            bus_write(ADDR_IF, 8'h01);
            start_event(5'b00100, d, 1);
            mcycle();
            ack(5'b00001);
            wait_mcycles(SETTLE);
            read_check($sformatf("edge around ack, delay %0d", d), ADDR_IF, 8'hE4);
        end
    endtask

    // Bus and ack must do nothing on clocks where m_cycle is low.
    task automatic test_enable();
        bus_write(ADDR_IF, 8'h05);
        bus_write(ADDR_IE, 8'h03);

        bi.addr = ADDR_IE;  bi.data = 8'hFF;  bi.rw = BUS_WRITE;
        repeat (3) tick();      // phases without the enable
        idle_bus();             // gone before the enabled clk edge
        tick();
        read_check("IE write without enable", ADDR_IE, 8'h03);

        bi.addr = ADDR_IF;  bi.data = 8'h1A;  bi.rw = BUS_WRITE;
        repeat (3) tick();
        idle_bus();
        tick();
        read_check("IF write without enable", ADDR_IF, 8'hE5);

        irq_ack = 5'b00001;
        repeat (3) tick();
        idle_bus();
        tick();
        read_check("ack without enable", ADDR_IF, 8'hE5);
    endtask

    // Random operations, one at a time, checked once things have settled.
    task automatic test_random(input int ops);
        logic [4:0] m_if;
        logic [7:0] m_ie;
        logic [4:0] mask;
        logic [7:0] data;

        do_reset();
        m_if = '0;
        m_ie = '0;

        repeat (ops) begin
            mask = 5'($urandom);
            data = 8'($urandom);
            case ($urandom % 5)
                0: begin
                    start_event(mask, int'($urandom % 4), 1 + int'($urandom % 8));
                    m_if |= mask;
                end
                1: begin
                    ack(mask);
                    m_if &= ~mask;
                end
                2: begin
                    bus_write(ADDR_IF, data);
                    m_if = data[4:0];
                end
                3: begin
                    bus_write(ADDR_IE, data);
                    m_ie = data;
                end
                default: bus_write(ADDR_OTHER, data);
            endcase

            wait_mcycles(SETTLE);
            read_check("random: IF", ADDR_IF, {3'b111, m_if});
            read_check("random: IE", ADDR_IE, m_ie);
            check("random: irq_req", {3'b0, irq_req}, {3'b0, m_if & m_ie[4:0]});
        end
    endtask

    initial begin
        clk    = 1'b0;
        phase  = 2'd0;
        checks = 0;
        errors = 0;

        do_reset();  test_reset();
        do_reset();  test_bus();
        do_reset();  test_request_masking();
        do_reset();  test_edges();
        do_reset();  test_held_source();
        do_reset();  test_ack();
        do_reset();  test_enable();
        do_reset();  test_reset();      // reset clears state left by earlier tests
        test_random(1000);

        if (errors != 0) $fatal(1, "gb_irq_tb: %0d of %0d checks FAILED", errors, checks);
        $display("gb_irq_tb: all %0d checks passed", checks);
        $finish;
    end

endmodule

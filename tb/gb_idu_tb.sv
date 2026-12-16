// Self-checking testbench for gb_idu. Exhaustive: every input combination.
// Run with:  make run DUT_NAME=gb_idu
// Waves:     build/gb_idu/tb/gb_idu_tb +dump
//
// Behaviour assumed here:
//   - IDU_OP_OFF: val_out = val_in.
//   - IDU_OP_INC: val_out = val_in + 1.
//   - IDU_OP_DEC: val_out = val_in - 1.
//   - IDU_OP_ADJ: val_out = val_in + carry - z_sign.
//   - Arithmetic wraps at 16 bits.
module gb_idu_tb
    import gb_cpu_pkg::*;
;

    localparam int MAX_REPORTS = 10;

    /* DUT inputs */
    iduop_t      idu_op;
    logic        carry;
    logic        z_sign;
    logic [15:0] val_in;

    /* DUT output */
    logic [15:0] val_out;

    int checks, errors;

    gb_idu dut (
        .idu_op  (idu_op),
        .carry   (carry),
        .z_sign  (z_sign),
        .val_in  (val_in),
        .val_out (val_out)
    );

    function automatic logic [15:0] expected();
        int delta;
        case (idu_op)
            IDU_OP_INC: delta = 1;
            IDU_OP_DEC: delta = -1;
            IDU_OP_ADJ: delta = int'(carry) - int'(z_sign);
            default:    delta = 0;
        endcase
        return 16'(int'(val_in) + delta);
    endfunction

    initial begin
        if ($test$plusargs("dump")) begin
            $dumpfile("./build/gb_idu/tb/gb_idu_tb.vcd");
            $dumpvars(0, gb_idu_tb);
        end

        checks = 0;
        errors = 0;

        // ctl = {idu_op, carry, z_sign}
        for (int ctl = 0; ctl < 16; ctl++) begin
            idu_op          = iduop_t'(ctl[3:2]);
            {carry, z_sign} = 2'(ctl);
            for (int v = 0; v < 65536; v++) begin
                val_in = 16'(v);
                #1;
                checks++;
                if (val_out !== expected()) begin
                    errors++;
                    if (errors <= MAX_REPORTS)
                        $display("FAIL idu_op=%s carry=%b z_sign=%b val_in=%04h: got %04h, expected %04h",
                                 idu_op.name(), carry, z_sign, val_in, val_out, expected());
                end
            end
        end

        if (errors != 0) $fatal(1, "gb_idu_tb: %0d of %0d checks FAILED", errors, checks);
        $display("gb_idu_tb: all %0d checks passed", checks);
        $finish;
    end

endmodule

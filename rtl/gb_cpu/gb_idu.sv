
module gb_idu 
    import gb_cpu_pkg::*;
(
    /* Controller */
    input iduop_t idu_op,

    /* Register File */
    input  logic carry,
    input  logic z_sign,

    /* Bus Address */
    input  logic [15:0] val_in,
    output logic [15:0] val_out
);
    logic [15:0] delta;

    assign val_out = val_in + delta;

    always_comb begin             
        unique case (idu_op)                    
            IDU_OP_ADJ:
                if      (carry & ~z_sign) delta = 16'b1;
                else if (~carry & z_sign) delta = '1;
                else                      delta = '0;
            IDU_OP_INC: delta = 16'b1;
            IDU_OP_DEC: delta = '1;
            IDU_OP_OFF: delta = '0;
        endcase
    end

endmodule

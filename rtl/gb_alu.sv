/*
 *  Game Boy ALU (Arithmetic Logic Unit)
 */
    

module gb_alu 
    import gb_alu_pkg::*;
(
    input  logic [ALU_OP_WIDTH-1:0] op,         // Operation code
    input  logic [7:0] a,
    input  logic [7:0] b,
    input  logic [3:0] flags_in,   // {Z, N, H, C}
    output logic [7:0] result,
    output logic [3:0] flags_out   // {Z, N, H, C}
);

    logic z_in, n_in, h_in, c_in;
    logic z_out, n_out, h_out, c_out;

    assign {z_in, n_in, h_in, c_in} = flags_in;
    assign flags_out = {z_out, n_out, h_out, c_out};

    always_comb begin
        logic [4:0] half_sum;

        case (op)
            ALU_ADD: begin                // Addition
                {c_out, result} = {1'b0, a} + {1'b0, b} + {8'b0,c_in};
                half_sum = {1'b0, a[3:0]} + {1'b0, b[3:0]} + {4'b0, c_in};
                {z_out, n_out, h_out} = {result == 8'b0, 1'b0, half_sum[4]};
            end
            default: {c_out, z_out, n_out, h_out, result} = '0;    // Default case
        endcase
    end
endmodule

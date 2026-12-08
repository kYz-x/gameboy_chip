/*
 *  Game Boy ALU (Arithmetic Logic Unit)
 */
    

module gb_alu 
    import gb_alu_pkg::*;
(
    input  logic [4:0] op,         // Operation code
    input  logic [7:0] a,
    input  logic [7:0] b,
    input  logic [3:0] flags_in,   // {Z, N, H, C}
    output logic [7:0] result,
    output logic [3:0] flags_out   // {Z, N, H, C}
);

    logic z_in, n_in, h_in, c_in;
    logic z_out, n_out, h_out, c_out;

    assign {z_in, n_in, h_in, c_in} = flags_in;
    assign {z_out, n_out, h_out, c_out} = '0;
    assign flags_out = {z_out, n_out, h_out, c_out};

    always_comb begin
        case (op)
            ALU_ADD: result = a + b; // Addition
            ALU_SUB: result = a - b; // Subtraction
            ALU_AND: result = a & b; // Bitwise AND
            ALU_OR:  result = a | b; // Bitwise OR
            ALU_XOR: result = a ^ b; // Bitwise XOR
            default: result = '0; // Default case
        endcase
    end
endmodule

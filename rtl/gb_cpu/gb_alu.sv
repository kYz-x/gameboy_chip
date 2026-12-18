/*
 *  Game Boy ALU (Arithmetic Logic Unit)
 */
    
module gb_alu 
    import gb_cpu_pkg::*;
(
    input  aluop_t op,                          // Operation code
    input  logic [7:0] a,
    input  logic [7:0] b,
    input  logic [3:0] flags_in,                // {Z, N, H, C}
    output logic [7:0] result,
    output logic [3:0] flags_out   
);

    logic z_in, n_in, h_in, c_in;
    logic z_out, n_out, h_out, c_out;
    logic h_carry, c_carry, cin, sub, left;
    logic [3:0] hi, lo;
    logic [7:0] adj;

    assign {z_in, n_in, h_in, c_in} = flags_in;
    assign flags_out = {z_out, n_out, h_out, c_out};

    always_comb begin
        {hi, lo, h_carry, c_carry, cin, sub, left, adj} = '0;

        case (op)

            /* Arithmetic Operations */
            ALU_ADD, ALU_ADC, ALU_SUB, ALU_CP, ALU_SBC: begin                                                    
                sub = (op == ALU_SUB) | (op == ALU_SBC) | (op == ALU_CP);                                        // is it a subtraction operation?
                
                cin = (op == ALU_ADC) ?  c_in :                                                                  // For ADC, we need to add the carry flag, so we use it directly
                      (op == ALU_SBC) ? ~c_in : sub;                                                             // For SBC, we need to subtract the carry flag, so we invert it for the addition. And for subtraction, we need to add 1 for the two's complement, so we set it to 1
                
                {h_carry, lo} = {1'b0, a[3:0]} + {1'b0, b[3:0] ^ {4{sub}}} + {4'b0, cin};
                {c_carry, hi} = {1'b0, a[7:4]} + {1'b0, b[7:4] ^ {4{sub}}} + {4'b0, h_carry};
                
                result = {hi, lo};
                {z_out, n_out, h_out, c_out} = {{hi, lo} == 8'b0, sub, (sub ^ h_carry), (sub ^ c_carry)};       // For subtraction, the half-carry and carry flags are inverted for the burrow flag behavior.
            end

            /* Logical Operations */
            ALU_AND:  begin
                result = a & b;
                {z_out, n_out, h_out, c_out} = {result == 8'b0, 1'b0, 1'b1, 1'b0};
            end
            ALU_XOR:  begin
                result = a ^ b;
                {z_out, n_out, h_out, c_out} = {result == 8'b0, 1'b0, 1'b0, 1'b0};
            end
            ALU_OR:  begin
                result = a | b;
                {z_out, n_out, h_out, c_out} = {result == 8'b0, 1'b0, 1'b0, 1'b0};
            end
            ALU_CPL: begin
                result = ~a;
                {z_out, n_out, h_out, c_out} = {z_in, 1'b1, 1'b1, c_in};
            end

            /* Rotate and Shift Operations */         //TODO: don't forget to implement the zero flag set to zero for accumulator operations in the sequencer
            ALU_RLC, ALU_RRC, ALU_RL, ALU_RR, ALU_SLA, ALU_SRA, ALU_SRL: begin
                left = (op == ALU_RLC) | (op == ALU_RL) | (op == ALU_SLA);                                // is it a left rotation or shift operation?
                unique case (op)
                    ALU_RLC: 
                        result = {a[6:0], a[7]};
                    ALU_RRC: 
                        result = {a[0], a[7:1]};
                    ALU_RL: 
                        result = {a[6:0], c_in};
                    ALU_RR: 
                        result = {c_in, a[7:1]};
                    ALU_SLA: 
                        result = a << 1;
                    ALU_SRA: 
                        result = {a[7], a[7:1]};
                    ALU_SRL: 
                        result = a >> 1;
                    default:
                        result = a;
                endcase
                {z_out, n_out, h_out, c_out} = {result == 8'b0, 1'b0, 1'b0, (left ? a[7] : a[0])};
            end

            /* Swap Operation */
            ALU_SWAP: begin
                result = {a[3:0], a[7:4]};
                {z_out, n_out, h_out, c_out} = {result == 8'b0, 1'b0, 1'b0, 1'b0};
            end

            /* Bit Operations */
            ALU_BIT: begin
                result = a;
                {z_out, n_out, h_out, c_out} = {~a[b[2:0]], 1'b0, 1'b1, c_in};
            end
            ALU_RES: begin
                result = a & ~(1 << b[2:0]);
                {z_out, n_out, h_out, c_out} = {z_in, n_in, h_in, c_in};
            end 
            ALU_SET: begin
                result = a | (1 << b[2:0]);
                {z_out, n_out, h_out, c_out} = {z_in, n_in, h_in, c_in};
            end

            /* Increment and Decrement Operations */
            ALU_INC: begin

                {h_carry, lo} = {1'b0, a[3:0]} + 5'b1;                                                // Taking the half carry into account (same as the arithmetic operations)
                {c_carry, hi} = {1'b0, a[7:4]} + {4'b0, h_carry};
                
                result = {hi, lo};
                {z_out, n_out, h_out, c_out} = {{hi, lo} == 8'b0, 1'b0, h_carry, c_in};
            end
            ALU_DEC: begin
                result = a - 8'd1;
                {z_out, n_out, h_out, c_out} = {result == 8'b0, 1'b1, (a[3:0] == 4'b0), c_in};         // The half-carry flag is set if the lower nibble of a is 0, because we are subtracting 1 from it.
            end

            /* Decimal Adjust Accumulator (DAA) */
            ALU_DAA:  begin
                c_carry = c_in;

                if (n_in) begin                                                                         // Algorithm, don't ask me why
                    adj = (h_in ? 8'd6 : 0) + (c_in ? 8'h60 : 0);
                    result = a - adj;
                end else begin
                    c_carry = c_in || (a > 8'h99);
                    adj = (h_in || (a[3:0] > 4'd9) ? 8'd6    : 0) +
                          (c_carry ? 8'h60 : 0);
                    result = a + adj;
                end

                {z_out, n_out, h_out, c_out} = {result == 8'b0, n_in, 1'b0, c_carry};
            end
            
            /* Carry Flag Operations */
            ALU_SCF: begin
                result = a;
                {z_out, n_out, h_out, c_out} = {z_in, 1'b0, 1'b0, 1'b1};
            end
            ALU_CCF: begin
                result = a;
                {z_out, n_out, h_out, c_out} = {z_in, 1'b0, 1'b0, ~c_in};
            end

            default: {c_out, z_out, n_out, h_out, result} = {c_in, z_in, n_in, h_in, a};                           // Default case
        endcase
    end
endmodule

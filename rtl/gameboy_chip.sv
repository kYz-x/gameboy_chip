/*
*  Test module for the project skeleton
*/

module gameboy_chip  #(
    parameter int WIDTH = 8          // COMPARE/COUNT width (1..32)
) (
    input  logic clk,
    input  logic rst_n,
    input  logic [7:0] data_in,
    output logic [7:0] data_out
);

    logic [WIDTH-1:0] data_out_reg;

    /**** PLACEHOLDER (see gb_cpu.sv) ****/

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            data_out_reg <= '0;
        end else begin
            data_out_reg <= data_in;
        end
    end

    assign data_out = data_out_reg;

endmodule

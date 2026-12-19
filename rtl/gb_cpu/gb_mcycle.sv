/*
*  gb_mcycle: Generate M-Cycle enable every 4 cycles of clk, in order
*             for the cpu to synchronize on Machine Cycles (M-cycles)
*/


module gb_mcycle(
    input logic clk,
    input logic rst_n,
    output logic mcycle_en
);
    logic [1:0] counter;

    assign mcycle_en = (counter == 2'd3);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) counter <= '0;
        else counter <= counter + 2'b01;
    end

endmodule

/*
 * GameBoy Timer
 *
 * Bus slave with four registers:
 *   FF04 DIV   upper byte of a free-running 16-bit counter, any write clears all 16 bits
 *   FF05 TIMA  timer counter, reloaded from TMA on overflow
 *   FF06 TMA   reload value
 *   FF07 TAC   bit 2: enable, bits 1:0: TIMA period, unused bits read 1
 *
 *   TAC[1:0]   counter bit   TIMA period
 *      00           9        256 M-cycles
 *      01           3          4 M-cycles
 *      10           5         16 M-cycles
 *      11           7         64 M-cycles
 *
 * The counter goes up by 4 every M-cycle, even when TIMA is disabled. TIMA has no prescaler
 * of its own: it is driven by one bit of this counter.
 *
 * Reads are combinational, and return FF at any other address. Writes land at the end of the
 * M-cycle. irq is high for one M-cycle per TIMA overflow.
 *
 * Known differences from the hardware:
 *   - TIMA counts when the selected bit rises, not when (bit AND enable) falls. The period is
 *     right, but the phase relative to DIV is not, nor are some DIV and TAC write side effects.
 *   - On overflow, TIMA goes straight from FF to TMA. The hardware reads 00 for one M-cycle
 *     before the reload and the interrupt.
 */


module gb_timer 
    import gb_cpu_pkg::*;
(
    /* Clock & Reset */
    input logic clk,
    input logic rst_n,

    /* M-Cycle Enable */
    input logic m_cycle,

    /* IRQ Signal */
    output logic irq,

    /* Bus Interface */
    input  bus_mosi_if_t bi,
    output bus_miso_if_t bo
);
    localparam logic [15:0] DIV_ADDR  = 16'hFF04;
    localparam logic [15:0] TIMA_ADDR = 16'hFF05;
    localparam logic [15:0] TMA_ADDR  = 16'hFF06;
    localparam logic [15:0] TAC_ADDR  = 16'hFF07;

    logic [15:0] div_timer, div_timer_next;
    logic [7:0] tima, tma, tac;
    logic [7:0] tima_next, tma_next, tac_next;
    logic tima_en, tima_incr;
    logic [1:0] tac_mode;

    assign tima_en  = tac[2];
    assign tac_mode = tac[1:0];

    always_comb begin
        div_timer_next = div_timer + 4;
        tma_next = tma;
        tac_next = tac;
        bo.data  = '1;

        /* IRQ when TIMA overflow */
        if (tima_incr && (tima == 8'hFF)) begin
            tima_next = tma;
            irq       = '1;
        end else begin
            tima_next = tima + tima_incr;
            irq       = '0;
        end

        /* Registers Read/Write */
        if (bi.rw == BUS_WRITE) begin 
            unique case (bi.addr)
                DIV_ADDR:  div_timer_next = '0;
                TIMA_ADDR: tima_next = bi.data;
                TMA_ADDR:  tma_next  = bi.data;
                TAC_ADDR:  tac_next  = bi.data;
                default: ;
            endcase
        end else if (bi.rw == BUS_READ) 
            unique case (bi.addr) 
                DIV_ADDR:  bo.data = div_timer[15:8];
                TIMA_ADDR: bo.data = tima;
                TMA_ADDR:  bo.data = tma;
                TAC_ADDR:  bo.data = {5'b11111, tac[2:0]};
                default: bo.data = '1;
            endcase
    end

    /* TIMA increment */
    always_comb begin
        if (tima_en) 
            unique case (tac_mode)
                2'b00: tima_incr = div_timer[9:0]  == 10'b1000000000;
                2'b01: tima_incr = div_timer[3:0]  == 4'b1000;
                2'b10: tima_incr = div_timer[5:0]  == 6'b100000;
                2'b11: tima_incr = div_timer[7:0]  == 8'b10000000;
            endcase
        else tima_incr = '0;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            div_timer  <= '0;
            tma        <= '0;
            tac        <= '0;
            tima       <= '0;
        end else if (m_cycle) begin
            div_timer  <= div_timer_next;
            tma        <= tma_next;
            tac        <= tac_next;
            tima       <= tima_next;
        end
    end

endmodule

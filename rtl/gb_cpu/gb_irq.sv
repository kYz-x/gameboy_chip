
module gb_irq
    import gb_cpu_pkg::*;
(
    /* Clock & Reset */
    input logic clk,
    input logic rst_n,

    /* */
    input logic m_cycle,

    /* Interrupt */
    input logic vblank,
    input logic lcd,
    input logic timer,
    input logic serial,
    input logic joypad,

    /* Interrupt Management */
    input  logic [4:0] irq_ack,
    output logic [4:0] irq_req,

    /* Bus Interface */
    input  bus_mosi_if_t bi,
    output bus_miso_if_t bo
);

    localparam logic [15:0] IE_ADDR = 16'hFFFF;
    localparam logic [15:0] IF_ADDR = 16'hFF0F;

    logic [4:0] if_, if_next, if_new;
    logic [7:0] ie, ie_next;
    logic [4:0] irq_vector_r [4:0], irq_vector;

    assign irq_req = if_ & ie[4:0];
    assign irq_vector = {joypad, serial, timer, lcd, vblank};

    always_comb begin
        if_new = '0;

        /* Inside M-cycle edge detection */
        for(int i = $bits(if_new)-1; i >= 0; i--)
            for(int j = $size(irq_vector_r)-1; j > 0; j--) 
              if_new[i] = if_new[i] | (~irq_vector_r[j][i] & irq_vector_r[j-1][i]); 
        
        if ((bi.rw == BUS_WRITE) & (bi.addr == IF_ADDR))
            if_next = bi.data[4:0] | if_new;
        else
            if_next = (if_ & ~irq_ack) | if_new;

        /* IE Register */
        if ((bi.rw == BUS_WRITE) & (bi.addr == IE_ADDR))
            ie_next = bi.data;
        else
            ie_next = ie;

        if ((bi.rw == BUS_READ) & (bi.addr == IF_ADDR))
            bo.data = {3'b111, if_};
        else if ((bi.rw == BUS_READ) & (bi.addr == IE_ADDR))
            bo.data = ie;
        else
            bo.data = '0;

    end 

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            if_ <= '0;
            ie  <= '0;
        end else begin
            if (m_cycle) begin
                if_    <= if_next;
                ie     <= ie_next;
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < $size(irq_vector_r); i++)
                irq_vector_r[i] <= '0;
        end else begin
            irq_vector_r[4:1] <= irq_vector_r[3:0];
            irq_vector_r[0] <= irq_vector;
        end
    end

   
endmodule

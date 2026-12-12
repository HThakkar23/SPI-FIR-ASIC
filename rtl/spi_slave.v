`timescale 1ns / 1ps
//
// SPI mode 0 slave, oversampled in the system clock domain.
//
// SCLK, CS_N and MOSI are asynchronous to clk, so all three pass through
// the same 2-FF synchronizer depth and SCLK edges are detected with one
// extra flop. Keeping the whole chip on one clock means one set of STA
// constraints and no SCLK-domain logic to sign off separately; the cost is
// a minimum clk:SCLK ratio (see README "SPI timing budget").
//
// Framing (MSB first, CS_N low for the whole transfer):
//   byte 0      : {rw, 3'b000, addr[3:0]}   rw = 1 write, 0 read
//   byte 1..n   : data, address auto-increments after every data byte
//
// For reads, the first data byte is loaded into the shift register on the
// SCLK rising edge that completes the command byte, and the falling edge
// that follows it is skipped, so MISO already holds bit 7 well before the
// master's next rising edge.
//
module spi_slave (
    input  wire       clk,
    input  wire       rst,

    input  wire       sclk_in,
    input  wire       cs_n_in,
    input  wire       mosi_in,
    output wire       miso,

    output reg  [3:0] reg_addr,
    output reg        reg_wr,
    output reg  [7:0] reg_wdata,
    output reg        reg_rd,
    input  wire [7:0] reg_rdata
);

    // SCLK gets a third flop for edge detection; CS_N and MOSI only need
    // the 2-FF depth, which keeps them aligned with the detected edge.
    reg [2:0] sclk_s;
    reg [1:0] cs_s, mosi_s;
    always @(posedge clk) begin
        if (rst) begin
            sclk_s <= 3'b000;
            cs_s   <= 2'b11;
            mosi_s <= 2'b00;
        end else begin
            sclk_s <= {sclk_s[1:0], sclk_in};
            cs_s   <= {cs_s[0],     cs_n_in};
            mosi_s <= {mosi_s[0],   mosi_in};
        end
    end

    wire sclk_rise = (sclk_s[2:1] == 2'b01);
    wire sclk_fall = (sclk_s[2:1] == 2'b10);
    wire cs_active = !cs_s[1];
    wire mosi_bit  = mosi_s[1];

    reg [2:0] bit_cnt;
    reg [6:0] rx_shift;
    reg [7:0] tx_shift;
    reg       have_cmd;
    reg       is_write;
    reg       skip_fall;

    assign miso = cs_active ? tx_shift[7] : 1'b0;

    wire [7:0] rx_byte = {rx_shift, mosi_bit};

    always @(posedge clk) begin
        reg_wr <= 1'b0;
        reg_rd <= 1'b0;
        if (rst || !cs_active) begin
            bit_cnt   <= 3'd0;
            rx_shift  <= 7'd0;
            tx_shift  <= 8'd0;
            have_cmd  <= 1'b0;
            is_write  <= 1'b0;
            skip_fall <= 1'b0;
            if (rst) begin
                reg_addr  <= 4'd0;
                reg_wdata <= 8'd0;
            end
        end else begin
            if (sclk_rise) begin
                bit_cnt  <= bit_cnt + 3'd1;
                rx_shift <= rx_byte[6:0];
                if (bit_cnt == 3'd7) begin
                    if (!have_cmd) begin
                        have_cmd <= 1'b1;
                        is_write <= rx_byte[7];
                        reg_addr <= rx_byte[3:0];
                        if (!rx_byte[7]) begin
                            reg_rd    <= 1'b1;
                            skip_fall <= 1'b1;
                        end
                    end else if (is_write) begin
                        reg_wr    <= 1'b1;
                        reg_wdata <= rx_byte;
                    end else begin
                        reg_addr  <= reg_addr + 4'd1;
                        reg_rd    <= 1'b1;
                        skip_fall <= 1'b1;
                    end
                end
            end

            // reg_rd's data is captured the cycle after it pulses
            if (reg_rd)
                tx_shift <= reg_rdata;
            else if (sclk_fall) begin
                if (skip_fall)
                    skip_fall <= 1'b0;
                else
                    tx_shift <= {tx_shift[6:0], 1'b0};
            end

            if (reg_wr)
                reg_addr <= reg_addr + 4'd1;
        end
    end

endmodule

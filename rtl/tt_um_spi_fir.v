`timescale 1ns / 1ps
//
// Top level, using the TinyTapeout user-module pin interface so the
// hardened macro drops into a TinyTapeout tile slot unchanged.
//
//   ui_in[7:0]   sample_in      signed 8-bit stream input
//   uo_out[7:0]  out_byte       rounded, saturated 8-bit stream output
//   uio[0]  in   SPI CS_N
//   uio[1]  in   SPI MOSI
//   uio[2]  out  SPI MISO, high-Z (uio_oe[2] = 0) whenever CS_N is high
//   uio[3]  in   SPI SCLK
//   uio[4]  in   sample_valid   one-clock strobe, synchronous to clk
//   uio[5]  out  out_valid      one-clock strobe when uo_out updates
//   uio[6]  out  saturated      sticky status bit
//   uio[7]  out  busy
//
// The sample stream is synchronous to clk and gets one input register
// stage; the SPI pins are asynchronous and are synchronized inside
// spi_slave.
//
module tt_um_spi_fir (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);

    reg [1:0] rst_sync;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) rst_sync <= 2'b11;
        else        rst_sync <= {rst_sync[0], 1'b0};
    end
    wire rst = rst_sync[1];

    reg [7:0] sample_q;
    reg       sample_valid_q;
    always @(posedge clk) begin
        if (rst) begin
            sample_q       <= 8'd0;
            sample_valid_q <= 1'b0;
        end else begin
            sample_q       <= ui_in;
            sample_valid_q <= uio_in[4];
        end
    end

    wire [3:0]  reg_addr;
    wire        reg_wr, reg_rd;
    wire [7:0]  reg_wdata, reg_rdata;
    wire        miso;

    wire [63:0] coef_flat;
    wire [3:0]  out_shift;
    wire        clr;
    wire        sat_sticky;

    wire signed [18:0] result;
    wire        result_valid, sat_pulse, overrun_pulse, busy, sample_accepted;
    wire [7:0]  out_byte;

    spi_slave u_spi (
        .clk       (clk),
        .rst       (rst),
        .sclk_in   (uio_in[3]),
        .cs_n_in   (uio_in[0]),
        .mosi_in   (uio_in[1]),
        .miso      (miso),
        .reg_addr  (reg_addr),
        .reg_wr    (reg_wr),
        .reg_wdata (reg_wdata),
        .reg_rd    (reg_rd),
        .reg_rdata (reg_rdata)
    );

    fir_regs u_regs (
        .clk             (clk),
        .rst             (rst),
        .reg_addr        (reg_addr),
        .reg_wr          (reg_wr),
        .reg_wdata       (reg_wdata),
        .reg_rd          (reg_rd),
        .reg_rdata       (reg_rdata),
        .coef_flat       (coef_flat),
        .out_shift       (out_shift),
        .clr             (clr),
        .sat_sticky      (sat_sticky),
        .busy            (busy),
        .overrun_pulse   (overrun_pulse),
        .sat_pulse       (sat_pulse),
        .sample_accepted (sample_accepted),
        .result          (result)
    );

    fir_core #(.TAPS(8)) u_core (
        .clk             (clk),
        .rst             (rst),
        .clr             (clr),
        .coef_flat       (coef_flat),
        .out_shift       (out_shift),
        .sample_in       (sample_q),
        .sample_valid    (sample_valid_q && ena),
        .result          (result),
        .result_valid    (result_valid),
        .out_byte        (out_byte),
        .sat_pulse       (sat_pulse),
        .overrun_pulse   (overrun_pulse),
        .busy            (busy),
        .sample_accepted (sample_accepted)
    );

    // MISO is gated by the raw CS_N pin, not the synchronized copy inside
    // spi_slave, so the slave lets go of a shared SPI bus the moment it is
    // deselected instead of two clocks later.
    wire cs_sel = !uio_in[0];

    assign uo_out  = out_byte;
    assign uio_out = {busy, sat_sticky, result_valid, 2'b00, miso & cs_sel, 2'b00};
    assign uio_oe  = {3'b111, 2'b00, cs_sel, 2'b00};

    wire _unused = &{uio_in[7:5], uio_in[2], 1'b0};

endmodule

`timescale 1ns / 1ps
//
// 8-tap FIR filter, signed 8-bit samples and coefficients, one shared
// multiply-accumulate unit stepped across all taps.
//
//   y[n] = sum_{k=0..7} c[k] * x[n-k]
//
// Full precision: an 8x8 signed product is 16 bits, and summing 8 of them
// adds ceil(log2(8)) = 3 bits, so the accumulator is 19 bits and can never
// overflow for any coefficient/sample combination.
//
// Throughput: a new sample is accepted on the last MAC cycle of the
// previous one, so the filter sustains exactly one sample every TAPS
// clocks. A sample that arrives while the MAC is mid-computation is
// dropped and reported on `overrun`, never silently queued.
//
// The 8-bit stream output is the 19-bit result arithmetically shifted
// right by `out_shift` with round-half-up, then saturated to [-128, 127].
//
module fir_core #(
    parameter integer TAPS = 8
) (
    input  wire              clk,
    input  wire              rst,
    input  wire              clr,

    input  wire [8*TAPS-1:0] coef_flat,
    input  wire [3:0]        out_shift,

    input  wire [7:0]        sample_in,
    input  wire              sample_valid,

    output reg  signed [18:0] result,
    output reg               result_valid,
    output reg  [7:0]        out_byte,
    output reg               sat_pulse,
    output reg               overrun_pulse,
    output reg               busy,
    output wire              sample_accepted
);

    reg signed [7:0]  x [0:TAPS-1];
    reg [2:0]         idx;
    reg signed [18:0] acc;

    wire signed [7:0]  coef_sel = coef_flat[8*idx +: 8];
    wire signed [15:0] product  = x[idx] * coef_sel;
    wire signed [18:0] acc_next = acc + {{3{product[15]}}, product};

    localparam [31:0] LAST_IDX = TAPS - 1;
    wire last_mac = busy && (idx == LAST_IDX[2:0]);
    wire accept   = sample_valid && (!busy || last_mac);
    assign sample_accepted = accept && !clr;

    // Output stage, one clock after the last MAC: round-half-up, shift and
    // saturate the registered sum. Keeping this off the multiply-accumulate
    // path is what closes timing at the slow corner (see README).
    reg                post_pending;
    wire signed [19:0] round_bias = (out_shift == 4'd0) ? 20'sd0 : (20'sd1 <<< (out_shift - 4'd1));
    wire signed [19:0] rounded    = {result[18], result} + round_bias;
    wire signed [19:0] shifted    = rounded >>> out_shift;
    wire               too_big    = (shifted > 20'sd127);
    wire               too_small  = (shifted < -20'sd128);
    wire [7:0]         sat_byte   = too_big ? 8'h7F : too_small ? 8'h80 : shifted[7:0];

    integer k;
    always @(posedge clk) begin
        result_valid  <= 1'b0;
        sat_pulse     <= 1'b0;
        overrun_pulse <= 1'b0;
        post_pending  <= 1'b0;

        if (post_pending && !rst) begin
            result_valid <= 1'b1;
            out_byte     <= sat_byte;
            sat_pulse    <= too_big || too_small;
        end

        if (rst || clr) begin
            for (k = 0; k < TAPS; k = k + 1)
                x[k] <= 8'sd0;
            idx      <= 3'd0;
            acc      <= 19'sd0;
            busy     <= 1'b0;
            if (rst) begin
                result   <= 19'sd0;
                out_byte <= 8'd0;
            end
        end else begin
            if (busy) begin
                if (last_mac) begin
                    result       <= acc_next;
                    post_pending <= 1'b1;
                    busy         <= 1'b0;
                end else begin
                    acc <= acc_next;
                    idx <= idx + 3'd1;
                end
            end

            if (sample_valid && busy && !last_mac)
                overrun_pulse <= 1'b1;

            if (accept) begin
                x[0] <= sample_in;
                for (k = 1; k < TAPS; k = k + 1)
                    x[k] <= x[k-1];
                idx  <= 3'd0;
                acc  <= 19'sd0;
                busy <= 1'b1;
            end
        end
    end

endmodule

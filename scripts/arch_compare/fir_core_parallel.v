`timescale 1ns / 1ps
//
// Comparison-only variant: the same 8-tap filter with all 8 multipliers in
// parallel and one sample per clock. Never taped out; synthesized next to
// fir_core.v by synth_compare.ys to measure the area cost of that choice.
//
module fir_core_parallel (
    input  wire        clk,
    input  wire        rst,
    input  wire [63:0] coef_flat,
    input  wire [7:0]  sample_in,
    input  wire        sample_valid,
    output reg  signed [18:0] result,
    output reg         result_valid
);
    reg signed [7:0] x [0:7];
    wire signed [15:0] p [0:7];
    genvar g;
    generate
        for (g = 0; g < 8; g = g + 1) begin : g_mul
            assign p[g] = x[g] * $signed(coef_flat[8*g +: 8]);
        end
    endgenerate

    wire signed [18:0] sum = p[0] + p[1] + p[2] + p[3] + p[4] + p[5] + p[6] + p[7];

    integer k;
    always @(posedge clk) begin
        result_valid <= 1'b0;
        if (rst) begin
            for (k = 0; k < 8; k = k + 1) x[k] <= 8'sd0;
            result <= 19'sd0;
        end else if (sample_valid) begin
            x[0] <= sample_in;
            for (k = 1; k < 8; k = k + 1) x[k] <= x[k-1];
            result       <= sum;
            result_valid <= 1'b1;
        end
    end
endmodule

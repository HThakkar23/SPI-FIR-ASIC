`timescale 1ns / 1ps
//
// SPI-visible register file for the FIR core.
//
//   0x0-0x7  COEF0..7   rw  signed tap coefficients, reset 0
//   0x8      CTRL       rw  [3:0] out_shift, [4] CLR (write 1, self clearing, reads 0)
//   0x9      STATUS     ro  [0] busy  [1] overrun  [2] saturated
//                            bits 1 and 2 are sticky, write 1 to clear
//   0xA      RESULT2    ro  result[18:16] sign extended; reading it snapshots
//   0xB      RESULT1    ro  result[15:8]  of the snapshot
//   0xC      RESULT0    ro  result[7:0]   of the snapshot
//   0xD      SAMPLES    ro  accepted sample count, wraps at 256
//   0xE      reserved   reads 0
//   0xF      ID         ro  8'hF1
//
// The 19-bit result is wider than one SPI byte, so a burst read starting
// at RESULT2 latches the whole value into a shadow register and RESULT1 /
// RESULT0 come from that shadow. A new sample finishing mid-read can never
// tear the three bytes apart.
//
module fir_regs (
    input  wire        clk,
    input  wire        rst,

    input  wire [3:0]  reg_addr,
    input  wire        reg_wr,
    input  wire [7:0]  reg_wdata,
    input  wire        reg_rd,
    output reg  [7:0]  reg_rdata,

    output wire [63:0] coef_flat,
    output wire [3:0]  out_shift,
    output reg         clr,
    output wire        sat_sticky,

    input  wire        busy,
    input  wire        overrun_pulse,
    input  wire        sat_pulse,
    input  wire        sample_accepted,
    input  wire [18:0] result
);

    localparam [7:0] ID_VALUE = 8'hF1;

    reg [7:0]  coef [0:7];
    reg [3:0]  shift_r;
    reg        overrun_st, sat_st;
    reg [15:0] shadow;
    reg [7:0]  sample_cnt;

    genvar g;
    generate
        for (g = 0; g < 8; g = g + 1) begin : g_coef
            assign coef_flat[8*g +: 8] = coef[g];
        end
    endgenerate
    assign out_shift  = shift_r;
    assign sat_sticky = sat_st;

    wire [7:0] status = {5'd0, sat_st, overrun_st, busy};

    always @(*) begin
        case (reg_addr)
            4'h0, 4'h1, 4'h2, 4'h3,
            4'h4, 4'h5, 4'h6, 4'h7: reg_rdata = coef[reg_addr[2:0]];
            4'h8: reg_rdata = {4'd0, shift_r};
            4'h9: reg_rdata = status;
            4'hA: reg_rdata = {{5{result[18]}}, result[18:16]};
            4'hB: reg_rdata = shadow[15:8];
            4'hC: reg_rdata = shadow[7:0];
            4'hD: reg_rdata = sample_cnt;
            4'hF: reg_rdata = ID_VALUE;
            default: reg_rdata = 8'd0;
        endcase
    end

    integer k;
    always @(posedge clk) begin
        clr <= 1'b0;
        if (rst) begin
            for (k = 0; k < 8; k = k + 1)
                coef[k] <= 8'd0;
            shift_r    <= 4'd0;
            overrun_st <= 1'b0;
            sat_st     <= 1'b0;
            shadow     <= 16'd0;
            sample_cnt <= 8'd0;
        end else begin
            if (reg_wr) begin
                case (reg_addr)
                    4'h0, 4'h1, 4'h2, 4'h3,
                    4'h4, 4'h5, 4'h6, 4'h7: coef[reg_addr[2:0]] <= reg_wdata;
                    4'h8: begin
                        shift_r <= reg_wdata[3:0];
                        clr     <= reg_wdata[4];
                    end
                    default: ;
                endcase
            end

            // set wins over a same-cycle write-1-to-clear
            if (overrun_pulse)
                overrun_st <= 1'b1;
            else if (reg_wr && reg_addr == 4'h9 && reg_wdata[1])
                overrun_st <= 1'b0;

            if (sat_pulse)
                sat_st <= 1'b1;
            else if (reg_wr && reg_addr == 4'h9 && reg_wdata[2])
                sat_st <= 1'b0;

            if (reg_rd && reg_addr == 4'hA)
                shadow <= result[15:0];

            if (sample_accepted)
                sample_cnt <= sample_cnt + 8'd1;
        end
    end

endmodule

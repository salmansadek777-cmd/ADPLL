`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Moving Average Filter (MAF) for loop switching   [orange: fast-lock]
// Averages the previous 64 CAPLL control codes.  The rounded
// average is applied to the DCO when CAPLL locks, and the rounding residue is
// handed to the SSPLL integrator so the DCO control word does not jump:
//   resid_q8 = (sum - 64*round(avg)) * 56     (56 = 7.44 MHz/0.531 MHz*256/64)
//==============================================================================
module moving_average_filter #(parameter [3:0] CODE_INIT = 4'd8)(
    input  wire        ckref,
    input  wire        rst_n,
    input  wire        en,
    input  wire        freeze,
    input  wire [3:0]  code_in,
    output wire [3:0]  maf_code,
    output wire signed [15:0] resid_q8
);
    reg [255:0] hist;                       // 64 x 4-bit shift register
    reg [9:0]   sum;
    wire [3:0]  oldest = hist[255:252];
    wire [9:0]  sum_n  = sum + {6'b0, code_in} - {6'b0, oldest};
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n)       begin hist <= {64{CODE_INIT}}; sum <= {CODE_INIT, 6'b0}; end
        else if (!en)     begin hist <= {64{CODE_INIT}}; sum <= {CODE_INIT, 6'b0}; end
        else if (!freeze) begin hist <= {hist[251:0], code_in}; sum <= sum_n; end
    end
    wire [9:0] rsum = sum + 10'd32;
    assign maf_code = rsum[9:6];
    wire signed [10:0] diff = $signed({1'b0, sum}) - $signed({1'b0, maf_code, 6'b0});
    assign resid_q8 = diff * 16'sd56;
endmodule

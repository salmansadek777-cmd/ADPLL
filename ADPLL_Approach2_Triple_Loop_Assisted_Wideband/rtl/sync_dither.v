`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: SYNC + Dither - runs on CKDCO/4
//  * SYNC  : 2-FF synchroniser of the DLF word into the CKDCO/4 domain
//  * Dither: 1st-order delta-sigma on the 8 fractional bits (finer effective
//            resolution than 531 kHz, quantisation noise pushed to high offset)
//  * Thermometer coding of the 5-bit code (31 unary cells) for DCO linearity
//==============================================================================
module sync_dither (
    input  wire        ckdco,
    input  wire        rst_n,
    input  wire [12:0] ctrl_q8,
    output reg  [4:0]  code,
    output wire [30:0] therm,
    output wire        ck_div4
);
    reg [1:0] div;
    always @(posedge ckdco or negedge rst_n)
        if (!rst_n) div <= 2'd0; else div <= div + 2'd1;
    assign ck_div4 = div[1];

    reg [12:0] s1, s2;
    reg [7:0]  acc;
    wire [8:0] an = {1'b0, acc} + {1'b0, s2[7:0]};
    always @(posedge ck_div4 or negedge rst_n) begin
        if (!rst_n) begin s1 <= 13'd4096; s2 <= 13'd4096; acc <= 8'd0; code <= 5'd16; end
        else begin
            s1 <= ctrl_q8; s2 <= s1;
            acc <= an[7:0];
            code <= (s2[12:8] == 5'd31) ? 5'd31 : (s2[12:8] + an[8]);
        end
    end
    genvar g;
    generate for (g = 0; g < 31; g = g + 1) begin : th
        assign therm[g] = (code > g);
    end endgenerate
endmodule

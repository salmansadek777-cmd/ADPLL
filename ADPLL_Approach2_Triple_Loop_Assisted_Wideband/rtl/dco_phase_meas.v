`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: DCO frequency/phase measurement path  (common part of AFC and
//            CAPLL: /2 mux + Counter + differentiator 1-z^-1)      [blue block]
//  * optional /2 pre-divider (3-6 GHz) so the counter never sees > 3 GHz
//  * binary counter in the CKDCO(/2) domain, Gray-coded for a safe clock crossing
//  * 2-FF synchroniser into the CKREF domain, Gray->binary, differentiator (1-z^-1)
// cnt_diff = number of DCO cycles in the last reference period (integer)
// This block is SHARED by Loop-1 (AFC) and Loop-2 (CAPLL) to save area.
//==============================================================================
module dco_phase_meas #(parameter CW = 7)(
    input  wire          ckdco,
    input  wire          ckref,
    input  wire          rst_n,
    input  wire          div2_sel,
    output reg  [CW-1:0] count_ref,      // COUNT[6:0] (ref domain, binary)
    output reg  [7:0]    cnt_diff        // DCO cycles per ref period
);
    reg div2;
    always @(posedge ckdco or negedge rst_n)
        if (!rst_n) div2 <= 1'b0; else div2 <= ~div2;

    wire ck_cnt = div2_sel ? div2 : ckdco;

    reg  [CW-1:0] bin, gray_q;
    wire [CW-1:0] bin_n = bin + 1'b1;
    always @(posedge ck_cnt or negedge rst_n) begin
        if (!rst_n) begin bin <= {CW{1'b0}}; gray_q <= {CW{1'b0}}; end
        else begin bin <= bin_n; gray_q <= bin_n ^ (bin_n >> 1); end
    end

    reg [CW-1:0] g1, g2, b_prev, b_dec;
    integer i;
    always @* begin
        b_dec[CW-1] = g2[CW-1];
        for (i = CW-2; i >= 0; i = i - 1) b_dec[i] = b_dec[i+1] ^ g2[i];
    end
    wire [CW-1:0] diff = b_dec - b_prev;
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin
            g1 <= 0; g2 <= 0; b_prev <= 0; count_ref <= 0; cnt_diff <= 8'd0;
        end else begin
            g1 <= gray_q; g2 <= g1;
            b_prev    <= b_dec;
            count_ref <= b_dec;
            cnt_diff  <= div2_sel ? {diff, 1'b0} : {1'b0, diff};
        end
    end
endmodule

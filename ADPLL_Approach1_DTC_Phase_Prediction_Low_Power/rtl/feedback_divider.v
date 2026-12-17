`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Feedback divider                                          [blue block]
// Runs on CKV (the DCO output, 1.5-2.05 GHz).  Two parts:
//  (1) multi-modulus divider: divides CKV by n_mod (= N or N+1, chosen by the
//      phase-prediction accumulator) and produces CKDIV (~24 MHz).  A restart
//      request from the lock controller re-loads the counter so that the next
//      CKDIV edge lands close to the next FREF edge (phase alignment).
//  (2) divider phase: a free-running 8-bit CKV cycle counter, Gray-coded and
//      synchronised into the FREF domain; cnt_diff = CKV cycles per FREF period.
//      The coarse OTW predictor and the frequency-acquisition gear use it.
//==============================================================================
module feedback_divider #(
    parameter integer RESTART_LAT = 3          // CKV cycles spent in the restart synchroniser
)(
    input  wire        ckdco,
    input  wire        ckref,
    input  wire        rst_n,
    input  wire [6:0]  n_mod,         // modulus for the NEXT divider period (CKDIV domain)
    input  wire [6:0]  nint,          // integer part of FCW (static during lock)
    input  wire        restart_tgl,   // FREF domain: toggles to request a phase alignment
    output reg         ckdiv,
    output reg         div_restarted, // high from a restart until the next CKDIV edge has passed
    output reg  [7:0]  cnt_diff
);
    //------------------------------------------------ (1) multi-modulus divider
    reg [6:0] cnt;
    reg [2:0] rs_sync;
    wire      rs_edge = rs_sync[2] ^ rs_sync[1];
    always @(posedge ckdco or negedge rst_n) begin
        if (!rst_n) begin
            cnt <= 7'd40; ckdiv <= 1'b0; rs_sync <= 3'b000; div_restarted <= 1'b0;
        end else begin
            rs_sync <= {rs_sync[1:0], restart_tgl};
            if (rs_edge) begin
                cnt   <= nint - RESTART_LAT[6:0];
                ckdiv <= 1'b0;
                div_restarted <= 1'b1;
            end else if (cnt <= 7'd1) begin
                cnt   <= n_mod;
                ckdiv <= 1'b1;                       // CKDIV rising edge = divider edge
            end else begin
                cnt <= cnt - 7'd1;
                if (cnt == {2'b0, n_mod[6:2]}) ckdiv <= 1'b0;   // ~25-75 % duty
                if (ckdiv) div_restarted <= 1'b0;
            end
        end
    end

    //------------------------------------------------ (2) divider phase (cycle counter)
    reg  [7:0] bin, gray_q;
    wire [7:0] bin_n = bin + 8'd1;
    always @(posedge ckdco or negedge rst_n) begin
        if (!rst_n) begin bin <= 8'd0; gray_q <= 8'd0; end
        else begin bin <= bin_n; gray_q <= bin_n ^ (bin_n >> 1); end
    end
    reg [7:0] g1, g2, b_prev, b_dec;
    integer i;
    always @* begin
        b_dec[7] = g2[7];
        for (i = 6; i >= 0; i = i - 1) b_dec[i] = b_dec[i+1] ^ g2[i];
    end
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin g1 <= 0; g2 <= 0; b_prev <= 0; cnt_diff <= 8'd0; end
        else begin
            g1 <= gray_q; g2 <= g1;
            b_prev   <= b_dec;
            cnt_diff <= b_dec - b_prev;
        end
    end
endmodule

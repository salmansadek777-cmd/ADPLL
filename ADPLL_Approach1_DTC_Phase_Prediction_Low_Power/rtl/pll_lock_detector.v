`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Digital lock indication (tracking loop) with hysteresis
// The reduced-range TDC output carries random noise of about 1.5 LSB rms
// (TDC + DTC jitter), so single samples are not used.  Instead the mid-rise
// residual e_h = 2e+1 is summed over windows of W = 32 reference cycles:
//   lock   : |sum| <= 2*W  (mean residual within +-1 LSB = +-5 ps)
//            in N_WIN consecutive windows
//   unlock : |sum| > 8*W   (mean beyond +-4 LSB) in 2 consecutive windows
//==============================================================================
module pll_lock_detector #(parameter integer W = 32, parameter integer N_WIN = 3)(
    input  wire              ckref,
    input  wire              rst_n,
    input  wire              en,
    input  wire signed [4:0] tdc_q,
    output reg               lock
);
    wire signed [15:0] eh = {{10{tdc_q[4]}}, tdc_q, 1'b1};
    reg  signed [15:0] s;
    reg  [5:0] t;
    reg  [3:0] good, bad;
    wire signed [15:0] sn  = s + eh;
    wire [15:0] mag = sn[15] ? -sn : sn;
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n)   begin s <= 0; t <= 0; good <= 0; bad <= 0; lock <= 1'b0; end
        else if (!en) begin s <= 0; t <= 0; good <= 0; bad <= 0; lock <= 1'b0; end
        else begin
            t <= t + 1'b1; s <= sn;
            if (t == W-1) begin
                t <= 0; s <= 0;
                if (!lock) begin
                    if (mag <= 2*W) begin good <= good + 1'b1; if (good == N_WIN-1) lock <= 1'b1; end
                    else good <= 0;
                end else begin
                    if (mag > 8*W) begin bad <= bad + 1'b1; if (bad == 1) lock <= 1'b0; end
                    else bad <= 0;
                end
            end
        end
    end
endmodule

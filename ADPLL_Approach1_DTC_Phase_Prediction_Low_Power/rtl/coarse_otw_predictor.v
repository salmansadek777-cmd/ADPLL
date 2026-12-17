`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Coarse OTW predictor                         [orange: low-power addition]
// Presets the DCO coarse (PVT) bank close to the target before the loop filter
// takes over (OTW_C prediction of Yan et al. [8] Sec.II-A, eq.(6); presetting
// idea also in Yu et al. [12]).
//  1. Prediction straight from FCW: the coarse step is 24 MHz = f_REF, so
//        OTW_C = FCW - CFW - (fine mid-scale)/(K_C/K_F) = round(FCW - 61.0667)
//     (CFW = 60: centre-frequency word, F0 = 60*f_REF; 8192 fine codes = 25.6 MHz)
//  2. Check: count CKV cycles over 16 FREF periods with the divider phase
//     (cnt_diff); expected 16*FCW.  1 count = 1.5 MHz.
//     |e| <= 8 counts (12 MHz = half a coarse step, well inside the +-25.6 MHz
//     fine bank) -> done.
//  3. Otherwise a correction with the nominal gain (16 counts per coarse code):
//     OTW_C <- OTW_C - round(e/16), and check again (max 4 checks).  In [8] the
//     MSLC goes "back to the coarse tuning period" in the same situation.
// At nominal PVT the prediction is right first time (1 check, 0.8 us).
//==============================================================================
module coarse_otw_predictor #(
    parameter [31:0]  OFFS_Q16 = 32'd4002065, // 61.0667 * 65536
    parameter integer W_SETTLE = 3,
    parameter integer M_CNT    = 16,
    parameter integer TOL_CNT  = 8,
    parameter integer MAX_IT   = 4
)(
    input  wire        ckref,
    input  wire        rst_n,
    input  wire        en,
    input  wire [22:0] fcw,
    input  wire [7:0]  cnt_diff,
    output reg  [4:0]  coarse,
    output reg         done,
    output reg  [2:0]  iter,                  // number of checks made
    output reg signed [31:0] err_q16          // last frequency check (cycles per 16 Tref, Q16)
);
    wire signed [31:0] est_q16 = $signed({9'b0, fcw}) - $signed(OFFS_Q16);
    wire signed [31:0] est_r   = (est_q16 + 32'sd32768) >>> 16;
    wire [4:0] c_pred = (est_r < 0) ? 5'd0 : ((est_r > 31) ? 5'd31 : est_r[4:0]);

    reg [1:0]  st;             // 0 predict, 1 settle, 2 count, 3 done
    reg [5:0]  t;
    reg [13:0] csum;
    wire signed [31:0] e_now   = $signed({2'b0, csum, 16'b0}) - $signed({5'b0, fcw, 4'b0});  // C - 16*FCW
    wire signed [31:0] e_abs   = e_now[31] ? -e_now : e_now;
    wire signed [31:0] step    = (e_now + 32'sd524288) >>> 20;                             // round(e/16)
    wire signed [7:0]  c_new   = $signed({3'b0, coarse}) - step[7:0];
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin
            st <= 0; t <= 0; csum <= 0; coarse <= 5'd16; done <= 1'b0; iter <= 0; err_q16 <= 0;
        end else if (!en) begin
            st <= 0; t <= 0; csum <= 0; done <= 1'b0; iter <= 0; coarse <= c_pred;
        end else begin
            case (st)
            2'd0: begin coarse <= c_pred; t <= 0; st <= 2'd1; end
            2'd1: begin t <= t + 1'b1; csum <= 0; if (t == W_SETTLE-1) begin t <= 0; st <= 2'd2; end end
            2'd2: begin
                csum <= csum + cnt_diff; t <= t + 1'b1;
                if (t == M_CNT) begin                       // M_CNT samples summed
                    iter <= iter + 1'b1; err_q16 <= e_now; t <= 0;
                    if (e_abs <= (TOL_CNT <<< 16) || iter == MAX_IT-1) begin st <= 2'd3; done <= 1'b1; end
                    else begin
                        coarse <= (c_new < 0) ? 5'd0 : ((c_new > 31) ? 5'd31 : c_new[4:0]);
                        st <= 2'd1;
                    end
                end
            end
            default: done <= 1'b1;
            endcase
        end
    end
endmodule

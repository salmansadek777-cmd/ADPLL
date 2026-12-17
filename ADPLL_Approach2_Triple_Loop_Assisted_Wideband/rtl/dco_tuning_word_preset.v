`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: DCO tuning-word preset (coarse initialisation)   [orange: fast-lock]
// Linear estimate of the AFC code from FCW using the NOMINAL DCO characteristic:
//   A_est = FCW*(f_ref/K_afc) - (F0 + 8*K_cap + 16*K_ss)/K_afc
//         = FCW*2.30977      - 28.8423
// The estimate centres the AFC binary-search window (4 trials instead of 6).
// Real DCO (PVT) deviations are removed by the search itself; if the result
// lands on a window edge the search falls back to a full 6-bit search.
//==============================================================================
module dco_tuning_word_preset #(
    parameter [31:0] MUL_Q10   = 32'd2365,      // 2.30977 * 1024
    parameter [31:0] OFFS_Q16  = 32'd1890212    // 28.8423 * 65536
)(
    input  wire [21:0] fcw,
    output wire [5:0]  afc_preset
);
    wire [47:0] prod = fcw * MUL_Q10;                               // Q16 * Q10
    wire signed [47:0] est_q16 = $signed({1'b0, prod[47:10]}) - $signed({16'b0, OFFS_Q16});
    wire signed [47:0] est_r   = (est_q16 + 48'sd32768) >>> 16;
    assign afc_preset = (est_r < 0) ? 6'd0 : ((est_r > 63) ? 6'd63 : est_r[5:0]);
endmodule

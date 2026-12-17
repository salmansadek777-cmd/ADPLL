`timescale 1ps/1fs
//==============================================================================
// ML BLOCK: learned TDC gain and linearity model                     [orange]
// Leaves the TDC itself unchanged and LEARNS, in the background, how its gain
// and linearity move with process, voltage and temperature:
//  (1) gain: the DCO period expressed in TDC LSBs, P = T_dco / t_lsb.
//      One sample per reference cycle from the rising- and falling-edge codes,
//      p = 2*|code_r - code_f|; an LMS estimator tracks P (fast step for the
//      first 16 samples after a frequency change, slow afterwards); a Newton-
//      Raphson iteration keeps r = 1/P without a divider (converges in ~6 cycles).
//  (2) fine gain and (3) linearity: in lock, two LMS coefficients (gain
//      correction r_corr and bow coefficient a2) are learned so that the phase
//      error is uncorrelated with eps and eps*(1-eps) (decorrelation LMS as in
//      DTC/TDC gain calibration of fractional-N ADPLLs).
// Output: eps = fractional DCO phase at the reference edge, Q16 cycles.
// (sources: docs/REFERENCES.md)
//==============================================================================
module ml_tdc_model (
    input  wire               ckref,
    input  wire               rst_n,
    input  wire               en,           // learn gain
    input  wire               freeze,       // hold the learned gain (no background update)
    input  wire               fast,         // fast LMS step (after a code change)
    input  wire               lin_en,       // learn linearity table (locked)
    input  wire [7:0]         code_r,
    input  wire [7:0]         code_f,
    input  wire signed [31:0] phe,          // registered phase error (Q16 cycles)
    output wire [16:0]        eps_q16,
    output reg  [23:0]        p_q8,         // learned DCO period in TDC LSB, Q8
    output reg  [23:0]        r_q24,        // learned 1/P (from the period), Q24
    output reg                valid,
    output wire [3:0]         ops           // multiply-accumulate operations this cycle
);
    // ---------------- (1) gain: period sample and LMS
    wire [8:0]  d    = (code_r >= code_f) ? ({1'b0, code_r} - {1'b0, code_f}) : ({1'b0, code_f} - {1'b0, code_r});
    wire [23:0] p_s  = {6'd0, d, 1'b0, 8'd0};            // 2*|r-f|, Q8
    wire signed [24:0] p_err = $signed({1'b0, p_s}) - $signed({1'b0, p_q8});
    reg  [4:0]  nfast;
    wire [3:0]  mu   = (nfast != 0) ? 4'd2 : (lin_en ? 4'd10 : 4'd6);   // very slow once locked
    wire signed [25:0] p_nx = $signed({2'b0, p_q8}) + (p_err >>> mu);
    // Newton-Raphson reciprocal: r <- r + r*(1 - P*r)
    wire [47:0] pr   = p_q8 * r_q24;                     // Q32
    wire signed [48:0] e1 = $signed({1'b0, 48'h1_0000_0000}) - $signed({1'b0, pr});
    wire signed [72:0] re = $signed({1'b0, r_q24}) * e1;
    wire signed [40:0] r_n = $signed({1'b0, r_q24}) + (re >>> 32);
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin p_q8 <= 24'd0; r_q24 <= 24'd65536; valid <= 1'b0; nfast <= 5'd0; end
        else if (!en) begin valid <= 1'b0; nfast <= 5'd16; r_q24 <= 24'd65536; p_q8 <= 24'd0; end
        else if (!freeze) begin
            if (p_q8 == 24'd0)       p_q8 <= p_s;
            else                     p_q8 <= (p_nx < 0) ? 24'd0 : p_nx[23:0];
            if (fast)                nfast <= 5'd16;
            else if (nfast != 0)     nfast <= nfast - 5'd1;
            if (p_q8 != 24'd0)
                r_q24 <= (r_n < 41'sd4096) ? 24'd4096 : ((r_n > 41'sd262143) ? 24'd262143 : r_n[23:0]);
            if (p_q8 != 24'd0 && nfast == 0) valid <= 1'b1;
        end
    end

    // ---------------- (2)+(3) fine gain and linearity, learned in lock by LMS
    //   eps_lin = code_r * (r + r_corr)                    (gain)
    //   eps     = eps_lin + a2 * eps_lin*(1-eps_lin)       (bow-shaped non-linearity)
    //   r_corr and a2 are adapted so that the phase error is UNCORRELATED with
    //   eps and with eps*(1-eps) (decorrelation LMS, regressors centred by their
    //   running mean so nothing moves when eps does not change, e.g. integer-N).
    reg  signed [31:0] phe_avg;
    wire signed [31:0] dphe = phe - phe_avg;
    reg  signed [19:0] r_corr;                                   // Q24, added to r
    reg  signed [15:0] a2;                                       // Q14
    wire signed [25:0] r_eff  = $signed({2'b0, r_q24}) + r_corr;
    wire signed [43:0] eps_w  = $signed({28'd0, code_r, 8'd0}) * r_eff;   // code Q8 x r Q24 = Q32
    wire signed [43:0] eps_l  = eps_w >>> 16;                    // Q16
    wire signed [17:0] el     = (eps_l < 0) ? 18'sd0 : ((eps_l > 44'sd131071) ? 18'sd131071 : eps_l[17:0]);
    wire signed [35:0] bw     = el * (18'sd65536 - el);          // Q32
    wire signed [17:0] b      = bw >>> 16;                       // eps(1-eps), Q16
    wire signed [33:0] ab     = a2 * b;                          // Q30
    wire signed [19:0] eo     = el + (ab >>> 14);
    assign eps_q16 = (eo < 0) ? 17'd0 : ((eo > 20'sd131071) ? 17'h1FFFF : eo[16:0]);
    reg  signed [17:0] el_d, b_d;  reg signed [23:0] el_avg, b_avg;   // avg in Q22 (x64)
    wire signed [23:0] x1 = $signed({el_d, 6'd0}) - el_avg;           // Q22
    wire signed [23:0] x2 = $signed({b_d, 6'd0}) - b_avg;
    // learn only when eps really sweeps (fractional channels); on integer channels
    // eps is constant and the regressors are pure noise -> freeze
    reg  [23:0] x1_abs_avg;
    wire [23:0] x1_abs = x1[23] ? -x1 : x1;
    wire        sweep  = (x1_abs_avg > 24'd629146);                  // mean |eps - avg| > 0.15 cycle
    wire signed [55:0] g1 = dphe * x1;
    wire signed [55:0] g2 = dphe * x2;
    wire signed [55:0] r_cn = r_corr + (g1 >>> 29);
    wire signed [55:0] a_n  = a2 + (g2 >>> 29);
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin
            phe_avg <= 0; r_corr <= 0; a2 <= 0; el_d <= 0; b_d <= 0; el_avg <= 0; b_avg <= 0; x1_abs_avg <= 0;
        end else begin
            el_d    <= el;  b_d <= b;                       // values behind the registered PHE
            el_avg  <= el_avg + (($signed({el_d, 6'd0}) - el_avg) >>> 6);
            b_avg   <= b_avg  + (($signed({b_d, 6'd0})  - b_avg)  >>> 6);
            phe_avg <= phe_avg + ((phe - phe_avg) >>> 5);
            x1_abs_avg <= x1_abs_avg + (x1_abs >> 6) - (x1_abs_avg >> 6);
            if (lin_en && sweep) begin
                r_corr <= (r_cn > 56'sd16383) ? 20'sd16383 : ((r_cn < -56'sd16384) ? -20'sd16384 : r_cn[19:0]);
                a2     <= (a_n  > 56'sd8191)  ? 16'sd8191  : ((a_n  < -56'sd8192)  ? -16'sd8192  : a_n[15:0]);
            end
        end
    end
    assign ops = en ? (lin_en ? 4'd5 : 4'd3) : 4'd0;
endmodule

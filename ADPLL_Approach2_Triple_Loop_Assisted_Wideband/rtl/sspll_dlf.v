`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: SSPLL digital loop filter (PI with FCW-based gain normalisation)
// The time-domain phase-detector gain scales as 1/f_DCO, so Kp/Ki are scaled with
// FCW to keep the loop bandwidth roughly constant over 1.9-6.1 GHz:
//        kp = KP_COEF*FCW/2^16 ,  ki = KI_COEF*FCW/2^16   (codes per TDC LSB, Q16)
// The integrator is pre-loaded with 16 codes + MAF residue + phase-shifter
// feed-forward word (frequency estimate handed over from the previous stages).
// ctrl_q8 : 0 .. 31.996 SSPLL codes, Q5.8
//==============================================================================
module sspll_dlf #(
    parameter integer KP_COEF = 6400,
    parameter integer KI_COEF = 200
)(
    input  wire               ckref,
    input  wire               rst_n,
    input  wire               en_pre,
    input  wire               en_loop,
    input  wire [21:0]        fcw,
    input  wire signed [15:0] resid_q8,
    input  wire signed [9:0]  err,
    output reg  [12:0]        ctrl_q8
);
    wire [47:0] kp_w = fcw * KP_COEF;
    wire [47:0] ki_w = fcw * KI_COEF;
    wire signed [31:0] kp_q16 = kp_w[47:16];
    wire signed [31:0] ki_q16 = ki_w[47:16];
    reg  signed [39:0] I;
    localparam signed [39:0] MAXV = 40'sd2096896;   // 31.99*65536
    wire signed [39:0] p_term = err * kp_q16;
    wire signed [39:0] I_n    = I + err * ki_q16;
    wire signed [39:0] I0u    = ($signed(40'sd16) <<< 16) + (resid_q8 <<< 8);
    wire signed [39:0] I0     = (I0u > MAXV) ? MAXV : ((I0u < 0) ? 40'sd0 : I0u);
    wire signed [39:0] sum    = I_n + p_term;
    wire signed [39:0] sat_I  = (I_n > MAXV) ? MAXV : ((I_n < 0) ? 40'sd0 : I_n);
    wire signed [39:0] sat_s  = (sum > MAXV) ? MAXV : ((sum < 0) ? 40'sd0 : sum);
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n)        begin I <= ($signed(40'sd16) <<< 16); ctrl_q8 <= 13'd4096; end
        else if (!en_pre)  begin I <= ($signed(40'sd16) <<< 16); ctrl_q8 <= 13'd4096; end
        else if (!en_loop) begin I <= I0; ctrl_q8 <= I0[20:8]; end
        else               begin I <= sat_I; ctrl_q8 <= sat_s[20:8]; end
    end
endmodule

`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Digital loop filter (type-II PI) with multi-step gear shifting  [blue]
// Same PI topology as the foundational loop; only its gains are switched
// ("multi-step lock control" with diminishing loop bandwidth, Yan et al. [8]
// Sec.II-A: wide bandwidth first, 100 kHz at the end).  It drives the 14-bit
// fine (tracking) bank of the DCO; the integrator is the frequency memory and
// is carried unchanged from one gear to the next (gear shifting, Staszewski & Balsara [23]),
// so the tuning word never jumps.
//   gear 0  frequency acquisition: input = divider-phase error phi (DCO cycles,
//           Q16) from freq_acq_detector; ~0.8 MHz bandwidth.
//   gear 1  medium: TDC residual, gains x8 (P) / x64 (I)   ~0.8 MHz
//   gear 3  fine:   TDC residual, gains x4 (P) / x16 (I)   ~400 kHz (cf. omega_f = 250 kHz of [8])
//   gear 2  tracking: TDC residual, ~100 kHz bandwidth (paper Table 1).
//   (I gain scales with the square of the P gain, so the damping is the same)
// TDC input is used mid-rise: e_h = 2*e + 1 (half-LSB units), no dead zone.
// TDC-path gains are scaled with FCW (time-domain detector gain ~ 1/f_DCO), so
// the bandwidth stays the same over 1.5-2.05 GHz:
//      kp = KP_COEF*FCW/2^8 ,  ki = KI_COEF*FCW/2^16   (fine codes per half-LSB, Q24)
// hold : integrator frozen, output = integrator (during phase alignment).
//        At the hold the integrator is loaded with the 16-cycle running average
//        of the gear-0 OUTPUT (I + P): the divider-phase detector of gear 0
//        has a 1-DCO-cycle resolution and a FCW-dependent mean offset, so
//        neither I nor a single output sample is the right tuning word; the
//        averaged output is (it is what kept the mean frequency right).
// Output = sat(I + P) -> 4th-order IIR (tracking gear only, as in [8] Sec.II:
// "proportional-integral controller is followed by a 4th-order IIR filter to
// optimize the phase noise") -> 14-bit fine code, 0..16383 (mid-scale 8192).
// IIR: four cascaded single-pole sections y += (x - y) * 2^-k, k = IIR_SHA
// for sections 1-2 (1/2, pole ~2.6 MHz) and k = IIR_SH for sections 3-4.
// Rev. 3: IIR_SH = 0 makes sections 3-4 transparent (y = x), so the active
// filter is 2nd order.  The earlier 1/4 setting (pole ~1.1 MHz) added enough
// phase lag at the ~300 kHz crossover to cause noise peaking at 0.4-0.6 MHz,
// which cost about 1 dB of integrated phase noise (see LIMITATIONS).  The
// structure stays 4th-order capable: set IIR_SH = 1 or 2 to re-enable it.
// In gears 0/1/3 the IIR is bypassed (y = x).
//==============================================================================
module digital_loop_filter #(
    parameter integer KP_COEF = 790,      // 0.01206 * 2^16
    parameter integer KI_COEF = 1319,     // 7.86e-5 * 2^24
    parameter integer KP0     = 1536,     // codes per DCO cycle (gear 0)
    parameter integer KI0     = 64,
    parameter integer IIR_SH  = 0,        // sections 3,4: coefficient 2^-IIR_SH (0 = transparent)
    parameter integer IIR_SHA = 1,        // sections 1,2: coefficient 2^-IIR_SHA
    parameter integer G1_PSH  = 3,        // gear 1 (medium): P x2^G1_PSH, I x2^G1_ISH
    parameter integer G1_ISH  = 6,
    parameter integer G3_PSH  = 2,        // gear 3 (fine):   P x2^G3_PSH, I x2^G3_ISH
    parameter integer G3_ISH  = 4
)(
    input  wire               ckref,
    input  wire               rst_n,
    input  wire               init,          // preload mid-scale
    input  wire               hold,
    input  wire [1:0]         gear,
    input  wire [22:0]        fcw,
    input  wire signed [23:0] phi_q16,       // gear 0 input (DCO cycles, Q16)
    input  wire signed [4:0]  tdc_q,         // gear 1/2 input (TDC LSB)
    output reg  [13:0]        fine,
    output wire signed [47:0] integ_dbg
);
    localparam signed [47:0] MAXV = 48'sd274877906943;   // 16383.99.. * 2^24
    localparam signed [47:0] MID  = 48'sd137438953472;   // 8192 * 2^24
    reg  signed [47:0] I;
    assign integ_dbg = I;

    wire [47:0] kpw = fcw * KP_COEF;
    wire [47:0] kiw = fcw * KI_COEF;
    wire signed [47:0] kp_q24 = {8'b0, kpw[47:8]};
    wire signed [47:0] ki_q24 = {16'b0, kiw[47:16]};
    wire signed [47:0] eh     = {{42{tdc_q[4]}}, tdc_q, 1'b1};          // 2e+1
    wire signed [47:0] ph     = {{24{phi_q16[23]}}, phi_q16};
    wire signed [47:0] p_t = (gear == 2'd0) ? ((ph * KP0) <<< 8) :
                             (gear == 2'd1) ? ((eh * kp_q24) <<< G1_PSH) :
                             (gear == 2'd3) ? ((eh * kp_q24) <<< G3_PSH) : (eh * kp_q24);
    wire signed [47:0] i_t = (gear == 2'd0) ? ((ph * KI0) <<< 8) :
                             (gear == 2'd1) ? ((eh * ki_q24) <<< G1_ISH) :
                             (gear == 2'd3) ? ((eh * ki_q24) <<< G3_ISH) : (eh * ki_q24);
    // anti-windup: while the 5-bit TDC is saturated it only says "early" or
    // "late", not by how much; the integrator then moves at 1/4 of its normal
    // rate (no big overshoot), the proportional path slews the phase back.
    wire               tsat  = (gear != 2'd0) && ((tdc_q == 5'sd15) || (tdc_q == -5'sd16));
    wire signed [47:0] I_n   = I + (tsat ? (i_t >>> 2) : i_t);
    wire signed [47:0] sat_I = (I_n > MAXV) ? MAXV : ((I_n < 0) ? 48'sd0 : I_n);
    wire signed [47:0] sum   = sat_I + p_t;
    wire signed [47:0] sat_s = (sum > MAXV) ? MAXV : ((sum < 0) ? 48'sd0 : sum);
    reg  signed [47:0] y1, y2, y3, y4, Iavg;
    wire signed [47:0] y1n = y1 + ((sat_s - y1) >>> IIR_SHA);
    wire signed [47:0] y2n = y2 + ((y1n   - y2) >>> IIR_SHA);
    wire signed [47:0] y3n = y3 + ((y2n   - y3) >>> IIR_SH);
    wire signed [47:0] y4n = y4 + ((y3n   - y4) >>> IIR_SH);
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n)     begin I <= MID; Iavg <= MID; fine <= 14'd8192; y1 <= MID; y2 <= MID; y3 <= MID; y4 <= MID; end
        else if (init)  begin I <= MID; Iavg <= MID; fine <= 14'd8192; y1 <= MID; y2 <= MID; y3 <= MID; y4 <= MID; end
        else if (hold)  begin I <= Iavg; fine <= Iavg[37:24]; y1 <= Iavg; y2 <= Iavg; y3 <= Iavg; y4 <= Iavg; end
        else if (gear == 2'd2) begin
            I <= sat_I; y1 <= y1n; y2 <= y2n; y3 <= y3n; y4 <= y4n; fine <= y4n[37:24];
        end
        else            begin I <= sat_I; fine <= sat_s[37:24];
                              Iavg <= (gear == 2'd0) ? Iavg + ((sat_s - Iavg) >>> 4) : sat_I; y1 <= sat_s; y2 <= sat_s; y3 <= sat_s; y4 <= sat_s; end
    end
endmodule

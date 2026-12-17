`timescale 1ps/1fs
//==============================================================================
// adpll_top : Design Approach-1 low-power DTC-assisted ADPLL
//             = digital core (rtl/) + behavioural ring DCO / DTC / reduced-range TDC
// External behaviour is the same as Approach-2's adpll_top: FCW in (Q7.16 here,
// because f_ref is 24 MHz instead of 153.6 MHz),
// 'start', a DCO clock out, three intermediate lock flags + adpll_lock and a
// lock-cycle counter.  Only the inside differs.
//==============================================================================
module adpll_top #(
    parameter integer KP_COEF = 790,
    parameter integer KI_COEF = 1319
)(
    input  wire        ckref,
    input  wire        rst_n,
    input  wire        start,
    input  wire [22:0] fcw_in,
    output wire        ckdco,            // CKV RF output 1.5-2.05 GHz
    output wire        otw_lock,
    output wire        fll_lock,
    output wire        pll_lock,
    output wire        adpll_lock,
    output wire [15:0] lock_cycles
);
    wire [4:0]  otw_coarse; wire [13:0] otw_fine;
    wire        ckdiv, ckdtc, tdc_en;
    wire [7:0]  dtc_code;
    wire signed [4:0] tdc_q;
    reg         dither_en = 1'b1;        // testbench knob (metric-4 control experiment)
    wire [22:0] fcw; wire [2:0] lock_state, otw_iter; wire signed [23:0] facq_phi_q16;
    wire [1:0]  gear; wire [15:0] dtc_gain; wire [7:0] a_used, cnt_diff; wire [6:0] n_mod;

    adpll_core #(.KP_COEF(KP_COEF), .KI_COEF(KI_COEF)) u_core (
        .ckref(ckref), .ckdco(ckdco), .rst_n(rst_n), .start(start), .fcw_in(fcw_in), .tdc_q(tdc_q),
        .dither_en(dither_en), .otw_coarse(otw_coarse), .otw_fine(otw_fine), .ckdiv(ckdiv),
        .dtc_code(dtc_code), .tdc_en(tdc_en), .otw_lock(otw_lock), .fll_lock(fll_lock),
        .pll_lock(pll_lock), .adpll_lock(adpll_lock), .lock_cycles(lock_cycles), .fcw(fcw),
        .lock_state(lock_state), .otw_iter(otw_iter), .facq_phi_q16(facq_phi_q16), .gear(gear),
        .dtc_gain(dtc_gain), .a_used(a_used), .n_mod(n_mod), .cnt_diff(cnt_diff));

    dco_model u_dco (.otw_coarse(otw_coarse), .otw_fine(otw_fine), .ckdco(ckdco));
    dtc_model u_dtc (.ckdiv(ckdiv), .code(dtc_code), .ckdtc(ckdtc));
    tdc_model u_tdc (.ckref(ckref), .ckdtc(ckdtc), .en(tdc_en), .tdc_q(tdc_q));
endmodule

`timescale 1ps/1fs
//==============================================================================
// adpll_core : all DIGITAL subsystems of the low-power DTC-assisted ADPLL
//              (Design Approach-1, after Yan et al. [8] and the phase-prediction
//              principle of Zhuang & Staszewski [9])
// Analog / mixed-signal blocks (ring DCO, DTC, reduced-range TDC, reference)
// are behavioural models in models/.
// Clock domains: FREF (ckref, 24 MHz)  - FCW, OTW predictor, loop filter, lock
//                                        control, predictor-gain LMS
//                CKV  (ckdco, ~2 GHz)  - feedback divider counters
//                CKDIV (ckdiv, ~24 MHz)- prediction accumulator, sigma-delta dither
//==============================================================================
module adpll_core #(
    parameter integer KP_COEF = 790,
    parameter integer KI_COEF = 1319
)(
    input  wire        ckref,
    input  wire        ckdco,
    input  wire        rst_n,
    input  wire        start,
    input  wire [22:0] fcw_in,
    input  wire signed [4:0] tdc_q,
    input  wire        dither_en,
    output wire [4:0]  otw_coarse,
    output wire [13:0] otw_fine,
    output wire        ckdiv,
    output wire [7:0]  dtc_code,
    output wire        tdc_en,
    output wire        otw_lock,
    output wire        fll_lock,
    output wire        pll_lock,
    output wire        adpll_lock,
    output wire [15:0] lock_cycles,
    // debug / waveform outputs
    output wire [22:0] fcw,
    output wire [2:0]  lock_state,
    output wire [2:0]  otw_iter,
    output wire signed [23:0] facq_phi_q16,
    output wire [1:0]  gear,
    output wire [15:0] dtc_gain,
    output wire [7:0]  a_used,
    output wire [6:0]  n_mod,
    output wire [7:0]  cnt_diff
);
    //--------------------------------------------------------------------------
    // Reset synchroniser (async assert, sync de-assert) and 2-FF 'start'
    // synchroniser - same robustness measure as Approach-2 (start/rst_n come
    // from another clock domain or a push-button).
    //--------------------------------------------------------------------------
    reg [1:0] rst_sync, start_sync;
    wire rst_n_i = rst_sync[1];
    wire start_i = start_sync[1];
    always @(posedge ckref or negedge rst_n)
        if (!rst_n) rst_sync <= 2'b00; else rst_sync <= {rst_sync[0], 1'b1};
    always @(posedge ckref or negedge rst_n_i)
        if (!rst_n_i) start_sync <= 2'b00; else start_sync <= {start_sync[0], start};

    wire [6:0]  nint; wire [15:0] frac;
    wire        otw_done, fll_det, pll_det, restart_tgl, en_otw, en_facq, dlf_init, dlf_hold;
    wire        lms_en, lms_fast, div_restarted, k_valid;
    wire [15:0] pred_q8;
    wire signed [31:0] otw_err;
    wire signed [47:0] dlf_integ;

    fcw_reg u_fcw (.ckref(ckref), .rst_n(rst_n_i), .start(start_i), .fcw_in(fcw_in),
                   .fcw(fcw), .nint(nint), .frac(frac));

    feedback_divider u_div (.ckdco(ckdco), .ckref(ckref), .rst_n(rst_n_i), .n_mod(n_mod), .nint(nint),
                            .restart_tgl(restart_tgl), .ckdiv(ckdiv), .div_restarted(div_restarted),
                            .cnt_diff(cnt_diff));

    lock_controller u_ctrl (.ckref(ckref), .rst_n(rst_n_i), .start(start_i), .otw_done(otw_done),
                            .fll_lock(fll_det), .pll_lock(pll_det), .tdc_q(tdc_q), .state(lock_state),
                            .restart_tgl(restart_tgl), .en_otw(en_otw), .en_facq(en_facq),
                            .dlf_init(dlf_init), .dlf_hold(dlf_hold), .gear(gear), .tdc_en(tdc_en),
                            .lms_en(lms_en), .lms_fast(lms_fast), .otw_lock(otw_lock),
                            .adpll_lock(adpll_lock), .lock_cycles(lock_cycles));

    coarse_otw_predictor u_otw (.ckref(ckref), .rst_n(rst_n_i), .en(en_otw), .fcw(fcw), .cnt_diff(cnt_diff),
                                .coarse(otw_coarse), .done(otw_done), .iter(otw_iter), .err_q16(otw_err));

    freq_acq_detector u_facq (.ckref(ckref), .rst_n(rst_n_i), .en(en_facq), .fcw(fcw), .cnt_diff(cnt_diff),
                              .phi_q16(facq_phi_q16), .fll_lock(fll_det));

    phase_prediction_logic u_pred (.ckref(ckref), .ckdiv(ckdiv), .rst_n(rst_n_i), .start(start_i),
                                   .fcw(fcw), .nint(nint), .frac(frac), .div_restarted(div_restarted),
                                   .tdc_q(tdc_q), .lms_en(lms_en), .lms_fast(lms_fast),
                                   .n_mod(n_mod), .pred_q8_next(pred_q8), .a_used(a_used),
                                   .k_q4(dtc_gain), .k_valid(k_valid));

    sigma_delta_dither u_sdm (.ckdiv(ckdiv), .rst_n(rst_n_i), .dither_en(dither_en),
                              .pred_q8(pred_q8), .dtc_code(dtc_code));

    digital_loop_filter #(.KP_COEF(KP_COEF), .KI_COEF(KI_COEF)) u_dlf (
        .ckref(ckref), .rst_n(rst_n_i), .init(dlf_init), .hold(dlf_hold), .gear(gear), .fcw(fcw),
        .phi_q16(facq_phi_q16), .tdc_q(tdc_q), .fine(otw_fine), .integ_dbg(dlf_integ));

    pll_lock_detector u_ld (.ckref(ckref), .rst_n(rst_n_i), .en(lock_state == 3'd6), .tdc_q(tdc_q), .lock(pll_det));

    assign fll_lock = (lock_state >= 3'd3);
    assign pll_lock = pll_det;
endmodule

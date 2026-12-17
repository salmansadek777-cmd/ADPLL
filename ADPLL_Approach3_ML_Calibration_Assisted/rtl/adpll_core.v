`timescale 1ps/1fs
//==============================================================================
// adpll_core : all DIGITAL blocks of the ML-assisted self-adaptive ADPLL
//   Blue (conventional core, unchanged structure): FCW register, feedback
//   accumulator, phase/frequency detector, digital loop filter, lock detector,
//   lock sequencer.
//   Orange (ML layer around the core): learned TDC gain/linearity model,
//   learned DCO gain predictor, RL loop-filter controller, drift/anomaly
//   detector, background recalibration engine.
// Analog / mixed-signal blocks (DCO, TDC, reference, PVT sensors) are
// behavioural models in models/.
//==============================================================================
module adpll_core #(
    parameter [511:0] Q_INIT = 512'hff6aff9cffceffffff6aff9cffceffffff54ff5bff72ff93ff03ff08ff40ff6bffaaffa1ffa3ffbfff98ff99ffb6ffcaffcfffd0ffd3ffd4ffcaffd6ffd6ffda
)(
    input  wire        ckref,
    input  wire        ckdco,
    input  wire        rst_n,
    input  wire        ml_rst_n,
    input  wire        start,
    input  wire        ml_bg_en,          // 1 = background ML layer on (learning, recal, RL, anomaly)
    input  wire [21:0] fcw_in,
    input  wire [7:0]  tdc_r,
    input  wire [7:0]  tdc_f,
    input  wire signed [7:0] temp_code,
    input  wire signed [7:0] vdd_code,
    output reg  [6:0]  pvt_code,
    output reg  [6:0]  acq_code,
    output wire [11:0] trk_code,
    output wire        coarse_tuned,
    output wire        freq_locked,
    output wire        phase_locked,
    output wire        adpll_lock,
    output wire [15:0] lock_cycles,
    output reg  [31:0] ml_op_cnt          // activity counter of the ML layer (power model)
);
    //--------------------------------------------------------------------------
    // reset / start synchronisers (asynchronous assert, synchronous release)
    //--------------------------------------------------------------------------
    reg [1:0] rst_sync, start_sync;
    wire rst_n_i = rst_sync[1];
    wire start_i = start_sync[1];
    always @(posedge ckref or negedge rst_n)
        if (!rst_n) rst_sync <= 2'b00; else rst_sync <= {rst_sync[0], 1'b1};
    always @(posedge ckref or negedge rst_n_i)
        if (!rst_n_i) start_sync <= 2'b00; else start_sync <= {start_sync[0], start};

    wire [21:0] fcw;
    fcw_reg u_fcw (.ckref(ckref), .rst_n(rst_n_i), .start(start_i), .fcw_in(fcw_in), .fcw(fcw));

    // ---------------- feedback accumulator
    wire [15:0] nv_now, nv_q;
    feedback_accumulator u_fbacc (.ckdco(ckdco), .ckref(ckref), .rst_n(rst_n_i), .nv_now(nv_now), .nv_q(nv_q));

    // ---------------- sequencer + lock detector
    wire [2:0] seq_state; wire predict, handover, lock_rise; wire [15:0] relock_cnt;
    wire pred_restart, acq_done, anomaly;
    wire signed [31:0] phe;
    reg  first_restart_seen;
    lock_sequencer u_seq (.ckref(ckref), .rst_n(rst_n_i), .start(start_i), .first_restart(pred_restart),
        .acq_done(acq_done), .phe(phe), .phase_lock(phase_locked), .anomaly(anomaly & ml_bg_en),
        .state(seq_state), .predict(predict), .handover(handover), .coarse_tuned(coarse_tuned),
        .freq_locked(freq_locked), .adpll_lock(adpll_lock), .lock_rise(lock_rise),
        .lock_cycles(lock_cycles), .relock_cnt(relock_cnt));
    lock_detector u_ld (.ckref(ckref), .rst_n(rst_n_i), .en(seq_state >= 3'd4), .phe(phe), .lock(phase_locked));

    // ---------------- learned TDC gain / linearity model
    wire [16:0] eps_q16; wire [23:0] tdc_p_q8, tdc_r_q24; wire tdc_valid; wire [3:0] ops_tdc;
    wire code_chg;
    wire tdc_freeze = (seq_state == 3'd5) && !ml_bg_en;         // without the ML layer: frozen after lock
    ml_tdc_model u_tdcml (.ckref(ckref), .rst_n(rst_n_i), .en(1'b1), .freeze(tdc_freeze), .fast(code_chg),
        .lin_en((seq_state == 3'd5) && ml_bg_en), .code_r(tdc_r), .code_f(tdc_f), .phe(phe),
        .eps_q16(eps_q16), .p_q8(tdc_p_q8), .r_q24(tdc_r_q24), .valid(tdc_valid), .ops(ops_tdc));

    // ---------------- phase / frequency detector
    phase_freq_detector u_pfd (.ckref(ckref), .rst_n(rst_n_i), .en(seq_state >= 3'd2),
        .restart(pred_restart | handover), .fcw(fcw), .nv_now(nv_now), .eps_q16(eps_q16), .phe(phe));

    // ---------------- learned DCO gain predictor (+ model-based acquisition)
    wire [11:0] c_eff; wire signed [31:0] preload_q8; wire [17:0] g_t; wire [15:0] ga_q8;
    wire signed [17:0] c_pred_q4; wire [2:0] acq_iter; wire [12:0] ginv_q12; wire [3:0] ops_pred;
    wire adj_en; wire signed [7:0] adj_n; wire learn; wire signed [17:0] c_obs_q4;
    ml_dco_gain_predictor u_pred (.ckref(ckref), .rst_n(rst_n_i), .ml_rst_n(ml_rst_n), .predict(predict),
        .tdc_valid(tdc_valid), .fcw(fcw), .temp_code(temp_code), .vdd_code(vdd_code), .phe(phe),
        .learn(learn), .c_obs_q4(c_obs_q4), .adj_en(adj_en), .adj_n(adj_n), .learn_en(ml_bg_en),
        .c_eff(c_eff), .restart(pred_restart), .code_chg(code_chg), .acq_done(acq_done),
        .preload_q8(preload_q8), .g_t(g_t), .ga_q8(ga_q8), .c_pred_q4(c_pred_q4), .iter(acq_iter),
        .ginv_q12(ginv_q12), .ops(ops_pred));

    // ---------------- RL loop-filter controller
    wire [1:0] gear_rl; wire [2:0] rl_state; wire [3:0] ops_rl;
    wire loop_on = (seq_state >= 3'd3);
    ml_rl_filter_controller #(.Q_INIT(Q_INIT)) u_rl (.ckref(ckref), .rst_n(rst_n_i), .ml_rst_n(ml_rst_n),
        .en(loop_on && ml_bg_en), .learn_en(ml_bg_en && !adpll_lock), .phe(phe), .gear(gear_rl), .state_dbg(rl_state), .ops(ops_rl));
    wire [1:0] gear = ml_bg_en ? gear_rl : 2'd1;                 // without the ML layer: fixed gear 1

    // ---------------- digital loop filter
    wire comp_en; wire signed [31:0] comp_q8; wire signed [31:0] dlf_i_q8;
    digital_loop_filter u_dlf (.ckref(ckref), .rst_n(rst_n_i), .en(loop_on && !handover),
        .preload(handover), .preload_q8(preload_q8), .comp_en(comp_en), .comp_q8(comp_q8),
        .phe(phe), .g_t(g_t), .gear(gear), .trk(trk_code), .i_q8_dbg(dlf_i_q8));

    // ---------------- drift / anomaly detector + background recalibration
    wire bg_on = adpll_lock && ml_bg_en;
    wire signed [19:0] trk_avg_q4; wire [23:0] e_avg, e_base; wire drift_req;
    wire signed [7:0] base_t, base_v, d_temp, d_vdd; wire recal_busy; wire [15:0] recal_cnt, rollback_cnt;
    wire [3:0] ops_det, ops_rec;
    ml_drift_anomaly_detector u_det (.ckref(ckref), .rst_n(rst_n_i), .en(bg_on), .recal_busy(recal_busy),
        .trk(trk_code), .phe(phe), .temp_code(temp_code), .vdd_code(vdd_code), .base_t(base_t), .base_v(base_v),
        .trk_avg_q4(trk_avg_q4), .e_avg(e_avg), .e_base(e_base), .drift_req(drift_req), .anomaly(anomaly),
        .d_temp(d_temp), .d_vdd(d_vdd), .ops(ops_det));
    ml_background_recal u_rec (.ckref(ckref), .rst_n(rst_n_i), .en(bg_on), .lock_rise(lock_rise),
        .drift_req(drift_req), .trk_avg_q4(trk_avg_q4), .e_avg(e_avg), .trk(trk_code), .c_eff(c_eff),
        .temp_code(temp_code), .vdd_code(vdd_code), .adj_en(adj_en), .adj_n(adj_n), .comp_en(comp_en),
        .comp_q8(comp_q8), .learn(learn), .c_obs_q4(c_obs_q4), .busy(recal_busy), .base_t(base_t),
        .base_v(base_v), .recal_cnt(recal_cnt), .rollback_cnt(rollback_cnt), .ops(ops_rec));

    // ---------------- DCO capacitor banks: c_eff -> PVT bank (18 MHz) + acquisition bank (1 MHz)
    wire signed [13:0] cm  = $signed({2'b0, c_eff}) - 14'sd51;
    wire signed [27:0] pq  = cm * 28'sd3641;                    // x (1/18) in Q16
    wire signed [27:0] pv  = (cm < 0) ? 28'sd0 : (pq >>> 16);
    wire [6:0]  pvt_n = (pv > 127) ? 7'd127 : pv[6:0];
    wire signed [13:0] aq  = $signed({2'b0, c_eff}) - 14'sd18 * $signed({7'b0, pvt_n});
    wire [6:0]  acq_n = (aq < 0) ? 7'd0 : ((aq > 127) ? 7'd127 : aq[6:0]);
    always @(posedge ckref or negedge rst_n_i)
        if (!rst_n_i) begin pvt_code <= 7'd58; acq_code <= 7'd64; end
        else          begin pvt_code <= pvt_n; acq_code <= acq_n; end

    always @(posedge ckref or negedge ml_rst_n)
        if (!ml_rst_n) ml_op_cnt <= 32'd0;
        else if (rst_n_i) ml_op_cnt <= ml_op_cnt + ops_tdc + ops_pred + ops_rl + ops_det + ops_rec;
endmodule

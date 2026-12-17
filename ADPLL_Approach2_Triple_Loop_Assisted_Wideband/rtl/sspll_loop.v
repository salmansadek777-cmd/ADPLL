`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Loop 3 - Digital fractional-N sub-sampling PLL (fine lock) [blue]
//   Divider-less: the DCO is sampled by the DTC-delayed reference (sampler and
//   TDC are in models/), DSM + DTC cancel the fractional quantisation error.
//   Drives SSPLL_DCTRL: 5 of the 15 DCO bits (31 thermometer cells), 531 kHz.
// Inside: offset_generator, triple_stage_phase_shifter, delta_sigma_mod,
//         dtc_gain_calibration, sspll_dlf, sync_dither, sspll_lock_detector
//==============================================================================
module sspll_loop #(
    parameter integer KP_COEF = 6400,
    parameter integer KI_COEF = 200,
    parameter integer QE_LAG  = 1
)(
    input  wire        ckref,
    input  wire        ckdco,
    input  wire        rst_n,
    input  wire        init_start,
    input  wire        en,                  // = CAPLL_Lock
    input  wire [21:0] fcw,
    input  wire [1:0]  dtc_res,
    input  wire [7:0]  cnt_snap,
    input  wire signed [15:0] maf_resid_q8,
    input  wire [7:0]  tdc_raw,             // TDC output register (TDC domain)
    output reg  [9:0]  dtc_code,
    output wire        pol_sel,
    output wire signed [2:0] cap_trim,
    output wire [4:0]  ss_code,
    output wire [30:0] ss_therm,
    output wire        sspll_lock,
    output wire signed [9:0]  err_dbg,
    output wire [15:0] dtc_gain_dbg,
    output wire signed [17:0] qe_dbg,
    output wire [1:0]  stage_dbg,
    output wire        align_done_dbg,
    output wire [12:0] ctrl_q8_dbg
);
    // re-registered TDC word for the (non time-critical) phase-shifting stages
    reg [7:0] raw_q;
    always @(posedge ckref or negedge rst_n)
        if (!rst_n) raw_q <= 8'd0; else raw_q <= tdc_raw;

    wire [7:0] offset_est; wire est_valid;
    offset_generator u_off (.ckref(ckref), .rst_n(rst_n), .start(en), .count(cnt_snap),
                            .offset_est(offset_est), .valid(est_valid));

    wire [7:0] ref_offset; wire align_done; wire signed [15:0] ff_q8;
    triple_stage_phase_shifter u_ps (.ckref(ckref), .rst_n(rst_n), .en(en), .est_valid(est_valid),
        .offset_est(offset_est), .fcw(fcw), .tdc_raw(raw_q), .resid_q8(maf_resid_q8),
        .pol_sel(pol_sel), .ref_offset(ref_offset), .ff_q8(ff_q8), .cap_trim(cap_trim),
        .stage(stage_dbg), .done(align_done));
    assign align_done_dbg = align_done;

    // phase error: loop path uses the TDC output register directly (minimum loop delay)
    wire signed [9:0] err = $signed({2'b0, tdc_raw}) - $signed({2'b0, ref_offset});
    assign err_dbg = err;

    wire signed [17:0] qe;
    delta_sigma_mod u_dsm (.ckref(ckref), .rst_n(rst_n), .en(en), .frac(fcw[15:0]), .qe(qe), .y());
    assign qe_dbg = qe;

    wire [15:0] gain_q4; wire gain_init_done;
    dtc_gain_calibration #(.QE_LAG(QE_LAG)) u_gcal (.ckref(ckref), .rst_n(rst_n), .init_start(init_start),
        .fcw(fcw), .dtc_res(dtc_res), .lms_en(align_done), .qe(qe), .err(err),
        .gain_q4(gain_q4), .init_done(gain_init_done));
    assign dtc_gain_dbg = gain_q4;

    // DTC code = 512 + QE*G   (mid-scale centred, 10 bit)
    wire signed [35:0] prod  = qe * $signed({1'b0, gain_q4});
    wire signed [35:0] cq    = (prod + 36'sd524288) >>> 20;
    wire signed [35:0] cfull = 36'sd512 + cq;
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n)   dtc_code <= 10'd512;
        else if (!en) dtc_code <= 10'd512;
        else          dtc_code <= (cfull < 0) ? 10'd0 : ((cfull > 1023) ? 10'd1023 : cfull[9:0]);
    end

    wire [12:0] ctrl_q8;
    wire signed [15:0] preload_q8 = maf_resid_q8 + ff_q8;
    sspll_dlf #(.KP_COEF(KP_COEF), .KI_COEF(KI_COEF)) u_dlf (.ckref(ckref), .rst_n(rst_n), .en_pre(en),
        .en_loop(align_done), .fcw(fcw), .resid_q8(preload_q8), .err(err), .ctrl_q8(ctrl_q8));
    assign ctrl_q8_dbg = ctrl_q8;

    sync_dither u_sd (.ckdco(ckdco), .rst_n(rst_n), .ctrl_q8(ctrl_q8), .code(ss_code),
                      .therm(ss_therm), .ck_div4());
    sspll_lock_detector u_ld (.ckref(ckref), .rst_n(rst_n), .en(align_done), .err(err), .lock(sspll_lock));
endmodule

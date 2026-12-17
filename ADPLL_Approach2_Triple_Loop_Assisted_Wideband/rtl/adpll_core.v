`timescale 1ps/1fs
//==============================================================================
// adpll_core : all DIGITAL subsystems of the triple-loop wideband ADPLL
//              (AFC coarse loop + CAPLL frequency loop + SSPLL fine phase loop)
// Analog / mixed-signal blocks (DCO, DTC, sampler, TDC, reference) are
// behavioural models in models/.
//==============================================================================
module adpll_core #(
    parameter integer KP_COEF = 6400,
    parameter integer KI_COEF = 200,
    parameter integer QE_LAG  = 1
)(
    input  wire        ckref,
    input  wire        ckdco,
    input  wire        rst_n,
    input  wire        start,
    input  wire [21:0] fcw_in,
    input  wire [7:0]  tdc_raw,
    output wire [5:0]  afc_dctrl,
    output wire [3:0]  capll_dctrl,
    output wire [30:0] sspll_therm,
    output wire [9:0]  dtc_code,
    output wire [1:0]  dtc_res,
    output wire        pol_sel,
    output wire        afc_lock,
    output wire        capll_lock,
    output wire        sspll_lock,
    output wire        adpll_lock,
    output wire [15:0] lock_cycles,
    output wire [21:0] fcw,
    output wire [4:0]  sspll_code,
    output wire [7:0]  cnt_diff,
    output wire signed [31:0] capll_phi_q16,
    output wire [3:0]  capll_dlf_code,
    output wire [3:0]  capll_maf_code,
    output wire signed [9:0]  tdc_err,
    output wire [15:0] dtc_gain,
    output wire signed [17:0] qe,
    output wire [1:0]  ps_stage,
    output wire        ps_done,
    output wire [1:0]  phase,
    output wire        afc_full_search,
    output wire [12:0] ss_ctrl_q8,
    output wire signed [2:0] cap_trim
);
    wire div2_sel;
    wire [6:0] count_ref;
    wire en_afc, en_capll, en_sspll;
    wire [7:0] cnt_snap;
    wire signed [15:0] maf_resid_q8;
    wire [3:0] capll_code;
    wire [5:0] afc_code;
    wire signed [5:0] cap_sum = $signed({2'b0, capll_code}) + cap_trim;

    //--------------------------------------------------------------------------
    // Reset synchroniser (asynchronous assert, synchronous de-assert) and 2-FF
    // synchroniser for 'start'.  'start' and 'rst_n' come from outside (a
    // testbench, a push-button or another clock domain).  Without these, flops
    // that sample them on the same CKREF edge can see different values (a race:
    // one-shot pulses such as the DTC-gain / offset divider starts are then lost).
    // Every block below uses only rst_n_i / start_i.
    //--------------------------------------------------------------------------
    reg [1:0] rst_sync, start_sync;
    wire rst_n_i = rst_sync[1];
    wire start_i = start_sync[1];
    always @(posedge ckref or negedge rst_n)
        if (!rst_n) rst_sync <= 2'b00; else rst_sync <= {rst_sync[0], 1'b1};
    always @(posedge ckref or negedge rst_n_i)
        if (!rst_n_i) start_sync <= 2'b00; else start_sync <= {start_sync[0], start};

    fcw_reg u_fcw (.ckref(ckref), .rst_n(rst_n_i), .start(start_i), .fcw_in(fcw_in), .fcw(fcw),
                   .div2_sel(div2_sel), .dtc_res(dtc_res));

    dco_phase_meas u_meas (.ckdco(ckdco), .ckref(ckref), .rst_n(rst_n_i), .div2_sel(div2_sel),
                           .count_ref(count_ref), .cnt_diff(cnt_diff));

    adpll_sequencer u_seq (.ckref(ckref), .rst_n(rst_n_i), .start(start_i), .afc_lock(afc_lock),
                           .capll_lock(capll_lock), .sspll_lock(sspll_lock),
                           .en_afc(en_afc), .en_capll(en_capll), .en_sspll(en_sspll),
                           .adpll_lock(adpll_lock), .lock_cycles(lock_cycles), .phase(phase));

    afc_loop u_afc (.ckref(ckref), .rst_n(rst_n_i), .en(en_afc), .fcw(fcw), .cnt_diff(cnt_diff),
                    .afc_code(afc_code), .afc_lock(afc_lock), .afc_full_search(afc_full_search));

    capll_loop u_capll (.ckref(ckref), .rst_n(rst_n_i), .en(en_capll), .fcw(fcw), .cnt_diff(cnt_diff),
                        .capll_code(capll_code), .capll_lock(capll_lock), .dlf_code(capll_dlf_code),
                        .maf_code(capll_maf_code), .maf_resid_q8(maf_resid_q8), .cnt_snap(cnt_snap),
                        .phi_q16(capll_phi_q16));

    sspll_loop #(.KP_COEF(KP_COEF), .KI_COEF(KI_COEF), .QE_LAG(QE_LAG)) u_sspll (
        .ckref(ckref), .ckdco(ckdco), .rst_n(rst_n_i), .init_start(start_i), .en(en_sspll), .fcw(fcw),
        .dtc_res(dtc_res), .cnt_snap(cnt_snap), .maf_resid_q8(maf_resid_q8), .tdc_raw(tdc_raw),
        .dtc_code(dtc_code), .pol_sel(pol_sel), .cap_trim(cap_trim), .ss_code(sspll_code),
        .ss_therm(sspll_therm), .sspll_lock(sspll_lock), .err_dbg(tdc_err), .dtc_gain_dbg(dtc_gain),
        .qe_dbg(qe), .stage_dbg(ps_stage), .align_done_dbg(ps_done), .ctrl_q8_dbg(ss_ctrl_q8));

    assign afc_dctrl   = afc_code;
    assign capll_dctrl = en_capll ? ((cap_sum < 0) ? 4'd0 : ((cap_sum > 15) ? 4'd15 : cap_sum[3:0])) : 4'd8;
endmodule

`timescale 1ps/1fs
//==============================================================================
// adpll_top : wideband fast-locking triple-loop ADPLL
//             = digital core (rtl/) + behavioural DCO / DTC / sampler / TDC
//==============================================================================
module adpll_top #(
    parameter integer KP_COEF = 6400,
    parameter integer KI_COEF = 200,
    parameter integer QE_LAG  = 1
)(
    input  wire        ckref,
    input  wire        rst_n,
    input  wire        start,
    input  wire [21:0] fcw_in,
    output wire        ckdco,            // wideband output 1.9-6.1 GHz
    output wire        afc_lock,
    output wire        capll_lock,
    output wire        sspll_lock,
    output wire        adpll_lock,
    output wire [15:0] lock_cycles
);
    wire [5:0]  afc_dctrl;  wire [3:0] capll_dctrl; wire [30:0] sspll_therm;
    wire [9:0]  dtc_code;   wire [1:0] dtc_res;     wire pol_sel; wire [7:0] tdc_raw;
    wire        ckdtc, ckfb;
    wire [21:0] fcw;        wire [4:0] sspll_code;  wire [7:0] cnt_diff;
    wire signed [31:0] capll_phi_q16; wire [3:0] capll_dlf_code, capll_maf_code;
    wire signed [9:0]  tdc_err; wire [15:0] dtc_gain; wire signed [17:0] qe;
    wire [1:0]  ps_stage; wire ps_done; wire [1:0] phase; wire afc_full_search;
    wire [12:0] ss_ctrl_q8; wire signed [2:0] cap_trim;

    adpll_core #(.KP_COEF(KP_COEF), .KI_COEF(KI_COEF), .QE_LAG(QE_LAG)) u_core (
        .ckref(ckref), .ckdco(ckdco), .rst_n(rst_n), .start(start), .fcw_in(fcw_in), .tdc_raw(tdc_raw),
        .afc_dctrl(afc_dctrl), .capll_dctrl(capll_dctrl), .sspll_therm(sspll_therm),
        .dtc_code(dtc_code), .dtc_res(dtc_res), .pol_sel(pol_sel),
        .afc_lock(afc_lock), .capll_lock(capll_lock), .sspll_lock(sspll_lock), .adpll_lock(adpll_lock),
        .lock_cycles(lock_cycles), .fcw(fcw), .sspll_code(sspll_code), .cnt_diff(cnt_diff),
        .capll_phi_q16(capll_phi_q16), .capll_dlf_code(capll_dlf_code), .capll_maf_code(capll_maf_code),
        .tdc_err(tdc_err), .dtc_gain(dtc_gain), .qe(qe), .ps_stage(ps_stage), .ps_done(ps_done),
        .phase(phase), .afc_full_search(afc_full_search), .ss_ctrl_q8(ss_ctrl_q8), .cap_trim(cap_trim));

    dco_model     u_dco  (.afc_code(afc_dctrl), .capll_code(capll_dctrl), .sspll_therm(sspll_therm), .ckdco(ckdco));
    dtc_model     u_dtc  (.ckref(ckref), .code(dtc_code), .res_sel(dtc_res), .ckdtc(ckdtc));
    sampler_model u_samp (.ckdtc(ckdtc), .ckdco(ckdco), .pol_sel(pol_sel), .ckfb(ckfb));
    tdc_model     u_tdc  (.ckdtc(ckdtc), .ckfb(ckfb), .tdc_raw(tdc_raw));
endmodule

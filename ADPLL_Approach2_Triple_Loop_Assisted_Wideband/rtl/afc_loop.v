`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Loop 1 - AFC (coarse frequency search)              [blue block]
//   = DCO tuning-word preset + binary-search frequency estimator (SAR)
// Drives AFC_DCTRL[5:0]: 6 of the 15 DCO control bits, Kdco = 66.5 MHz.
// Uses the shared counter/differentiator output (cnt_diff) of dco_phase_meas.
//==============================================================================
module afc_loop (
    input  wire        ckref,
    input  wire        rst_n,
    input  wire        en,
    input  wire [21:0] fcw,
    input  wire [7:0]  cnt_diff,
    output wire [5:0]  afc_code,
    output wire        afc_lock,
    output wire        afc_full_search
);
    wire [5:0] preset;
    dco_tuning_word_preset u_preset (.fcw(fcw), .afc_preset(preset));
    binary_search_freq_estimator u_sar (
        .ckref(ckref), .rst_n(rst_n), .en(en), .fcw(fcw), .cnt_diff(cnt_diff),
        .preset(preset), .afc_code(afc_code), .done(afc_lock), .full_search(afc_full_search));
endmodule

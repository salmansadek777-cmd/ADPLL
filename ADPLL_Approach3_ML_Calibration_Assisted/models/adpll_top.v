`timescale 1ps/1fs
//==============================================================================
// adpll_top : ML-assisted self-adaptive ADPLL (1.8 - 3.4 GHz)
//             = digital core (rtl/) + behavioural DCO / TDC / PVT sensors
// External interface: FCW in, 'start', a DCO clock
// out, intermediate lock flags + adpll_lock and a lock-cycle counter.
//==============================================================================
module adpll_top #(
    parameter [511:0] Q_INIT = 512'hff6aff9cffceffffff6aff9cffceffffff54ff5bff72ff93ff03ff08ff40ff6bffaaffa1ffa3ffbfff98ff99ffb6ffcaffcfffd0ffd3ffd4ffcaffd6ffd6ffda
)(
    input  wire        ckref,
    input  wire        rst_n,
    input  wire        ml_rst_n,
    input  wire        start,
    input  wire [21:0] fcw_in,
    output wire        ckdco,            // RF / clock output 1.8 - 3.4 GHz (adaptively calibrated)
    output wire        coarse_tuned,
    output wire        freq_locked,
    output wire        phase_locked,
    output wire        adpll_lock,
    output wire [15:0] lock_cycles
);
    reg ml_bg_en = 1'b1;                 // testbench knob: background ML layer on/off
    wire [6:0] pvt_code; wire [6:0] acq_code; wire [11:0] trk_code;
    wire [7:0] tdc_r, tdc_f; wire signed [7:0] temp_code, vdd_code; wire [31:0] ml_op_cnt;
    adpll_core #(.Q_INIT(Q_INIT)) u_core (
        .ckref(ckref), .ckdco(ckdco), .rst_n(rst_n), .ml_rst_n(ml_rst_n), .start(start), .ml_bg_en(ml_bg_en),
        .fcw_in(fcw_in), .tdc_r(tdc_r), .tdc_f(tdc_f), .temp_code(temp_code), .vdd_code(vdd_code),
        .pvt_code(pvt_code), .acq_code(acq_code), .trk_code(trk_code), .coarse_tuned(coarse_tuned),
        .freq_locked(freq_locked), .phase_locked(phase_locked), .adpll_lock(adpll_lock),
        .lock_cycles(lock_cycles), .ml_op_cnt(ml_op_cnt));
    dco_model        u_dco (.pvt_code(pvt_code), .acq_code(acq_code), .trk_code(trk_code), .ckdco(ckdco));
    tdc_model        u_tdc (.ckref(ckref), .ckdco(ckdco), .code_r(tdc_r), .code_f(tdc_f));
    pvt_sensor_model u_sns (.ckref(ckref), .temp_code(temp_code), .vdd_code(vdd_code));
endmodule

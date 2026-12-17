`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Loop 2 - CAPLL (counter-assisted PLL, medium fine correction) [blue]
//  = comparator/integrator + DLF + lock detector + MAF + MUX
//  No TDC in this loop (the third loop provides the final lock).
//  Drives CAPLL_DCTRL[3:0]: 4 of the 15 DCO control bits, Kdco = 7.44 MHz.
//==============================================================================
module capll_loop (
    input  wire        ckref,
    input  wire        rst_n,
    input  wire        en,                   // = AFC_Lock
    input  wire [21:0] fcw,
    input  wire [7:0]  cnt_diff,
    output wire [3:0]  capll_code,           // after MAF mux
    output wire        capll_lock,
    output wire [3:0]  dlf_code,
    output wire [3:0]  maf_code,
    output wire signed [15:0] maf_resid_q8,
    output reg  [7:0]  cnt_snap,             // COUNT snapshot at lock -> offset generator
    output wire signed [31:0] phi_q16
);
    capll_phase_error_acc u_acc (.ckref(ckref), .rst_n(rst_n), .en(en), .fcw(fcw),
                                 .cnt_diff(cnt_diff), .phi_q16(phi_q16));
    capll_dlf u_dlf (.ckref(ckref), .rst_n(rst_n), .en(en), .freeze(capll_lock),
                     .phi_q16(phi_q16), .code(dlf_code));
    capll_lock_detector u_ld (.ckref(ckref), .rst_n(rst_n), .en(en), .phi_q16(phi_q16),
                              .code(dlf_code), .lock(capll_lock));
    moving_average_filter u_maf (.ckref(ckref), .rst_n(rst_n), .en(en), .freeze(capll_lock),
                                 .code_in(dlf_code), .maf_code(maf_code), .resid_q8(maf_resid_q8));
    assign capll_code = capll_lock ? maf_code : dlf_code;
    always @(posedge ckref or negedge rst_n)
        if (!rst_n) cnt_snap <= 8'd0;
        else if (!capll_lock) cnt_snap <= cnt_diff;
endmodule

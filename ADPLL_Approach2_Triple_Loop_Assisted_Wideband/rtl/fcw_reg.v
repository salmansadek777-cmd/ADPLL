`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Frequency Command Word (FCW) register            [blue block]
// FCW = f_set / f_ref  (f_ref = 153.6 MHz), unsigned Q6.16.
// Tracks fcw_in while 'start'=0 and is frozen during the lock sequence.
// Static range decisions derived from FCW:
//   div2_sel : DCO > 3 GHz -> counter clocked by CKDCO/2   (/2 mux)
//   dtc_res  : 0 = 1.1 ps (<2.7 GHz), 1 = 750 fs (2.7-5.7 GHz), 2 = 360 fs (>5.7 GHz)
//              (the three DTC resolution settings)
//==============================================================================
module fcw_reg #(
    parameter [21:0] FCW_3G   = 22'd1280000,   // 3.0 GHz / 153.6 MHz * 2^16
    parameter [21:0] FCW_2P7G = 22'd1152000,   // 2.7 GHz
    parameter [21:0] FCW_5P7G = 22'd2432000    // 5.7 GHz
)(
    input  wire        ckref,
    input  wire        rst_n,
    input  wire        start,
    input  wire [21:0] fcw_in,
    output reg  [21:0] fcw,
    output wire        div2_sel,
    output wire [1:0]  dtc_res
);
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) fcw <= 22'd0;
        else if (!start) fcw <= fcw_in;
    end
    assign div2_sel = (fcw >= FCW_3G);
    assign dtc_res  = (fcw >= FCW_5P7G) ? 2'd2 : ((fcw >= FCW_2P7G) ? 2'd1 : 2'd0);
endmodule

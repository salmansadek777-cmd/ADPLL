`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Frequency Command Word (FCW) register                    [blue block]
// FCW = f_target / f_ref (f_ref = 24 MHz, Yan et al. [8]), unsigned Q7.16 (23 bit).
// 1.5-2.05 GHz -> FCW = 62.5 ... 85.42 (needs 7 integer bits; Approach-2 uses
// Q6.16 because its reference is 153.6 MHz - same meaning, one bit wider).
// Tracks fcw_in while 'start'=0 and is frozen during the lock sequence.
// Split into the integer part (divider base modulus) and the 16-bit fraction
// (input of the phase-prediction accumulator).
//==============================================================================
module fcw_reg (
    input  wire        ckref,
    input  wire        rst_n,
    input  wire        start,
    input  wire [22:0] fcw_in,
    output reg  [22:0] fcw,
    output wire [6:0]  nint,
    output wire [15:0] frac
);
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) fcw <= 23'd0;
        else if (!start) fcw <= fcw_in;
    end
    assign nint = fcw[22:16];
    assign frac = fcw[15:0];
endmodule

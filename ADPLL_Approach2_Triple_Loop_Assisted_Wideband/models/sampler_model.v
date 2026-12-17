`timescale 1ps/1fs
//==============================================================================
// SIMULATION MODEL: sampler, divider-less sub-sampling.
// The first DCO rising edge after CKDTC is passed on as CKFB.  pol_sel = 1 uses
// the inverted DCO (180-degree shift, used by the phase-shifting stage).
//==============================================================================
module sampler_model (
    input  wire ckdtc,
    input  wire ckdco,
    input  wire pol_sel,
    output reg  ckfb
);
    wire ck_s = pol_sel ? ~ckdco : ckdco;
    reg armed;
    initial begin ckfb = 1'b0; armed = 1'b0; end
    always @(posedge ckdtc) begin armed = 1'b1; ckfb = 1'b0; end
    always @(posedge ck_s) if (armed) begin ckfb = 1'b1; armed = 1'b0; end
endmodule

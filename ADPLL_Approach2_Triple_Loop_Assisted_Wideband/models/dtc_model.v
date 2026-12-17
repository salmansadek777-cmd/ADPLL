`timescale 1ps/1fs
//==============================================================================
// SIMULATION MODEL: 10-bit RC-slope DTC
//   res_sel 0 : 1.1 ps   1 : 750 fs   2 : 360 fs
// Delay = (code + INL(code)) * LSB * lsb_scale; bow-shaped INL, peak inl_lsb
// (INL = 4.5 LSB).  CKDTC rising edge = CKREF rising edge + delay.
//==============================================================================
module dtc_model #(
    parameter real LSB0_PS = 1.1,
    parameter real LSB1_PS = 0.75,
    parameter real LSB2_PS = 0.36
)(
    input  wire       ckref,
    input  wire [9:0] code,
    input  wire [1:0] res_sel,
    output reg        ckdtc
);
    real inl_lsb   = 4.5;
    real lsb_scale = 1.0;       // PVT knob: real LSB = nominal * lsb_scale
    real lsb, x, inl, d;
    initial ckdtc = 1'b0;
    always @(posedge ckref) begin
        lsb = (res_sel == 2'd2) ? LSB2_PS : ((res_sel == 2'd1) ? LSB1_PS : LSB0_PS);
        lsb = lsb * lsb_scale;
        x   = code / 1024.0;
        inl = inl_lsb * (1.0 - (2.0 * x - 1.0) * (2.0 * x - 1.0));
        d   = (code + inl) * lsb;
        #(d) ckdtc = 1'b1;
    end
    always @(negedge ckref) ckdtc = 1'b0;
endmodule

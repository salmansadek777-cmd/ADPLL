`timescale 1ps/1fs
//==============================================================================
// SIMULATION MODEL: TDC, LSB = 3.5 ps (2-D Vernier 38.5/35 ps, DLL calibrated)
// Measures CKFB - CKDTC.  Output word is 8 bit so that a full
// 526 ps DCO period at 1.9 GHz fits without saturation - documented deviation.
//==============================================================================
module tdc_model (
    input  wire       ckdtc,
    input  wire       ckfb,
    output reg  [7:0] tdc_raw
);
    real lsb_ps = 3.5;          // PVT knob (residual after DLL calibration)
    real t0, raw, q;
    integer n_conv = 0;         // activity counter (power estimate)
    initial begin tdc_raw = 8'd0; t0 = 0.0; end
    always @(posedge ckdtc) t0 = $realtime;
    always @(posedge ckfb) begin
        raw = $realtime - t0;
        q = $floor(raw / lsb_ps);
        if (q > 255.0) q = 255.0;
        if (q < 0.0)   q = 0.0;
        tdc_raw = $rtoi(q);
        n_conv  = n_conv + 1;
    end
endmodule

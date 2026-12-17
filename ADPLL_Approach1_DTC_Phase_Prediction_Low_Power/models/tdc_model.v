`timescale 1ps/1fs
//==============================================================================
// SIMULATION MODEL: REDUCED-RANGE TDC (Yan et al. [8]; Zhuang & Staszewski [9])
//   Measures dt = t(CKDTC) - t(FREF), signed, LSB = 5 ps, 5-bit output -16..+15
//   (+-80 ps; paper: "an input linearity range of 20 ps is large enough", TA-TDC
//   with two 5-bit delay lines).  A conventional full-range TDC must cover one
//   whole DCO period (667 ps at 1.5 GHz -> 134 levels, 8-bit / 256-stage line);
//   because the DTC has already removed the predicted fractional phase, only
//   the small residual is left, so 32 stages are enough (8x shorter line).
//   Each FREF edge is paired with the CKDTC edge closest to it (within Tref/2).
//   noise_ps : input-referred random timing noise of the comparator chain plus
//              DTC thermal jitter (INPUT ASSUMPTION, chosen so that the in-band
//              phase noise lands at the paper's measured -94 dBc/Hz level).
//   en       : window enable from the phase-prediction logic. Conversions are
//              only made (and counted for the power model) while it is high.
//==============================================================================
module tdc_model #(
    parameter real TREF_PS = 41666.667
)(
    input  wire              ckref,
    input  wire              ckdtc,
    input  wire              en,
    output reg signed [4:0]  tdc_q
);
    real lsb_ps   = 5.0;        // PVT knob
    real noise_ps = 2.0;        // input-referred timing noise (rms)
    integer n_conv = 0;         // activity counter (power estimate)
    real t_r, t_d, q, g, u1, u2;
    reg  r_pend, d_pend;
    integer seed = 4242;
    initial begin tdc_q = 5'sd0; r_pend = 1'b0; d_pend = 1'b0; t_r = 0.0; t_d = 0.0; end

    task convert;
        input real dt;
        begin
            u1 = (($random(seed) & 32'h7fffffff) + 1.0) / 2147483649.0;
            u2 = (($random(seed) & 32'h7fffffff) + 0.0) / 2147483648.0;
            g  = $sqrt(-2.0 * $ln(u1)) * $cos(6.283185307179586 * u2);
            q  = $floor((dt + noise_ps * g) / lsb_ps);
            if (q >  15.0) q =  15.0;
            if (q < -16.0) q = -16.0;
            tdc_q <= #1 $rtoi(q);   // 1 ps clk-to-q: race-free vs. the FREF-domain logic
            if (en) n_conv = n_conv + 1;
        end
    endtask

    always @(posedge ckref) begin
        if (r_pend) convert(TREF_PS);                 // previous FREF found no CKDTC: very late
        t_r = $realtime; r_pend = 1'b1;
        if (d_pend && (t_r - t_d) < 0.5 * TREF_PS) begin
            convert(t_d - t_r); r_pend = 1'b0; d_pend = 1'b0;
        end
    end
    always @(posedge ckdtc) begin
        t_d = $realtime;
        if (r_pend && (t_d - t_r) < 0.5 * TREF_PS) begin
            convert(t_d - t_r); r_pend = 1'b0; d_pend = 1'b0;
        end else d_pend = 1'b1;
    end
endmodule

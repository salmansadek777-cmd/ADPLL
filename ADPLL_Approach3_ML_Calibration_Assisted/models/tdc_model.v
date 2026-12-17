`timescale 1ps/1fs
//==============================================================================
// SIMULATION MODEL: TDC (phase/frequency detector front end), 8 bit, 4 ps LSB
//   On every CKREF edge it measures the time since the last DCO RISING edge
//   (code_r) and since the last DCO FALLING edge (code_f).  code_r is the
//   fractional DCO phase in TDC LSBs; |code_r - code_f| = half a DCO period
//   (used by the learned TDC gain model).  Codes appear 1 ps after the CKREF
//   edge (conversion time) and are sampled by the digital core on the next edge.
//   Non-linearity: INL(code) = inl_lsb * sin(pi*code/64)  (LSB).
//   Input-referred random noise of the delay line (thermal/supply): noise_ps rms.
//   (this noise also removes the dead zone of the quantiser on integer channels)
// Knobs: lsb_ps (process/temperature), inl_lsb, noise_ps.
//==============================================================================
module tdc_model (
    input  wire       ckref,
    input  wire       ckdco,
    output reg  [7:0] code_r,
    output reg  [7:0] code_f
);
    real lsb_ps  = 4.0;
    real inl_lsb = 0.8;
    real noise_ps = 1.5;
    integer seed = 4321;
    real g;
    real t_rise = 0.0, t_fall = 0.0, tr, tf, qr, qf;
    integer n_conv = 0;            // activity counter (power estimate)
    initial begin code_r = 8'd0; code_f = 8'd0; end
    always @(posedge ckdco) t_rise = $realtime;
    always @(negedge ckdco) t_fall = $realtime;
    function real quant; input real t; real q; begin
        q = t / lsb_ps;
        q = q + inl_lsb * $sin(3.141592653589793 * q / 64.0);
        q = $floor(q);
        if (q > 255.0) q = 255.0;
        if (q < 0.0)   q = 0.0;
        quant = q;
    end endfunction
    task gauss; output real gout; real u1, u2; begin
        u1 = (($random(seed) & 32'h7fffffff) + 1.0) / 2147483649.0;
        u2 = (($random(seed) & 32'h7fffffff) + 0.0) / 2147483648.0;
        gout = $sqrt(-2.0 * $ln(u1)) * $cos(6.283185307179586 * u2);
    end endtask
    always @(posedge ckref) begin
        gauss(g);
        tr = $realtime - t_rise + noise_ps * g;
        tf = $realtime - t_fall + noise_ps * g;
        qr = quant(tr); qf = quant(tf);
        n_conv = n_conv + 1;
        code_r <= #1 $rtoi(qr);
        code_f <= #1 $rtoi(qf);
    end
endmodule

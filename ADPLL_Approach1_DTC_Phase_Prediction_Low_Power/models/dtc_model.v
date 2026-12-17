`timescale 1ps/1fs
//==============================================================================
// SIMULATION MODEL: 8-bit DTC (narrow correction), Yan et al. [8] Sec.III-A
//   8 cascaded identical cells, each an inverter loaded by a 32-unit capacitor
//   bank; LSB = 5.1 ps -> 1.3 ns full scale (> one DCO period at 1.5 GHz, 667 ps,
//   with margin for PVT).
//   CKDTC rising edge = CKDIV rising edge + delay, the code is read at the CKDIV
//   edge (it was registered one divider cycle earlier).
//   delay = (code + INL(code)) * LSB * lsb_scale + N(0, jit_ps)
//   INL(code) = bow (peak inl_bow LSB) + inl_rnd[code]: a fixed random code-to-
//   code mismatch pattern of the capacitor units (sigma inl_sig LSB, seeded, the
//   same in every run).  These values are ASSUMPTIONS chosen so that, with the
//   dither switched off, the in-band fractional spur is close to the paper's
//   -19.2 dBc (Fig.13a): the DTC INL is the dominant spur source in [8].
//==============================================================================
module dtc_model #(
    parameter real LSB_PS = 5.1
)(
    input  wire       ckdiv,
    input  wire [7:0] code,
    output reg        ckdtc
);
    real inl_bow   = 0.3;
    real inl_sig   = 0.3;
    real lsb_scale = 1.0;       // PVT knob: real LSB = nominal * lsb_scale
    real jit_ps    = 0.3;       // random delay jitter (rms)
    real inl_rnd [0:255];
    real lsb, x, inl, d, g, u1, u2;
    integer seed = 99, iseed = 2019, i;
    integer n_conv = 0;         // activity counter (power estimate)
    task gauss_s;
        inout integer s;
        output real gout;
        real v1, v2;
        begin
            v1 = (($random(s) & 32'h7fffffff) + 1.0) / 2147483649.0;
            v2 = (($random(s) & 32'h7fffffff) + 0.0) / 2147483648.0;
            gout = $sqrt(-2.0 * $ln(v1)) * $cos(6.283185307179586 * v2);
        end
    endtask
    initial begin
        ckdtc = 1'b0;
        for (i = 0; i < 256; i = i + 1) begin gauss_s(iseed, g); inl_rnd[i] = g; end
    end
    always @(posedge ckdiv) begin
        lsb = LSB_PS * lsb_scale;
        x   = code / 256.0;
        inl = inl_bow * (1.0 - (2.0 * x - 1.0) * (2.0 * x - 1.0)) + inl_sig * inl_rnd[code];
        gauss_s(seed, g);
        d   = (code + inl) * lsb + jit_ps * g;
        if (d < 0.0) d = 0.0;
        n_conv = n_conv + 1;
        #(d) ckdtc = 1'b1;
    end
    always @(negedge ckdiv) ckdtc = 1'b0;
endmodule

`timescale 1ps/1fs
//==============================================================================
// SIMULATION MODEL (not synthesisable): reference oscillator, 153.6 MHz
// Edge k is placed at k*Tref + N(0,JIT_PS): absolute-time scheduling, no drift.
// 0.29 ps rms == -153 dBc/Hz white phase-noise floor integrated over the
// 76.8 MHz Nyquist band.
//==============================================================================
module ref_clock_model #(
    parameter real    F_REF_HZ = 153.6e6,
    parameter real    JIT_PS   = 0.29,
    parameter integer SEED     = 7
)(
    output reg ckref
);
    real tref, td, g;
    integer k, seed;
    task gauss;
        output real gout;
        real u1, u2;
        begin
            u1 = (($random(seed) & 32'h7fffffff) + 1.0) / 2147483649.0;
            u2 = (($random(seed) & 32'h7fffffff) + 0.0) / 2147483648.0;
            gout = $sqrt(-2.0 * $ln(u1)) * $cos(6.283185307179586 * u2);
        end
    endtask
    initial begin
        tref  = 1.0e12 / F_REF_HZ;
        seed  = SEED;
        ckref = 1'b0;
        k = 1;
        forever begin
            gauss(g);
            td = k * tref + JIT_PS * g - $realtime;
            if (td < 1.0) td = 1.0;
            #(td) ckref = 1'b1;
            #(tref * 0.5) ckref = 1'b0;
            k = k + 1;
        end
    end
endmodule

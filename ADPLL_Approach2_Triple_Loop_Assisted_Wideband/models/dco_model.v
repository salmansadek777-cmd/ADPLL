`timescale 1ps/1fs
//==============================================================================
// SIMULATION MODEL (not synthesisable): 15-bit ring-oscillator DCO, 1.9-6.1 GHz
//   f = f_scale*[F0 + K_AFC*afc + K_CAP*capll + K_SS*popcount(therm)] + f_shift
//   Kdco = 66.5 MHz (6-bit AFC) / 7.44 MHz (4-bit CAPLL) / 531 kHz (5-bit SSPLL,
//   31 thermometer cells).
//   F0 = 1.85 GHz  ->  f(0,8,16) = 1.918 GHz ... f(63,15,31) = 6.168 GHz
// Noise: white-FM ring-oscillator noise (period random walk).  Level is an INPUT
//   ASSUMPTION: L(1 MHz) = L1MHZ_DBC, for a free-running ring DCO
//   (~-102 dBc/Hz at 6 MHz -> -86.4 dBc/Hz at 1 MHz), constant over the
//   band (phase noise kept constant by current scaling).
//        per-cycle period jitter  sigma_T^2 = L(df)*df^2/f^3
// Knobs for PVT tests (hierarchical access): f_scale, k_scale_*, f_shift_hz,
//   noise_scale.
//==============================================================================
module dco_model #(
    parameter real    F0_HZ      = 1.85e9,
    parameter real    K_AFC_HZ   = 66.5e6,
    parameter real    K_CAP_HZ   = 7.44e6,
    parameter real    K_SS_HZ    = 0.531e6,
    parameter real    L1MHZ_DBC  = -86.4,
    parameter integer SEED       = 12345
)(
    input  wire [5:0]  afc_code,
    input  wire [3:0]  capll_code,
    input  wire [30:0] sspll_therm,
    output reg         ckdco
);
    real k_scale_afc = 1.0;
    real k_scale_cap = 1.0;
    real k_scale_ss  = 1.0;
    real f_scale     = 1.0;
    real f_shift_hz  = 0.0;
    real noise_scale = 1.0;
    real f_now_hz    = 1.85e9;     // noiseless frequency set by the code (waveform)
    real f_inst_hz   = 1.85e9;     // instantaneous frequency incl. jitter

    integer seed, i, pc;
    real f, T, sigma, g, tk, lin;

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
        seed  = SEED;
        ckdco = 1'b0;
        lin   = $pow(10.0, L1MHZ_DBC / 10.0);
        forever begin
            pc = 0;
            for (i = 0; i < 31; i = i + 1) if (sspll_therm[i] === 1'b1) pc = pc + 1;
            f = f_scale * (F0_HZ + k_scale_afc * K_AFC_HZ * afc_code
                                 + k_scale_cap * K_CAP_HZ * capll_code
                                 + k_scale_ss  * K_SS_HZ  * pc) + f_shift_hz;
            if (f < 0.2e9) f = 0.2e9;
            f_now_hz = f;
            T     = 1.0e12 / f;
            sigma = noise_scale * $sqrt(lin * 1.0e12 / (f * f * f)) * 1.0e12;
            gauss(g);
            tk = T + sigma * g;
            if (tk < 0.25 * T) tk = 0.25 * T;
            f_inst_hz = 1.0e12 / tk;
            ckdco = 1'b1;
            #(tk * 0.5);
            ckdco = 1'b0;
            #(tk * 0.5);
        end
    end
endmodule

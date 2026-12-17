`timescale 1ps/1fs
//==============================================================================
// SIMULATION MODEL (not synthesisable): 0.6 V low-supply DCO, 1.5-2.05 GHz
//   (slide: "0.6 V ring-oscillator DCO"; Yan et al. [8] Sec.III-B: 0.6 V DCO,
//    1.5-2.05 GHz, coarse step 24 MHz/LSB = f_REF so that the coarse OTW can be
//    predicted directly from FCW; Lee et al. [10]: DCO power grows with the
//    number of tuning bits -> only a coarse and a fine bank are used here)
//   f = f_scale*[F0 + k_scale_c*K_C*coarse + k_scale_f*K_F*fine] + f_shift
//   coarse (OTW_C / PVT bank) : 5 bit , K_C = 24 MHz   (coarse OTW predictor)
//   fine   (tracking bank)    : 14 bit, K_F = 3.125 kHz (digital loop filter),
//                               range 51.2 MHz = 2.1 coarse LSB (overlap for PVT)
//   F0 = 1.44 GHz (= 60*f_REF) -> f(0,0) = 1.440 GHz ... f(31,16383) = 2.235 GHz
// Noise: white-FM oscillator noise (period random walk).  Level is an INPUT
//   ASSUMPTION: L(1 MHz) = L1MHZ_DBC = -121 dBc/Hz, so that the closed loop
//   reproduces the paper's measured -120.5 dBc/Hz at 1 MHz (Fig.12 of [8]),
//   which lies outside the 100 kHz loop bandwidth.
//        per-cycle period jitter  sigma_T^2 = L(df)*df^2/f^3
// Knobs for PVT tests (hierarchical access): f_scale, k_scale_c, k_scale_f,
//   f_shift_hz, noise_scale.
//==============================================================================
module dco_model #(
    parameter real    F0_HZ     = 1.44e9,
    parameter real    K_C_HZ    = 24.0e6,
    parameter real    K_F_HZ    = 3.125e3,
    parameter real    L1MHZ_DBC = -121.0,
    parameter integer SEED      = 12345
)(
    input  wire [4:0]  otw_coarse,
    input  wire [13:0] otw_fine,
    output reg         ckdco
);
    real k_scale_c   = 1.0;
    real k_scale_f   = 1.0;
    real f_scale     = 1.0;
    real f_shift_hz  = 0.0;
    real noise_scale = 1.0;
    real f_now_hz    = 1.44e9;     // noiseless frequency set by the tuning word (waveform)
    real f_inst_hz   = 1.44e9;     // instantaneous frequency incl. jitter

    integer seed;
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
            f = f_scale * (F0_HZ + k_scale_c * K_C_HZ * otw_coarse
                                 + k_scale_f * K_F_HZ * otw_fine) + f_shift_hz;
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

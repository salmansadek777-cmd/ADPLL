`timescale 1ps/1fs
//==============================================================================
// SIMULATION MODEL (not synthesisable): ring-oscillator DCO, 1.8-3.4 GHz band
//   three capacitor banks as in a phase-domain ADPLL:
//     PVT bank          7 bit, K_P = 18 MHz     (set once by the predictor)
//     acquisition bank  7 bit, K_A = 1 MHz      (predictor / recalibration)
//     tracking bank    12 bit, K_T = 2.5 kHz    (digital loop filter)
//   f = f_scale*[F0 + k_scale*(K_P*pvt + K_A*acq + K_T*trk)] + f_shift
//   F0 = 1.50 GHz -> f(0,0,0) = 1.500 GHz ... f(127,127,4095) = 3.923 GHz
// Noise: white-FM ring-oscillator noise (period random walk).  Level is an INPUT
//   ASSUMPTION: L(1 MHz) = L1MHZ_DBC at 2.4 GHz (scaled with f^2 over the band).
//        per-cycle period jitter  sigma_T^2 = L(df)*df^2/f^3
// Knobs (hierarchical access from the testbench): f_scale (process, voltage,
//   temperature and drift), k_scale (bank gain), f_shift_hz, noise_scale.
//==============================================================================
module dco_model #(
    parameter real    F0_HZ     = 1.50e9,
    parameter real    K_P_HZ    = 18.0e6,
    parameter real    K_A_HZ    = 1.0e6,
    parameter real    K_T_HZ    = 2.5e3,
    parameter real    L1MHZ_DBC = -100.0,
    parameter integer SEED      = 12345
)(
    input  wire [6:0]  pvt_code,
    input  wire [6:0]  acq_code,
    input  wire [11:0] trk_code,
    output reg         ckdco
);
    real k_scale     = 1.0;
    real f_scale     = 1.0;
    real f_shift_hz  = 0.0;
    real noise_scale = 1.0;
    real f_now_hz    = 2.4e9;      // noiseless frequency set by the codes (waveform)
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
        forever begin
            f = f_scale * (F0_HZ + k_scale * (K_P_HZ * pvt_code + K_A_HZ * acq_code + K_T_HZ * trk_code)) + f_shift_hz;
            if (f < 0.5e9) f = 0.5e9;
            f_now_hz = f;
            T     = 1.0e12 / f;
            // L(1 MHz) defined at 2.4 GHz; white-FM level scales with f^2
            lin   = $pow(10.0, L1MHZ_DBC / 10.0) * (f / 2.4e9) * (f / 2.4e9);
            sigma = noise_scale * $sqrt(lin * 1.0e12 / (f * f * f)) * 1.0e12;
            gauss(g);
            tk = T + sigma * g;
            if (tk < 0.25 * T) tk = 0.25 * T;
            ckdco = 1'b1;
            #(tk * 0.5);
            ckdco = 1'b0;
            #(tk * 0.5);
        end
    end
endmodule

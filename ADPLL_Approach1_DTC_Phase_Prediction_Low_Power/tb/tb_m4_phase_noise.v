`timescale 1ps/1fs
//==============================================================================
// TB METRIC 4 : phase noise / jitter at 1.827 GHz (paper Fig.12: -41.23 dBc,
//   1.07 ps, L(100k) -94.5, L(1M) -120.5 dBc/Hz) + band edges (1.5 / 2.05 GHz),
//   a control run with DCO noise switched off, and the in-band fractional spur
//   at 23.44 kHz with the sigma-delta dither on and off (paper Fig.13).
//   Output: metric4_psd_1p827GHz.csv (SSB phase-noise spectrum).
//==============================================================================
module tb_m4_phase_noise;
    adpll_bench b();
    integer pass;
    initial begin
        b.metric4_phase_noise(1, pass);
        $finish;
    end
endmodule

`timescale 1ps/1fs
//==============================================================================
// TB METRIC 4 : phase noise / jitter at 3.5 GHz (integrated 10 kHz - 10 MHz)
//   + band edges (1.9 / 6.1 GHz) and a control run with DCO noise switched off.
//   Output: metric4_psd_3p5GHz.csv (SSB phase-noise spectrum).
//==============================================================================
module tb_m4_phase_noise;
    adpll_bench b();
    integer pass;
    initial begin
        b.metric4_phase_noise(1, pass);
        $finish;
    end
endmodule

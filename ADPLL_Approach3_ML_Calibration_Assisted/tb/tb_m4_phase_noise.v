`timescale 1ps/1fs
//==============================================================================
// TB METRIC 4 : phase noise / jitter at 2.4 GHz (integrated 10 kHz - 10 MHz)
//   + band edges (2.0 / 3.0 GHz) and a fractional channel.
//   Output: metric4_psd_2p4GHz.csv (SSB phase-noise spectrum).
//==============================================================================
module tb_m4_phase_noise;
    adpll_bench b();
    integer pass;
    initial begin
        #1000;
        b.metric4_phase_noise(1, pass);
        $finish;
    end
endmodule

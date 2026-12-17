`timescale 1ps/1fs
//==============================================================================
// TB METRIC 1 : frequency tuning range 1.9-6.1 GHz
//   (a) open-loop DCO extremes with forced codes, (b) closed-loop lock at NPTS
//   equally spaced frequencies, frequency measured by phase-slope fit.
//   plusarg: +NPTS=<n>   (default 22 -> 0.2 GHz steps)
//==============================================================================
module tb_m1_tuning_range;
    adpll_bench b();
    integer pass, npts;
    initial begin
        if (!$value$plusargs("NPTS=%d", npts)) npts = 22;
        b.metric1_tuning_range(npts, pass);
        $finish;
    end
endmodule

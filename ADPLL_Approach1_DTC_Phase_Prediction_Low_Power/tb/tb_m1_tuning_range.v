`timescale 1ps/1fs
//==============================================================================
// TB METRIC 1 : frequency tuning range 1.5-2.05 GHz (Yan et al. [8], slide 14)
//   (a) open-loop DCO extremes with forced codes, (b) closed-loop lock at NPTS
//   equally spaced targets, frequency measured by phase-slope fit.
//   plusarg: +NPTS=<n>   (default 12 -> 0.05 GHz steps)
//==============================================================================
module tb_m1_tuning_range;
    adpll_bench b();
    integer pass, npts;
    initial begin
        if (!$value$plusargs("NPTS=%d", npts)) npts = 12;
        b.metric1_tuning_range(npts, pass);
        $finish;
    end
endmodule

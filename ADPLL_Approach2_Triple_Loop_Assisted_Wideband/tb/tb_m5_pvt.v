`timescale 1ps/1fs
//==============================================================================
// TB METRIC 5 : PVT robustness - 100 PVT samples + drift after lock
//   plusargs: +NPVT=<samples> (default 100)  +PVT_RATE=<drift ramp, kHz/us> (default 0.0)
//             +PVT17=1  run the earlier 17-corner test instead
//==============================================================================
module tb_m5_pvt;
    adpll_bench b();
    integer pass, npvt, p17;
    real rate;
    initial begin
        if (!$value$plusargs("NPVT=%d", npvt))     npvt = 100;
        if (!$value$plusargs("PVT_RATE=%f", rate)) rate = 0.0;
        if (!$value$plusargs("PVT17=%d", p17))     p17 = 0;
        if (p17) b.metric5_pvt(1, pass);
        else     b.metric5_pvt100(npvt, rate, pass);
        $finish;
    end
endmodule

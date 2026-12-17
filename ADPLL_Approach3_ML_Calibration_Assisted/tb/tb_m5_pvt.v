`timescale 1ps/1fs
//==============================================================================
// TB METRIC 5 : PVT robustness - the 100 PVT samples of tb/pvt100_samples.v
//   (process DCO frequency/gain, TDC LSB, supply, temperature at start, then a
//   temperature/supply drift after lock).  With +FULL=1 (default) the same 100
//   samples are repeated with the background ML layer switched off.
//   plusargs: +FULL=<0|1>  +DRIFT_US=<drift ramp time, default 30>
//==============================================================================
module tb_m5_pvt;
    adpll_bench b();
    integer pass, full, dus;
    initial begin
        if (!$value$plusargs("FULL=%d", full)) full = 1;
        if ($value$plusargs("DRIFT_US=%d", dus)) b.drift_us = dus;
        #1000;
        b.metric5_pvt(full, pass);
        $finish;
    end
endmodule

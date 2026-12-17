`timescale 1ps/1fs
//==============================================================================
// TB METRIC 2 : locking / settling time over random targets in 1.5-2.05 GHz
//   (paper Fig.15: ~20 us).  Settling is measured independently of the DUT
//   lock flag (moving-average phase-error band, see adpll_bench.v).
//   plusargs: +N=<number of random targets> (default 200), +SEED=<seed>
//   Output: metric2_lock_times.csv
//==============================================================================
module tb_m2_lock_time;
    adpll_bench b();
    integer pass, n, seed;
    initial begin
        if (!$value$plusargs("N=%d", n))       n = 200;
        if (!$value$plusargs("SEED=%d", seed)) seed = 2019;
        b.metric2_lock_time(n, seed, pass);
        $finish;
    end
endmodule

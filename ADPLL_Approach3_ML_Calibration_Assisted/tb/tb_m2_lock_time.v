`timescale 1ps/1fs
//==============================================================================
// TB METRIC 2 : locking / settling time over random frequencies in 1.8-3.4 GHz.
//   Settling is measured independently of the DUT lock flag (moving-average
//   phase-error band, see adpll_bench.v).
//   plusargs: +N=<number of random frequencies> (default 500)
//             +SEED=<seed>  (default 2026)
//   Output: metric2_lock_times.csv in the simulation run directory.
//==============================================================================
module tb_m2_lock_time;
    adpll_bench b();
    integer pass, n, seed;
    initial begin
        if (!$value$plusargs("N=%d", n))       n = 500;
        if (!$value$plusargs("SEED=%d", seed)) seed = 2026;
        #1000;
        b.metric2_lock_time(n, seed, pass);
        $finish;
    end
endmodule

`timescale 1ps/1fs
//==============================================================================
// TB RACE STRESS : drives 'start' (a) with a BLOCKING assignment exactly at the
// CKREF edge and (b) at random sub-cycle offsets (asynchronous start, like a
// push-button). Checks lock, frequency error and that both one-shot dividers
// ran (DTC gain start value non-zero, offset generator valid).
// Test code: adpll_bench.check_race      plusarg +N=<runs> (default 40)
//==============================================================================
module tb_race_stress;
    adpll_bench b();
    integer n, pass;
    initial begin
        if (!$value$plusargs("N=%d", n)) n = 40;
        b.check_race(n, pass);
        $finish;
    end
endmodule

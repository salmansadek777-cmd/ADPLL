`timescale 1ps/1fs
//==============================================================================
// TB FAULT INJECTION : negative controls for the verification itself.
// Each fault makes the DESIGN misbehave; the testbench must REJECT every one.
//   F1: final lock flag raised as soon as the ML preset starts (step B)
//   F2: FCW register corrupted by +16 LSB (DUT locks to the wrong frequency)
//   F3: learned TDC gain forced to 0 (phase detector gain broken)
// Test code: adpll_bench.check_fault.   plusarg +N=<runs per fault> (default 20)
//==============================================================================
module tb_fault_injection;
    adpll_bench b();
    integer n, pass;
    initial begin
        if (!$value$plusargs("N=%d", n)) n = 20;
        #1000;
        b.check_fault(n, pass);
        $finish;
    end
endmodule

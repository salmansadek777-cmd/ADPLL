`timescale 1ps/1fs
//==============================================================================
// TB FAULT INJECTION : negative controls for the verification itself.
// Each fault makes the DESIGN misbehave; the testbench must REJECT every one.
//   F1: final lock flag tied to OTW (coarse-tune) lock
//   F2: final lock flag tied to FACQ (frequency) lock
//   F3: DTC gain forced to 0 (phase prediction / DTC disabled)
// Test code: adpll_bench.check_fault.   plusarg +N=<runs per fault> (default 20)
//==============================================================================
module tb_fault_injection;
    adpll_bench b();
    integer n, pass;
    initial begin
        if (!$value$plusargs("N=%d", n)) n = 20;
        b.check_fault(n, pass);
        $finish;
    end
endmodule

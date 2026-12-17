`timescale 1ps/1fs
//==============================================================================
// TB METRIC 3 : power consumption - ACTIVITY-BASED MODEL ESTIMATE
//   Counts DCO / divider / prediction / digital / DTC / TDC events while locked
//   at 1.5, 1.8 and 2.05 GHz and multiplies by per-event energies derived from
//   the paper's 1.8 GHz breakdown (see docs/POWER_MODEL.md).  Not a measurement.
//==============================================================================
module tb_m3_power;
    adpll_bench b();
    integer pass;
    initial begin
        b.metric3_power(pass);
        $finish;
    end
endmodule

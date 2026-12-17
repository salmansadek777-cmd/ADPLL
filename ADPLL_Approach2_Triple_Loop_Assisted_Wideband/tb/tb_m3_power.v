`timescale 1ps/1fs
//==============================================================================
// TB METRIC 3 : power consumption - ACTIVITY-BASED MODEL ESTIMATE
//   Switching events are counted in simulation (DCO cycles, counter clocks,
//   CKDCO/4 clocks, reference cycles, TDC conversions) and multiplied by
//   energy-per-event values.  This is NOT a power measurement: RTL simulation
//   cannot measure the power of an analog ring DCO/TDC.  See docs/POWER_MODEL.md
//==============================================================================
module tb_m3_power;
    adpll_bench b();
    integer ok;
    initial begin
        b.metric3_power(ok);
        $finish;
    end
endmodule

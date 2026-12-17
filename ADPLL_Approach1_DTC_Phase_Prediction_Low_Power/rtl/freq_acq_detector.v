`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Frequency-acquisition phase detector (gear 0 of the multi-step lock
// control).  Integer phase error of the DCO taken from the divider phase:
//        phi[k] = phi[k-1] + (FCW - cnt_diff[k])      (DCO cycles, Q16;
//                                                      positive = DCO too slow)
// This is the counter-based phase estimate of [8] (accuracy one DCO period);
// it needs no TDC, so the TDC/DTC stay switched off (low power) until the
// frequency is within reach of the reduced-range TDC.  fll_lock is raised when
// |phi| <= 1 DCO cycle for LD_CYCLES consecutive reference cycles
// (the |phi_E| < threshold for k_C periods rule of [8]).
//==============================================================================
module freq_acq_detector #(parameter integer LD_CYCLES = 24, parameter integer MIN_CYCLES = 32)(
    input  wire               ckref,
    input  wire               rst_n,
    input  wire               en,
    input  wire [22:0]        fcw,
    input  wire [7:0]         cnt_diff,
    output reg signed [23:0]  phi_q16,
    output reg                fll_lock
);
    wire signed [31:0] d    = $signed({9'b0, fcw}) - $signed({8'b0, cnt_diff, 16'b0});
    wire signed [31:0] pn   = $signed({{8{phi_q16[23]}}, phi_q16}) + d;
    wire signed [23:0] pn_s = (pn > 32'sd4194303) ? 24'sd4194303 : ((pn < -32'sd4194304) ? -24'sd4194304 : pn[23:0]);
    wire [23:0] mag = phi_q16[23] ? -phi_q16 : phi_q16;
    reg [7:0] cnt, age;
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n)   begin phi_q16 <= 0; fll_lock <= 1'b0; cnt <= 0; age <= 0; end
        else if (!en) begin phi_q16 <= 0; fll_lock <= 1'b0; cnt <= 0; age <= 0; end
        else begin
            phi_q16 <= pn_s;
            if (age != 8'hFF) age <= age + 1'b1;
            if (!fll_lock) begin
                if (mag <= 24'd65536) cnt <= cnt + 1'b1; else cnt <= 0;
                if (cnt >= LD_CYCLES-1 && age >= MIN_CYCLES) fll_lock <= 1'b1;
            end
        end
    end
endmodule

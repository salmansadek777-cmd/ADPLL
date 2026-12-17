`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: CAPLL frequency comparator + integrator
//   e_f[k] = cnt_diff[k] - FCW        (frequency error, DCO cycles/ref period, Q16)
//   phi[k] = phi[k-1] + e_f[k]        (phase error in DCO cycles, Q16)
//==============================================================================
module capll_phase_error_acc (
    input  wire               ckref,
    input  wire               rst_n,
    input  wire               en,
    input  wire [21:0]        fcw,
    input  wire [7:0]         cnt_diff,
    output reg signed [31:0]  phi_q16
);
    wire signed [31:0] e_f = $signed({8'b0, cnt_diff, 16'b0}) - $signed({10'b0, fcw});
    localparam signed [31:0] LIM = 32'sd536870912;       // 2^29 saturation
    wire signed [31:0] nxt = phi_q16 + e_f;
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n)   phi_q16 <= 32'sd0;
        else if (!en) phi_q16 <= 32'sd0;
        else          phi_q16 <= (nxt > LIM) ? LIM : ((nxt < -LIM) ? -LIM : nxt);
    end
endmodule

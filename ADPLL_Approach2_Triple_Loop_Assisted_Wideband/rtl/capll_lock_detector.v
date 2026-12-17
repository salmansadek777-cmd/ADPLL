`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: CAPLL lock detector
//   lock when, for LD_CYCLES consecutive reference cycles,
//     (a) |phi| <= THR (phase error in DCO cycles)   and
//     (b) the DLF code stays within +-2 of the code seen when the window started
//         (frequency settled -> the 64-tap MAF window only holds steady-state codes)
//==============================================================================
module capll_lock_detector #(
    parameter [31:0] THR_Q16   = 32'd196608,    // 3.0 DCO cycles
    parameter        LD_CYCLES = 80
)(
    input  wire              ckref,
    input  wire              rst_n,
    input  wire              en,
    input  wire signed [31:0] phi_q16,
    input  wire [3:0]        code,
    output reg               lock
);
    reg [8:0] cnt;
    reg [3:0] cref;
    wire [31:0] mag = phi_q16[31] ? -phi_q16 : phi_q16;
    wire signed [5:0] dc = $signed({2'b0, code}) - $signed({2'b0, cref});
    wire code_ok = (dc >= -6'sd2) && (dc <= 6'sd2);
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n)   begin cnt <= 0; cref <= 0; lock <= 1'b0; end
        else if (!en) begin cnt <= 0; cref <= 0; lock <= 1'b0; end
        else if (!lock) begin
            if (cnt == 0) cref <= code;
            if (mag <= THR_Q16 && (cnt == 0 || code_ok)) begin
                cnt <= cnt + 1'b1;
                if (cnt == LD_CYCLES-1) lock <= 1'b1;
            end else cnt <= 0;
        end
    end
endmodule

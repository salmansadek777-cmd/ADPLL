`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: SSPLL lock detector with hysteresis
//   lock   : |err| <= THR TDC-LSB for LD_CYCLES consecutive reference cycles
//   unlock : |err| > 3*THR for 8 consecutive cycles
//==============================================================================
module sspll_lock_detector #(parameter integer THR = 6, parameter integer LD_CYCLES = 48)(
    input  wire              ckref,
    input  wire              rst_n,
    input  wire              en,
    input  wire signed [9:0] err,
    output reg               lock
);
    reg [7:0] cnt, ucnt;
    wire [9:0] mag = err[9] ? -err : err;
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n)   begin cnt <= 0; ucnt <= 0; lock <= 1'b0; end
        else if (!en) begin cnt <= 0; ucnt <= 0; lock <= 1'b0; end
        else if (!lock) begin
            ucnt <= 0;
            if (mag <= THR) begin cnt <= cnt + 1'b1; if (cnt == LD_CYCLES-1) lock <= 1'b1; end
            else cnt <= 0;
        end else begin
            cnt <= 0;
            if (mag > 3*THR) begin ucnt <= ucnt + 1'b1; if (ucnt == 7) lock <= 1'b0; end
            else ucnt <= 0;
        end
    end
endmodule

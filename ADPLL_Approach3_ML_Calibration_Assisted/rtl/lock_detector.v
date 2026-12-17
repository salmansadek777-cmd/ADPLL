`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: phase lock detector                                      [blue]
//   lock   : |PHE| < 0.03 cycle for 12 consecutive reference cycles
//   unlock : |PHE| > 0.15 cycle for 8 consecutive reference cycles
//==============================================================================
module lock_detector #(parameter integer THR = 1966, parameter integer N_LOCK = 12,
                       parameter integer THR_UL = 9830, parameter integer N_UNLOCK = 8)(
    input  wire               ckref,
    input  wire               rst_n,
    input  wire               en,
    input  wire signed [31:0] phe,
    output reg                lock
);
    wire [31:0] pa = phe[31] ? -phe : phe;
    reg  [5:0]  cnt;
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n)   begin cnt <= 0; lock <= 1'b0; end
        else if (!en) begin cnt <= 0; lock <= 1'b0; end
        else if (!lock) begin
            if (pa < THR) begin cnt <= cnt + 1'b1; if (cnt == N_LOCK-1) begin lock <= 1'b1; cnt <= 0; end end
            else cnt <= 0;
        end else begin
            if (pa > THR_UL) begin cnt <= cnt + 1'b1; if (cnt == N_UNLOCK-1) begin lock <= 1'b0; cnt <= 0; end end
            else cnt <= 0;
        end
    end
endmodule

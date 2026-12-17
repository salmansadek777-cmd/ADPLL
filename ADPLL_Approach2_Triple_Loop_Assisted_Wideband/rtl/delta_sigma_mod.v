`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Delta-Sigma modulator (MASH 1-1, 2nd order) for fractional-N
// The sub-sampling loop has no divider, so the modulator produces the
// accumulated quantisation error the DTC must cancel:
//     QE[k] = e2[k-1] - e2[k]   in DCO periods, range (-1,+1) -> "QE range of two"
// y[k] = c1 + c2 - c2[k-1] is the integer stream (debug only).
//==============================================================================
module delta_sigma_mod (
    input  wire               ckref,
    input  wire               rst_n,
    input  wire               en,
    input  wire [15:0]        frac,         // fractional part of FCW (Q0.16)
    output reg signed [17:0]  qe,           // Q2.16 signed
    output reg signed [2:0]   y
);
    reg [15:0] acc1, acc2;
    reg        c2_d;
    wire [16:0] a1n = {1'b0, acc1} + {1'b0, frac};
    wire [16:0] a2n = {1'b0, acc2} + {1'b0, a1n[15:0]};
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n)   begin acc1 <= 0; acc2 <= 0; c2_d <= 0; qe <= 0; y <= 0; end
        else if (!en) begin acc1 <= 0; acc2 <= 0; c2_d <= 0; qe <= 0; y <= 0; end
        else begin
            acc1 <= a1n[15:0];
            acc2 <= a2n[15:0];
            c2_d <= a2n[16];
            qe   <= $signed({2'b0, acc2}) - $signed({2'b0, a2n[15:0]});
            y    <= $signed({2'b0, a1n[16]}) + $signed({2'b0, a2n[16]}) - $signed({2'b0, c2_d});
        end
    end
endmodule

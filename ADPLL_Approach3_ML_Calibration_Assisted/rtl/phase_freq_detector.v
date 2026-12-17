`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: phase / frequency detector (phase-domain, TDC based)     [blue]
//   Reference phase  R_R[k] = R_R[k-1] + FCW                   (Q16.16 cycles)
//   DCO phase        R_V[k] = NV[k] + eps[k]                   (counter + TDC)
//   Phase error      PHE[k] = R_R[k] - R_V[k]                  (Q16.16, signed)
//   'restart' re-aligns R_R to the present DCO phase (PHE -> 0); the PHE that
//   follows a restart is the frequency error accumulated per reference cycle,
//   which the model-based acquisition uses as a frequency measurement.
//   eps (fractional DCO phase, 0..1 cycle) = TDC code x learned 1/period,
//   supplied by the learned TDC gain/linearity model.
//==============================================================================
module phase_freq_detector (
    input  wire               ckref,
    input  wire               rst_n,
    input  wire               en,
    input  wire               restart,
    input  wire [21:0]        fcw,
    input  wire [15:0]        nv_now,
    input  wire [16:0]        eps_q16,
    output reg  signed [31:0] phe            // registered phase error, cycles Q16
);
    reg  [31:0] rr;
    wire [31:0] theta_v = {nv_now, 16'd0} + {15'd0, eps_q16};
    wire [31:0] phe_n   = rr - theta_v;
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n)       begin rr <= 32'd0; phe <= 32'sd0; end
        else if (!en)     begin rr <= theta_v + {10'd0, fcw}; phe <= 32'sd0; end
        else if (restart) begin rr <= theta_v + {10'd0, fcw}; phe <= 32'sd0; end
        else              begin rr <= rr + {10'd0, fcw};      phe <= phe_n; end
    end
endmodule

`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: CAPLL digital loop filter (PI) -> 4-bit DCO code (Kdco = 7.44 MHz)
//   ctrl = CODE_INIT - (Kp*phi + I),  I += Ki*phi       (phi>0 : DCO too fast)
//   Kp = KP_Q4/16 = 0.75 code/cycle,  Ki = KI_Q6/64 = 1/32 code/cycle
//==============================================================================
module capll_dlf #(
    parameter [3:0] CODE_INIT = 4'd8,
    parameter       KP_Q4     = 12,
    parameter       KI_Q6     = 2
)(
    input  wire              ckref,
    input  wire              rst_n,
    input  wire              en,
    input  wire              freeze,
    input  wire signed [31:0] phi_q16,
    output reg  [3:0]        code
);
    reg  signed [39:0] I;
    wire signed [39:0] up   = (phi_q16 * KP_Q4) >>> 4;
    wire signed [39:0] ctrl = ($signed({36'b0, CODE_INIT}) <<< 16) - up - I;
    wire signed [39:0] rnd  = (ctrl + 40'sd32768) >>> 16;
    localparam signed [39:0] ILIM = 40'sd1572864;        // 24 codes
    wire signed [39:0] I_n = I + ((phi_q16 * KI_Q6) >>> 6);
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n)       begin I <= 40'sd0; code <= CODE_INIT; end
        else if (!en)     begin I <= 40'sd0; code <= CODE_INIT; end
        else if (!freeze) begin
            I    <= (I_n > ILIM) ? ILIM : ((I_n < -ILIM) ? -ILIM : I_n);
            code <= (rnd < 0) ? 4'd0 : ((rnd > 15) ? 4'd15 : rnd[3:0]);
        end
    end
endmodule

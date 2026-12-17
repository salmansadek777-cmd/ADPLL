`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: frequency command word register                         [blue]
//   FCW = f_out / f_ref, Q6.16 (f_ref = 100 MHz -> FCW 18.0 .. 34.0 for 1.8-3.4 GHz).
//   Captured when 'start' rises, held during the whole lock / tracking phase.
//==============================================================================
module fcw_reg (
    input  wire        ckref,
    input  wire        rst_n,
    input  wire        start,
    input  wire [21:0] fcw_in,
    output reg  [21:0] fcw
);
    reg start_d;
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin fcw <= 22'd0; start_d <= 1'b0; end
        else begin
            start_d <= start;
            if (start && !start_d) fcw <= fcw_in;
        end
    end
endmodule

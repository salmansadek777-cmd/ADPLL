`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Offset generator
// The DFF sampler makes the TDC output always positive, so a
// frequency-dependent offset derived from the counter value is required.
// Here: half a DCO period in TDC LSBs, from COUNT (DCO cycles per ref period):
//      offset_est = T_ref / (2 * COUNT * 3.5 ps) = 930.06 / COUNT
// It defines the [T/4, 3T/4] safe window and the saw-tooth unwrap threshold
// used by the phase-shifting stages, which set the final TDC zero reference.
//==============================================================================
module offset_generator #(parameter [10:0] TREF_OVER_2LSB = 11'd930)(
    input  wire       ckref,
    input  wire       rst_n,
    input  wire       start,
    input  wire [7:0] count,
    output wire [7:0] offset_est,
    output reg        valid
);
    wire [11:0] q;
    wire        dn, bz;
    reg         start_d;
    always @(posedge ckref or negedge rst_n)
        if (!rst_n) start_d <= 1'b0; else start_d <= start;
    seq_divider #(.NW(12), .DW(9)) u_div (
        .clk(ckref), .rst_n(rst_n), .start(start & ~start_d),
        .num({TREF_OVER_2LSB, 1'b0} + {4'b0, count}), .den({count, 1'b0}),
        .quo(q), .busy(bz), .done(dn));
    assign offset_est = (q > 12'd255) ? 8'd255 : q[7:0];
    always @(posedge ckref or negedge rst_n)
        if (!rst_n)      valid <= 1'b0;
        else if (!start) valid <= 1'b0;
        else if (dn)     valid <= 1'b1;
endmodule

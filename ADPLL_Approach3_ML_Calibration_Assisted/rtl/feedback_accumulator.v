`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: feedback divider / accumulator (variable phase)          [blue]
//   Counts every DCO rising edge (8-bit counter in the CKDCO domain, Gray coded
//   so that the reference-domain sample is never off by more than one count),
//   samples it on CKREF and unwraps it into a 16-bit integer phase NV (in DCO
//   cycles).  nv_now is the integer DCO phase at the most recent CKREF edge;
//   the fractional part comes from the TDC (phase/frequency detector).
//==============================================================================
module feedback_accumulator (
    input  wire        ckdco,
    input  wire        ckref,
    input  wire        rst_n,
    output wire [15:0] nv_now,      // integer DCO phase at the last CKREF edge (combinational)
    output reg  [15:0] nv_q         // registered copy
);
    reg  [7:0] bin, gray_q;
    wire [7:0] bin_n = bin + 8'd1;
    always @(posedge ckdco or negedge rst_n) begin
        if (!rst_n) begin bin <= 8'd0; gray_q <= 8'd0; end
        else begin bin <= bin_n; gray_q <= bin_n ^ (bin_n >> 1); end
    end

    // reference-domain sample (the TDC samples the same CKREF edge)
    reg [7:0] g_s, b_prev;
    reg [7:0] b_dec;
    integer i;
    always @* begin
        b_dec[7] = g_s[7];
        for (i = 6; i >= 0; i = i - 1) b_dec[i] = b_dec[i+1] ^ g_s[i];
    end
    wire [7:0] dn = b_dec - b_prev;            // DCO edges in the last reference period
    assign nv_now = nv_q + {8'd0, dn};
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin g_s <= 8'd0; b_prev <= 8'd0; nv_q <= 16'd0; end
        else begin
            g_s    <= gray_q;
            b_prev <= b_dec;
            nv_q   <= nv_now;
        end
    end
endmodule

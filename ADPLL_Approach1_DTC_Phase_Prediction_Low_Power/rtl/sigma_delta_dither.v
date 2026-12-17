`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Sigma-delta dither generator                [orange: low-power addition]
// The DTC has 8 integer bits (5.1 ps), the predicted delay has 8 more
// fractional bits.  Plain truncation, together with the DTC INL, repeats with
// the fractional pattern -> in-band fractional spurs (Yan et al. [8] Sec.II-B:
// the DTC INL is the dominant fractional-spur source).
// Here a 3rd-order MASH 1-1-1 modulator turns the 8 fractional bits into a
// dither sequence y in {-3 ... +4} (3 bits, 8 levels, cf. the 3-bit dither of
// [8]): the DTC code now visits 8 neighbouring codes, so the periodic INL
// pattern is broken up and the error is high-pass shaped (pushed out of the
// 100 kHz loop bandwidth, where the loop filters it).  Effective DTC
// resolution 5.1 ps / 2^8 (paper: 0.45 ps).
//      y = c1 + (c2 - c2[-1]) + (c3 - 2c3[-1] + c3[-2])
//      dtc_code = clamp(pred_int + y + OFFS, 0, 255), registered on CKDIV.
// OFFS = 4 codes (20 ps) is a fixed delay that keeps pred_int + y >= 0 for a
// residue near 0; without it the clamp at code 0 would cut the negative dither
// values off and the error would no longer be noise-shaped.  A constant delay
// is absorbed by the loop (it only shifts the lock point).
// With only 8 input bits and a periodic input (rational FCW fraction) a MASH
// falls into short limit cycles that show up as low-frequency (in-band) tones,
// so a 1-bit pseudo-random LSB dither from a 15-bit LFSR (x^15+x^14+1) is
// added at the input of the first stage (the "pseudo-random dither" of [8]).
// dither_en = 0 -> plain truncation (control experiment of metric 4).
//==============================================================================
module sigma_delta_dither #(parameter integer OFFS = 4) (
    input  wire        ckdiv,
    input  wire        rst_n,
    input  wire        dither_en,
    input  wire [15:0] pred_q8,
    output reg  [7:0]  dtc_code
);
    reg [7:0] acc1, acc2, acc3; reg c2_d, c3_d, c3_dd;
    reg [14:0] lfsr;
    wire [8:0] a1n = {1'b0, acc1} + {1'b0, pred_q8[7:0]} + {8'd0, lfsr[0]};
    wire [8:0] a2n = {1'b0, acc2} + {1'b0, a1n[7:0]};
    wire [8:0] a3n = {1'b0, acc3} + {1'b0, a2n[7:0]};
    wire signed [3:0] y = $signed({3'b0, a1n[8]})
                        + $signed({3'b0, a2n[8]}) - $signed({3'b0, c2_d})
                        + $signed({3'b0, a3n[8]}) - $signed({2'b0, c3_d, 1'b0}) + $signed({3'b0, c3_dd});
    wire signed [10:0] sum = $signed({3'b0, pred_q8[15:8]}) + (dither_en ? y : 4'sd0) + OFFS;
    always @(posedge ckdiv or negedge rst_n) begin
        if (!rst_n) begin lfsr <= 15'h1ACE; acc1 <= 0; acc2 <= 0; acc3 <= 0; c2_d <= 0; c3_d <= 0; c3_dd <= 0; dtc_code <= 8'd0; end
        else begin
            lfsr <= {lfsr[13:0], lfsr[14] ^ lfsr[13]};
            acc1 <= a1n[7:0]; acc2 <= a2n[7:0]; acc3 <= a3n[7:0];
            c2_d <= a2n[8]; c3_d <= a3n[8]; c3_dd <= c3_d;
            dtc_code <= (sum < 0) ? 8'd0 : ((sum > 255) ? 8'd255 : sum[7:0]);
        end
    end
endmodule

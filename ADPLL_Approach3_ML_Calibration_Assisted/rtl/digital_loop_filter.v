`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: digital loop filter (type-II proportional-integral)       [blue]
//   u      = PHE x G_T            (G_T = learned tracking-bank normalisation,
//                                  codes per cycle/ref-period; nominal 40000)
//   trk    = 2048 + u*2^-a + I ,  I <= I + u*2^-r
//   (a, r) = (3,7) (4,9) (5,11) (6,13) for gear 0..3, chosen by the RL
//   controller (all four are critically damped, zeta ~ 0.7, BW ~2 MHz .. 250 kHz).
//   The structure is the conventional ADPLL filter; the ML blocks only set
//   its gear, its gain normalisation, its pre-load and a hitless offset.
//     preload     : I <= preload_q8                (hand-over from acquisition)
//     comp_en     : I <= I + comp_q8               (re-centering by the recal engine)
//   trk = tracking-bank code 0..4095 (2.5 kHz/LSB nominal).
//==============================================================================
module digital_loop_filter (
    input  wire               ckref,
    input  wire               rst_n,
    input  wire               en,
    input  wire               preload,
    input  wire signed [31:0] preload_q8,
    input  wire               comp_en,
    input  wire signed [31:0] comp_q8,
    input  wire signed [31:0] phe,
    input  wire [17:0]        g_t,
    input  wire [1:0]         gear,
    output reg  [11:0]        trk,
    output wire signed [31:0] i_q8_dbg
);
    // u in tracking codes, Q8  :  phe(Q16 cycles) * G_T / 2^8
    wire signed [49:0] u_w  = phe * $signed({1'b0, g_t});
    wire signed [41:0] u_q8 = u_w >>> 8;
    reg  [3:0] a_sh, r_sh;
    always @* case (gear)
        2'd0: begin a_sh = 4'd3; r_sh = 4'd7;  end
        2'd1: begin a_sh = 4'd4; r_sh = 4'd9;  end
        2'd2: begin a_sh = 4'd5; r_sh = 4'd11; end
        default: begin a_sh = 4'd6; r_sh = 4'd13; end
    endcase
    reg  signed [41:0] I;                     // integrator, tracking codes Q8
    localparam signed [41:0] IMAX = 42'sd524288;    // +-2048 codes
    wire signed [41:0] I_n  = I + (u_q8 >>> r_sh);
    wire signed [41:0] I_s  = (I_n > IMAX) ? IMAX : ((I_n < -IMAX) ? -IMAX : I_n);
    wire signed [41:0] y_q8 = I_s + (u_q8 >>> a_sh);
    wire signed [41:0] c    = 42'sd2048 + ((y_q8 + 42'sd128) >>> 8);
    wire signed [41:0] I_c  = I + {{10{comp_q8[31]}}, comp_q8};
    wire signed [31:0] pc = (preload_q8 >>> 8) + 32'sd2048;
    assign i_q8_dbg = I[31:0];
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n)       begin I <= 42'sd0; trk <= 12'd2048; end
        else if (preload) begin
            I   <= {{10{preload_q8[31]}}, preload_q8};
            trk <= (pc < 0) ? 12'd0 : ((pc > 4095) ? 12'd4095 : pc[11:0]);
        end
        else if (!en)     begin I <= 42'sd0; trk <= 12'd2048; end
        else if (comp_en) begin I <= I_c; end
        else begin
            I   <= I_s;
            trk <= (c < 0) ? 12'd0 : ((c > 4095) ? 12'd4095 : c[11:0]);
        end
    end
endmodule

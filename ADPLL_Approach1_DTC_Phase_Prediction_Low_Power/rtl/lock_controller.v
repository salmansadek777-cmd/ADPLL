`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Multi-step lock control (Yan et al. [8]: "multi-step lock control
// + OTW coarse prediction" give < 20 us lock).  Order of the steps:
//   1 OTW    coarse OTW predictor sets the DCO coarse bank     -> otw_lock
//   2 FACQ   gear 0: frequency acquisition on the divider phase -> fll_lock
//            (TDC, DTC and prediction are still idle = no power)
//   3 ALIGN  divider restart so CKDIV lands next to FREF (8 cycles, DLF on hold)
//   4 GEAR1  TDC loop closed, medium bandwidth (~0.8 MHz), fast DTC-gain LMS
//   5 GEAR2  TDC loop, fine bandwidth (~400 kHz, cf. the paper's omega_f = 250 kHz)
//   6 TRACK  final 100 kHz tracking loop; lock flag from pll_lock_detector
//            (the DTC-gain LMS keeps its fast step until the lock flag is set)
// adpll_lock = TRACK and pll_lock.  Also counts FREF cycles from start to lock.
//==============================================================================
module lock_controller #(parameter integer ALIGN_CYC = 8, parameter integer G1_CYC = 96, parameter integer G2_CYC = 96,
                         parameter integer G_MAX = 255)(
    input  wire        ckref,
    input  wire        rst_n,
    input  wire        start,
    input  wire        otw_done,
    input  wire        fll_lock,
    input  wire        pll_lock,
    input  wire signed [4:0] tdc_q,      // TDC residual: gear steps are left only when it is small
    output reg  [2:0]  state,          // 0 idle 1 OTW 2 FACQ 3 ALIGN 4 GEAR1 5 GEAR2 6 TRACK
    output reg         restart_tgl,
    output wire        en_otw,
    output wire        en_facq,
    output wire        dlf_init,
    output wire        dlf_hold,
    output wire [1:0]  gear,
    output wire        tdc_en,
    output wire        lms_en,
    output wire        lms_fast,
    output wire        otw_lock,
    output wire        adpll_lock,
    output reg  [15:0] lock_cycles
);
    localparam S_IDLE = 3'd0, S_OTW = 3'd1, S_FACQ = 3'd2, S_ALIGN = 3'd3, S_G1 = 3'd4, S_G2 = 3'd5, S_TRK = 3'd6;
    reg [7:0] t;
    reg locked_once;
    // adaptive gear switching: a gear is left after its minimum time AND once
    // the TDC residual has been small (|e| <= 3 LSB) for 16 cycles in a row,
    // or at the latest after G_MAX cycles (so a gear can never hang)
    reg [4:0] calm;
    wire tdc_small = (tdc_q <= 5'sd3) && (tdc_q >= -5'sd3);
    always @(posedge ckref or negedge rst_n)
        if (!rst_n) calm <= 5'd0;
        else if (!tdc_small || (state != S_G1 && state != S_G2)) calm <= 5'd0;
        else if (calm != 5'd31) calm <= calm + 5'd1;
    wire settled = (calm >= 5'd16);
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin state <= S_IDLE; t <= 0; restart_tgl <= 1'b0; lock_cycles <= 0; locked_once <= 1'b0; end
        else if (!start) begin state <= S_IDLE; t <= 0; lock_cycles <= 0; locked_once <= 1'b0; end
        else begin
            if (!locked_once) begin
                if (adpll_lock) locked_once <= 1'b1; else lock_cycles <= lock_cycles + 16'd1;
            end
            case (state)
            S_IDLE:  begin state <= S_OTW; t <= 0; end
            S_OTW:   if (otw_done) begin state <= S_FACQ; t <= 0; end
            S_FACQ:  if (fll_lock) begin state <= S_ALIGN; t <= 0; restart_tgl <= ~restart_tgl; end
            S_ALIGN: begin t <= t + 1'b1; if (t == ALIGN_CYC-1) begin state <= S_G1; t <= 0; end end
            S_G1:    begin if (t != 8'hFF) t <= t + 1'b1;
                           if ((t >= G1_CYC-1 && settled) || t == G_MAX-1) begin state <= S_G2;  t <= 0; end end
            S_G2:    begin if (t != 8'hFF) t <= t + 1'b1;
                           if ((t >= G2_CYC-1 && settled) || t == G_MAX-1) begin state <= S_TRK; t <= 0; end end
            default: ;
            endcase
        end
    end
    assign en_otw     = (state != S_IDLE);
    assign otw_lock   = (state >= S_FACQ);
    assign en_facq    = (state == S_FACQ);
    assign dlf_init   = (state <= S_OTW);
    assign dlf_hold   = (state == S_ALIGN);
    // gear code for the loop filter: 0 FACQ, 1 medium, 3 fine, 2 track (100 kHz)
    assign gear       = (state == S_FACQ) ? 2'd0 : (state == S_TRK) ? 2'd2 : (state == S_G2) ? 2'd3 : 2'd1;
    assign tdc_en     = (state >= S_ALIGN);
    assign lms_en     = (state >= S_G1);
    assign lms_fast   = (state == S_G1) || (state == S_G2) || ((state == S_TRK) && !pll_lock);   // fast LMS until locked
    assign adpll_lock = (state == S_TRK) && pll_lock;
endmodule

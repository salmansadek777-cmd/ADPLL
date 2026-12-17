`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: lock sequencer                                           [blue]
//   step A RESET RELEASED : waiting for 'start'
//   step B ML PRESET      : DCO gain predictor sets the DCO code directly
//   step C FREQ CHECK     : model-based Newton steps on the measured frequency
//   step D PHASE ACQ      : loop closed (pre-loaded), RL controller sets the gear
//   step E FINE TRACK     : frequency locked, waiting for the phase lock detector
//   step F LOCKED         : adpll_lock = 1, background drift monitor running
//   (background, inside F: G RECAL = hitless re-centre by the recalibration engine)
//   A lost lock or an anomaly in F re-starts from B (warm model, fast relock).
//==============================================================================
module lock_sequencer (
    input  wire               ckref,
    input  wire               rst_n,
    input  wire               start,
    input  wire               first_restart,  // predictor's first measurement starts
    input  wire               acq_done,
    input  wire signed [31:0] phe,
    input  wire               phase_lock,
    input  wire               anomaly,
    output reg  [2:0]         state,          // 0..5 = A..F
    output reg                predict,
    output reg                handover,       // pre-load the loop filter + restart the PFD
    output wire               coarse_tuned,
    output wire               freq_locked,
    output wire               adpll_lock,
    output reg                lock_rise,
    output reg  [15:0]        lock_cycles,
    output reg  [15:0]        relock_cnt
);
    localparam A = 3'd0, B = 3'd1, C = 3'd2, D = 3'd3, E = 3'd4, F = 3'd5;
    wire [31:0] pa = phe[31] ? -phe : phe;
    reg  [3:0]  fcnt; reg locked_once; reg acq_seen;
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin
            state <= A; predict <= 0; handover <= 0; fcnt <= 0; lock_rise <= 0;
            lock_cycles <= 0; locked_once <= 0; relock_cnt <= 0; acq_seen <= 0;
        end else if (!start) begin
            state <= A; predict <= 0; handover <= 0; fcnt <= 0; lock_rise <= 0; lock_cycles <= 0; locked_once <= 0;
        end else begin
            predict <= 1'b0; handover <= 1'b0; lock_rise <= 1'b0;
            if (!locked_once) begin
                if (state == F) locked_once <= 1'b1; else lock_cycles <= lock_cycles + 16'd1;
            end
            case (state)
            A: begin state <= B; predict <= 1'b1; acq_seen <= 1'b0; end
            B: if (first_restart) state <= C;
            C: if (acq_done && !predict) begin state <= D; handover <= 1'b1; fcnt <= 0; end
            D: if (!handover) begin
                   if (pa < 32'd6554) begin fcnt <= fcnt + 1'b1; if (fcnt == 4'd3) state <= E; end
                   else fcnt <= 0;
               end
            E: if (phase_lock) begin state <= F; lock_rise <= 1'b1; end
            F: if (!phase_lock || anomaly) begin state <= B; predict <= 1'b1; relock_cnt <= relock_cnt + 1'b1; end
            default: state <= A;
            endcase
        end
    end
    assign coarse_tuned = (state >= D);
    assign freq_locked  = (state >= E);
    assign adpll_lock   = (state == F);
endmodule

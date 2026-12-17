`timescale 1ps/1fs
//==============================================================================
// ML BLOCK: reinforcement-learning loop-filter controller             [orange]
// Tabular Q-learning agent that chooses the gear (bandwidth) of the digital
// loop filter every 8 reference cycles (one decision epoch):
//   state  s = {error bucket (4), trend (2)}   (8 states)
//            bucket of mean|PHE| over the epoch: <0.01, <0.03, <0.1, >=0.1 cycle
//            trend = 1 when mean|PHE| fell compared with the previous epoch
//   action a = gear 0..3  (0 = widest, 2 MHz;  3 = narrowest, 250 kHz)
//            only a step of at most one gear per epoch is allowed
//   reward r = -mean|PHE|  (small phase error = fast settling AND low jitter)
//   update   Q(s',a') += [ r + Q(s,a_best)/2 - Q(s',a') ] / 32     (gamma = 1/2)
//   a new gear is taken only if its Q value beats the present one by HYST
// The Q-table is PRE-TRAINED offline (ml/train_models.py, same loop equations)
// and keeps learning on-chip while 'learn_en' = 1, only in the acquisition
// states (mean|PHE| >= 0.03 cycle).  In the small-error states the 8-cycle
// reward is dominated by TDC/DCO noise, so their values stay as trained offline
// with the full phase-noise model (they decide the gear used in lock).  Every action is a stable,
// critically damped gear, so the agent can never make the loop unstable; it
// only chooses how fast / how quiet the loop is for the present conditions.
// (sources: docs/REFERENCES.md)
//==============================================================================
module ml_rl_filter_controller #(
    parameter integer HYST = 8,
    parameter [511:0] Q_INIT = 512'hff6aff9cffceffffff6aff9cffceffffff54ff5bff72ff93ff03ff08ff40ff6bffaaffa1ffa3ffbfff98ff99ffb6ffcaffcfffd0ffd3ffd4ffcaffd6ffd6ffda   // 32 x 16-bit, index = s*4+a, trained by ml/train_models.py
)(
    input  wire               ckref,
    input  wire               rst_n,
    input  wire               ml_rst_n,
    input  wire               en,            // loop closed
    input  wire               learn_en,
    input  wire signed [31:0] phe,
    output reg  [1:0]         gear,
    output reg  [2:0]         state_dbg,
    output wire [3:0]         ops
);
    reg  signed [15:0] Q [0:31];
    wire [31:0] pa = phe[31] ? -phe : phe;
    wire [23:0] pa_c = (pa > 32'd1048575) ? 24'd1048575 : pa[23:0];
    reg  [26:0] acc;
    reg  [2:0]  t;
    reg  [23:0] m_prev;
    reg  [2:0]  s_prev; reg [1:0] a_prev; reg have_prev;
    wire [26:0] acc_n = acc + pa_c;
    wire [23:0] m     = acc_n[26:3];
    wire [1:0]  bkt   = (m < 24'd655) ? 2'd0 : (m < 24'd1966) ? 2'd1 : (m < 24'd6554) ? 2'd2 : 2'd3;
    wire        trend = (m < m_prev);
    wire [2:0]  s     = {bkt, trend};
    wire signed [15:0] r = (m > 24'd65535) ? -16'sd4096 : -$signed({1'b0, m[19:4]});
    // greedy choice among gear-1, gear, gear+1
    wire [1:0]  g_lo  = (gear == 2'd0) ? 2'd0 : gear - 2'd1;
    wire [1:0]  g_hi  = (gear == 2'd3) ? 2'd3 : gear + 2'd1;
    wire signed [15:0] q_lo = Q[{s, g_lo}], q_c = Q[{s, gear}], q_hi = Q[{s, g_hi}];
    // switch only when the other gear is clearly better (hysteresis HYST)
    wire signed [16:0] qc_h = q_c + HYST;
    wire [1:0]  a_best = (q_lo > qc_h && q_lo >= q_hi) ? g_lo : ((q_hi > qc_h) ? g_hi : gear);
    // max over all actions of the new state (for the TD target)
    wire signed [15:0] m01 = (Q[{s,2'd0}] > Q[{s,2'd1}]) ? Q[{s,2'd0}] : Q[{s,2'd1}];
    wire signed [15:0] m23 = (Q[{s,2'd2}] > Q[{s,2'd3}]) ? Q[{s,2'd2}] : Q[{s,2'd3}];
    wire signed [15:0] qmax = (m01 > m23) ? m01 : m23;
    wire signed [17:0] tgt  = r + (qmax >>> 1);
    wire signed [17:0] qold = Q[{s_prev, a_prev}];
    wire signed [17:0] qnew = qold + ((tgt - qold) >>> 5);       // on-chip learning rate 1/32
    integer k;
    always @(posedge ckref or negedge ml_rst_n) begin
        if (!ml_rst_n) begin
            for (k = 0; k < 32; k = k + 1) Q[k] <= Q_INIT[16*k +: 16];
        end else if (en && learn_en && t == 3'd7 && have_prev && s_prev[2:1] >= 2'd2) begin
            Q[{s_prev, a_prev}] <= (qnew > 18'sd32767) ? 16'sd32767 : ((qnew < -18'sd32768) ? -16'sd32768 : qnew[15:0]);
        end
    end
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin
            gear <= 2'd0; acc <= 0; t <= 0; m_prev <= 24'hFFFFFF; s_prev <= 0; a_prev <= 0; have_prev <= 0; state_dbg <= 0;
        end else if (!en) begin
            gear <= 2'd0; acc <= 0; t <= 0; m_prev <= 24'hFFFFFF; have_prev <= 0;
        end else begin
            t <= t + 1'b1;
            if (t == 3'd7) begin
                acc <= 0; m_prev <= m; state_dbg <= s;
                gear <= a_best; s_prev <= s; a_prev <= a_best; have_prev <= 1'b1;
            end else acc <= acc_n;
        end
    end
    assign ops = !en ? 4'd0 : ((t == 3'd7) ? 4'd8 : 4'd1);
endmodule

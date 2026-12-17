`timescale 1ps/1fs
//==============================================================================
// ML BLOCK: learned DCO gain predictor                                [orange]
// A small regression model of the DCO, trained OFFLINE on a characterisation
// sweep (ml/train_models.py) and refined ONLINE after every lock/recalibration:
//   c_pred = w0 + w1*xf + w2*xT + w3*xV + w4*xf*xT + w5*xf*xV      (Q4 codes)
//      xf = FCW - 25 (Q8),  xT = temperature - 27 degC,  xV = supply deviation
//   c_pred = DCO capacitor code (PVT bank + acquisition bank, in acquisition
//            LSBs of 1 MHz) that gives the wanted frequency at the present
//            temperature and supply.
// It also learns the DCO GAIN (ginv = 1/k, k = actual/nominal Hz per code)
// from every frequency step it makes, and from it the loop-filter
// normalisation G_T (tracking codes per cycle/ref period, nominal 40000).
//
// Model-based acquisition (replaces a binary/SAR search):
//   1 PRESET : c_eff = c_pred                       (one step, no search)
//   2 CHECK  : restart the PFD, wait 4 ref cycles, dy = PHE/4 = frequency
//              error (FCW units); Newton step n = dy*G_A (G_A = learned
//              acquisition codes per FCW unit); repeat until n = 0 (max 4)
//   3 HAND-OVER : residual dy -> loop-filter pre-load (dy*G_T codes)
// Online learning (NLMS, w0 and w1 = process offset and slope):
//   e = c_obs - c_pred ;  w0 += e/2 ;  w1 += e*xf/2^14
// Gain learning: k_meas from (step n, measured change of dy), bit-serial divider.
//==============================================================================
module ml_dco_gain_predictor #(
    // offline-trained weights (ml/train_models.py, least squares on the nominal DCO model)
    parameter integer W0 = 15926,  parameter integer W1 = 1600, parameter integer W2 = 1027,
    parameter integer W3 = -5130,  parameter integer W4 = 41,   parameter integer W5 = -205,
    parameter integer C_MAX = 2413
)(
    input  wire               ckref,
    input  wire               rst_n,        // functional reset
    input  wire               ml_rst_n,     // clears the learned state (power-on / new chip)
    input  wire               predict,      // pulse: start model-based acquisition
    input  wire               tdc_valid,
    input  wire [21:0]        fcw,
    input  wire signed [7:0]  temp_code,    // degC
    input  wire signed [7:0]  vdd_code,     // 0.25 % LSB
    input  wire signed [31:0] phe,
    input  wire               learn,        // pulse: training sample (c_obs_q4) is valid
    input  wire signed [17:0] c_obs_q4,
    input  wire               adj_en,       // recalibration engine moves the code
    input  wire signed [7:0]  adj_n,
    input  wire               learn_en,     // 1 = online learning enabled
    output reg  [11:0]        c_eff,
    output reg                restart,      // to the PFD
    output reg                code_chg,     // to the learned TDC model (fast step)
    output reg                acq_done,
    output reg  signed [31:0] preload_q8,
    output wire [17:0]        g_t,
    output wire [15:0]        ga_q8,
    output wire signed [17:0] c_pred_q4,
    output reg  [2:0]         iter,
    output reg  [12:0]        ginv_q12,
    output wire [3:0]         ops
);
    // ---------------- features
    wire signed [15:0] xf = $signed({2'b0, fcw[21:8]}) - 16'sd6400;
    wire signed [15:0] xT = temp_code - 8'sd27;
    wire signed [15:0] xV = vdd_code;
    reg  signed [23:0] w0, w1;                    // learned online
    wire signed [47:0] t1 = w1 * xf;
    wire signed [31:0] t2 = W2 * xT;
    wire signed [31:0] t3 = W3 * xV;
    wire signed [47:0] t4 = W4 * xf * xT;
    wire signed [47:0] t5 = W5 * xf * xV;
    wire signed [47:0] cp = w0 + (t1 >>> 8) + (t2 >>> 8) + (t3 >>> 8) + (t4 >>> 16) + (t5 >>> 16);
    assign c_pred_q4 = (cp > 48'sd131071) ? 18'sd131071 : ((cp < -48'sd131072) ? -18'sd131072 : cp[17:0]);

    // ---------------- learned gain -> normalisations
    wire [30:0] gt_w = 40000 * ginv_q12;
    assign g_t   = gt_w[29:12];
    wire [27:0] ga_w = 25600 * ginv_q12;
    assign ga_q8 = ga_w[27:12];

    // ---------------- acquisition engine
    localparam S_IDLE = 3'd0, S_WAIT = 3'd1, S_MEAS = 3'd2, S_EVAL = 3'd3, S_DONE = 3'd4;
    reg  [2:0] st;
    reg  [3:0] t;
    wire signed [31:0] dy   = phe >>> 2;                         // FCW error per ref cycle, Q16
    wire signed [49:0] nq   = dy * $signed({1'b0, ga_q8});       // Q24 codes
    wire signed [25:0] n_w  = (nq + 50'sd8388608) >>> 24;
    wire signed [49:0] pl   = dy * $signed({1'b0, g_t});         // Q16 codes
    wire signed [13:0] c_nx = $signed({2'b0, c_eff}) + $signed(n_w[12:0]);
    reg  signed [31:0] dy_prev; reg signed [12:0] n_prev; reg have_prev;
    // bit-serial divider for the gain estimate
    reg         div_go; reg [39:0] div_num; reg [25:0] div_den;
    wire [39:0] div_q; wire div_busy, div_done;
    seq_divider #(.NW(40), .DW(26)) u_div (.clk(ckref), .rst_n(ml_rst_n), .start(div_go), .num(div_num),
        .den(div_den), .quo(div_q), .busy(div_busy), .done(div_done));
    wire signed [31:0] ddy = dy_prev - dy;                        // measured change from step n_prev
    wire [31:0] ddy_a = ddy[31] ? -ddy : ddy;
    wire [12:0] np_a  = n_prev[12] ? -n_prev : n_prev;

    // online learning
    wire signed [31:0] e_l  = c_obs_q4 - c_pred_q4;
    wire signed [47:0] dw1  = e_l * xf;
    wire signed [13:0] cadj = $signed({2'b0, c_eff}) + adj_n;
    reg [1:0] mops;
    wire [13:0] ginv_avg = {1'b0, ginv_q12} + {1'b0, div_q[12:0]} + 14'd1;   // mean of old and new estimate

    always @(posedge ckref or negedge ml_rst_n) begin
        if (!ml_rst_n) begin
            w0 <= W0; w1 <= W1; ginv_q12 <= 13'd4096;
        end else begin
            if (learn && learn_en) begin
                w0 <= w0 + (e_l >>> 1);
                w1 <= w1 + (dw1 >>> 14);
            end
            if (div_done && learn_en) begin
                if (div_q > 40'd2867 && div_q < 40'd6144)
                    ginv_q12 <= ginv_avg[13:1];
            end
        end
    end

    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; t <= 0; c_eff <= 12'd1100; restart <= 1'b0; code_chg <= 1'b0; acq_done <= 1'b0;
            preload_q8 <= 32'sd0; iter <= 3'd0; dy_prev <= 32'sd0; n_prev <= 13'sd0; have_prev <= 1'b0;
            div_go <= 1'b0; div_num <= 40'd0; div_den <= 26'd0; mops <= 2'd0;
        end else begin
            restart <= 1'b0; code_chg <= 1'b0; div_go <= 1'b0; mops <= 2'd0;
            if (adj_en) begin
                c_eff <= (cadj < 0) ? 12'd0 : ((cadj > C_MAX) ? C_MAX : cadj[11:0]);
                code_chg <= 1'b1;
            end
            case (st)
            S_IDLE: ;
            S_WAIT: begin
                        t <= t + 1'b1;
                        if (t >= 4'd5 && tdc_valid) begin restart <= 1'b1; st <= S_MEAS; t <= 0; end
                    end
            S_MEAS: begin
                        t <= t + 1'b1;
                        if (t == 4'd4) st <= S_EVAL;        // PHE now holds 4 cycles of frequency error
                    end
            S_EVAL: begin
                        mops <= 2'd2;
                        // gain learning from the previous step (large steps only)
                        if (have_prev && np_a >= 13'd8 && !div_busy && ddy_a > 0 && (ddy[31] == n_prev[12])) begin
                            div_go  <= 1'b1;
                            div_num <= {np_a, 27'd0} << 1;          // |n| * 2^28
                            div_den <= ddy_a * 100;
                        end
                        if ((n_w > 1 || n_w < -1 || (n_w != 0 && iter < 3'd2)) && iter != 3'd4) begin
                            c_eff <= (c_nx < 0) ? 12'd0 : ((c_nx > C_MAX) ? C_MAX : c_nx[11:0]);
                            code_chg <= 1'b1; iter <= iter + 1'b1;
                            dy_prev <= dy; n_prev <= n_w[12:0]; have_prev <= 1'b1;
                            st <= S_WAIT; t <= 0;
                        end else begin
                            preload_q8 <= pl >>> 8;
                            acq_done <= 1'b1; st <= S_DONE;
                        end
                    end
            S_DONE: ;
            default: st <= S_IDLE;
            endcase
            if (predict) begin                       // (re)start: overrides the state above
                c_eff <= (c_pred_q4 < 0) ? 12'd0 :
                         ((((c_pred_q4 + 8) >>> 4) > C_MAX) ? C_MAX : ((c_pred_q4 + 8) >>> 4));
                code_chg <= 1'b1; acq_done <= 1'b0; iter <= 3'd0; have_prev <= 1'b0;
                st <= S_WAIT; t <= 0; mops <= 2'd3;
            end
        end
    end
    assign ops = {2'b0, mops} + ((learn && learn_en) ? 4'd4 : 4'd0);
endmodule

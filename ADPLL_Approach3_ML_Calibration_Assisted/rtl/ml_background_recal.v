`timescale 1ps/1fs
//==============================================================================
// ML BLOCK: background recalibration engine                           [orange]
// Computes new calibration parameters while the loop keeps running and
// commits them ONLY after validation:
//   PROPOSE  : n = round(tracking offset / 400)  acquisition-bank codes
//              (1 acquisition LSB = 400 tracking LSB by design: 1 MHz / 2.5 kHz)
//   APPLY    : acquisition bank += n  and, in the SAME reference cycle, loop
//              integrator -= 400*n tracking codes -> output frequency does not
//              jump (hitless), the tracking bank is back near mid-range
//   VALIDATE : 64 reference cycles: phase-error average < 0.1 cycle and the
//              tracking code inside +-1800 codes
//   COMMIT   : keep the new codes, new sensor baseline, send the observed
//              operating point to the DCO predictor as a training sample
//   ROLLBACK : otherwise restore the previous codes (same hitless move back)
// Also sends one training sample after every completed lock (lock_rise).
//==============================================================================
module ml_background_recal (
    input  wire               ckref,
    input  wire               rst_n,
    input  wire               en,              // locked and background layer enabled
    input  wire               lock_rise,       // first cycle of LOCKED
    input  wire               drift_req,
    input  wire signed [19:0] trk_avg_q4,
    input  wire [23:0]        e_avg,
    input  wire [11:0]        trk,
    input  wire [11:0]        c_eff,
    input  wire signed [7:0]  temp_code,
    input  wire signed [7:0]  vdd_code,
    output reg                adj_en,
    output reg  signed [7:0]  adj_n,
    output reg                comp_en,
    output reg  signed [31:0] comp_q8,
    output reg                learn,
    output reg  signed [17:0] c_obs_q4,
    output wire               busy,
    output reg  signed [7:0]  base_t,
    output reg  signed [7:0]  base_v,
    output reg  [15:0]        recal_cnt,
    output reg  [15:0]        rollback_cnt,
    output wire [3:0]         ops
);
    localparam S_IDLE = 2'd0, S_VAL = 2'd1, S_COOL = 2'd2;
    reg [1:0] st; reg [6:0] t; reg ok;
    wire signed [19:0] np  = (trk_avg_q4 + ((trk_avg_q4 < 0) ? -20'sd3200 : 20'sd3200)) / 20'sd6400;
    wire signed [7:0]  nc  = (np > 8) ? 8'sd8 : ((np < -8) ? -8'sd8 : np[7:0]);
    wire signed [12:0] tdv = $signed({1'b0, trk}) - 13'sd2048;
    // observed effective code in Q4 acquisition LSB: c_eff*16 + (trk-2048)*16/400
    wire signed [31:0] cobs = $signed({4'b0, c_eff, 4'd0}) + ((tdv * 32'sd41) >>> 10);
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; t <= 0; ok <= 0; adj_en <= 0; adj_n <= 0; comp_en <= 0; comp_q8 <= 0;
            learn <= 0; c_obs_q4 <= 0; base_t <= 8'sd27; base_v <= 0; recal_cnt <= 0; rollback_cnt <= 0;
        end else begin
            adj_en <= 1'b0; comp_en <= 1'b0; learn <= 1'b0;
            if (lock_rise) begin
                learn <= 1'b1; c_obs_q4 <= cobs[17:0]; base_t <= temp_code; base_v <= vdd_code;
            end
            if (!en) begin st <= S_IDLE; t <= 0; end
            else case (st)
            S_IDLE: if (drift_req && nc != 0) begin
                        adj_en <= 1'b1; adj_n <= nc;
                        comp_en <= 1'b1; comp_q8 <= -(nc * 32'sd102400);      // 400 codes x 256
                        st <= S_VAL; t <= 0; ok <= 1'b1;
                    end
            S_VAL:  begin
                        t <= t + 1'b1;
                        if (t > 7'd4 && (e_avg > 24'd6554 || tdv > 13'sd1800 || tdv < -13'sd1800)) ok <= 1'b0;
                        if (t == 7'd63) begin
                            if (ok) begin
                                recal_cnt <= recal_cnt + 1'b1;
                                learn <= 1'b1; c_obs_q4 <= cobs[17:0]; base_t <= temp_code; base_v <= vdd_code;
                            end else begin
                                rollback_cnt <= rollback_cnt + 1'b1;
                                adj_en <= 1'b1; adj_n <= -adj_n;
                                comp_en <= 1'b1; comp_q8 <= -comp_q8;
                            end
                            st <= S_COOL; t <= 0;
                        end
                    end
            S_COOL: begin t <= t + 1'b1; if (t == 7'd15) st <= S_IDLE; end
            default: st <= S_IDLE;
            endcase
        end
    end
    assign busy = (st != S_IDLE);
    assign ops  = (st == S_VAL) ? 4'd2 : ((adj_en | learn) ? 4'd4 : 4'd0);
endmodule

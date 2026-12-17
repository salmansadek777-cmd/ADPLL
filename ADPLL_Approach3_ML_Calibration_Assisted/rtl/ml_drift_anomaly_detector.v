`timescale 1ps/1fs
//==============================================================================
// ML BLOCK: drift / anomaly detector                                  [orange]
// Watches the running loop and the operating conditions:
//  * DRIFT   : the tracking-bank code is the loop's own measurement of how far
//              the DCO has moved since it was calibrated.  Its average (EWMA,
//              1/16) is compared with half of the tracking range (+-1024
//              codes = +-2.6 MHz).  Beyond it for 8 cycles -> drift_req: the
//              background recalibration engine re-centres the DCO before the
//              tracking bank runs out of range.
//  * CONDITIONS : temperature / supply change since the last calibration
//              (reported as sensor deltas; also the inputs of the DCO model).
//  * ANOMALY : a LEARNED baseline of the locked phase error (slow EWMA of
//              |PHE|, learned while locked) is kept; |PHE| average above
//              max(4 x baseline, 0.1 cycle) for 32 cycles, or a tracking code
//              stuck at a rail for 64 cycles = loss of lock / disturbance
//              -> anomaly (the sequencer re-acquires with the warm model).
//==============================================================================
module ml_drift_anomaly_detector (
    input  wire               ckref,
    input  wire               rst_n,
    input  wire               en,              // locked and background layer enabled
    input  wire               recal_busy,
    input  wire [11:0]        trk,
    input  wire signed [31:0] phe,
    input  wire signed [7:0]  temp_code,
    input  wire signed [7:0]  vdd_code,
    input  wire signed [7:0]  base_t,
    input  wire signed [7:0]  base_v,
    output reg  signed [19:0] trk_avg_q4,      // average tracking offset from mid, Q4 codes
    output reg  [23:0]        e_avg,           // EWMA |PHE| (Q16 cycles)
    output reg  [23:0]        e_base,          // learned locked baseline
    output reg                drift_req,
    output reg                anomaly,
    output wire signed [7:0]  d_temp,
    output wire signed [7:0]  d_vdd,
    output wire [3:0]         ops
);
    wire signed [19:0] dev  = {{8{1'b0}}, trk} - 20'sd2048;
    wire signed [19:0] tavn = trk_avg_q4 + (((dev <<< 4) - trk_avg_q4) >>> 4);
    wire [31:0] pa   = phe[31] ? -phe : phe;
    wire [23:0] pa_c = (pa > 32'd16777215) ? 24'hFFFFFF : pa[23:0];
    wire signed [25:0] eav_d = $signed({2'b0, pa_c}) - $signed({2'b0, e_avg});
    wire signed [25:0] eav_n = $signed({2'b0, e_avg}) + (eav_d >>> 4);
    wire signed [25:0] eb_n  = $signed({2'b0, e_base}) + (($signed({2'b0, e_avg}) - $signed({2'b0, e_base})) >>> 10);
    wire [23:0] thr  = ((e_base << 2) > 24'd6554) ? (e_base << 2) : 24'd6554;
    wire [19:0] tav_a = trk_avg_q4[19] ? -trk_avg_q4 : trk_avg_q4;
    reg  [3:0]  dcnt; reg [5:0] acnt; reg [6:0] rcnt; reg base_ok;
    assign d_temp = temp_code - base_t;
    assign d_vdd  = vdd_code - base_v;
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin
            trk_avg_q4 <= 0; e_avg <= 0; e_base <= 0; drift_req <= 0; anomaly <= 0;
            dcnt <= 0; acnt <= 0; rcnt <= 0; base_ok <= 0;
        end else if (!en) begin
            trk_avg_q4 <= 0; e_avg <= 0; drift_req <= 0; anomaly <= 0; dcnt <= 0; acnt <= 0; rcnt <= 0;
        end else begin
            trk_avg_q4 <= tavn;
            e_avg      <= eav_n[23:0];
            // learned baseline (only while nothing abnormal is seen)
            if (!base_ok) begin e_base <= e_avg; if (e_avg != 0) base_ok <= 1'b1; end
            else if (acnt == 0 && !recal_busy) e_base <= eb_n[23:0];
            // drift
            drift_req <= 1'b0;
            if (!recal_busy && tav_a > 20'd16384) begin
                dcnt <= dcnt + 1'b1;
                if (dcnt == 4'd7) begin drift_req <= 1'b1; dcnt <= 0; end
            end else dcnt <= 0;
            // anomaly
            anomaly <= 1'b0;
            if (e_avg > thr) begin acnt <= acnt + 1'b1; if (acnt == 6'd31) begin anomaly <= 1'b1; acnt <= 0; end end
            else acnt <= 0;
            if (trk == 12'd0 || trk == 12'd4095) begin rcnt <= rcnt + 1'b1; if (rcnt == 7'd63) begin anomaly <= 1'b1; rcnt <= 0; end end
            else rcnt <= 0;
        end
    end
    assign ops = en ? 4'd4 : 4'd0;
endmodule

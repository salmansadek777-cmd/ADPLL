`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Triple-stage phase shifting (fast-locking addition)   [orange]
// Runs after CAPLL lock and BEFORE the sub-sampling loop is closed, so the fine
// loop starts with ~zero frequency and phase error instead of pulling in from
// a random state:
//  Stage 1 (frequency): TDC drift over 16 ref cycles (saw-tooth unwrapped with
//          the offset-generator half period) -> DCO code correction, applied as
//          a feed-forward word (3 iterations).  If the SSPLL code would leave
//          [2,29], the CAPLL code is moved by one step (range extension).
//  Stage 2 (coarse phase, 180 deg): sampler polarity flip when any TDC sample
//          lies outside [T/4, 3T/4] (keeps >= T/4 margin to both wrap-arounds).
//  Stage 3 (fine phase): TDC zero reference = 16-sample average.
// The implementation of the three stages is our own.
//==============================================================================
module triple_stage_phase_shifter (
    input  wire        ckref,
    input  wire        rst_n,
    input  wire        en,
    input  wire        est_valid,
    input  wire [7:0]  offset_est,                 // ~T/2 in TDC LSB
    input  wire [21:0] fcw,
    input  wire [7:0]  tdc_raw,
    input  wire signed [15:0] resid_q8,
    output reg         pol_sel,
    output reg  [7:0]  ref_offset,
    output reg  signed [15:0] ff_q8,               // feed-forward word (codes, Q8)
    output reg  signed [2:0]  cap_trim,            // CAPLL range extension (+-3)
    output reg  [1:0]  stage,
    output reg         done
);
    localparam S_WAIT=4'd0, F_MEAS=4'd1, F_WAIT=4'd2, P_MEAS=4'd3, P_FLIPW=4'd4, P2_MEAS=4'd5, S_DONE=4'd6;
    reg [3:0]  st;
    reg [7:0]  cnt;
    reg [11:0] acc;
    reg [3:0]  outc;
    reg [1:0]  iter;
    reg [7:0]  prev;
    reg signed [15:0] dacc;

    wire [11:0] acc_n = acc + {4'b0, tdc_raw};
    wire [7:0]  lo    = {1'b0, offset_est[7:1]};
    wire [7:0]  hi    = offset_est + {1'b0, offset_est[7:1]};
    wire [7:0]  avg16 = acc_n[11:4];
    wire        out_win = (tdc_raw < lo) || (tdc_raw > hi);

    // unwrapped TDC difference
    wire signed [9:0] dd0 = $signed({2'b0, tdc_raw}) - $signed({2'b0, prev});
    wire signed [9:0] oe  = $signed({2'b0, offset_est});
    wire signed [9:0] dd  = (dd0 > oe) ? (dd0 - (oe <<< 1)) : ((dd0 < -oe) ? (dd0 + (oe <<< 1)) : dd0);
    wire signed [15:0] dacc_n = dacc + dd;
    // code correction (Q8) = dacc * FCW * 40 / 2^20   (3.5 ps LSB, 531 kHz/code, 16 cycles)
    wire signed [47:0] ffm = dacc_n * $signed({1'b0, fcw}) * 40;
    wire signed [47:0] ffs = ffm >>> 20;
    wire signed [47:0] ffc = (ffs > 48'sd4000) ? 48'sd4000 : ((ffs < -48'sd4000) ? -48'sd4000 : ffs);
    wire signed [15:0] ffc16 = ffc[15:0];
    wire signed [31:0] tot_new = 32'sd4096 + resid_q8 + ff_q8 + ffc16;
    localparam signed [15:0] STEP_Q8 = 16'sd3587;   // 7.44/0.531*256

    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_WAIT; cnt <= 0; acc <= 0; pol_sel <= 1'b0; ref_offset <= 8'd64; stage <= 0; done <= 1'b0;
            outc <= 0; iter <= 2'd0; prev <= 0; dacc <= 0; ff_q8 <= 0; cap_trim <= 0;
        end else if (!en) begin
            st <= S_WAIT; cnt <= 0; acc <= 0; pol_sel <= 1'b0; ref_offset <= 8'd64; stage <= 0; done <= 1'b0;
            outc <= 0; iter <= 2'd0; prev <= 0; dacc <= 0; ff_q8 <= 0; cap_trim <= 0;
        end else begin
            case (st)
            S_WAIT: begin
                cnt <= cnt + 8'd1; acc <= 0; dacc <= 0; prev <= tdc_raw;
                if (cnt >= 8'd14 && est_valid) begin st <= F_MEAS; cnt <= 0; stage <= 2'd1; end
            end
            F_MEAS: begin
                prev <= tdc_raw; dacc <= dacc_n; cnt <= cnt + 8'd1;
                if (cnt == 8'd15) begin
                    if (tot_new > 32'sd7424 && cap_trim < 3'sd3) begin
                        cap_trim <= cap_trim + 3'sd1; ff_q8 <= ff_q8 + ffc16 - STEP_Q8;
                    end else if (tot_new < 32'sd512 && cap_trim > -3'sd3) begin
                        cap_trim <= cap_trim - 3'sd1; ff_q8 <= ff_q8 + ffc16 + STEP_Q8;
                    end else ff_q8 <= ff_q8 + ffc16;
                    st <= F_WAIT; cnt <= 0;
                end
            end
            F_WAIT: begin
                cnt <= cnt + 8'd1; dacc <= 0; prev <= tdc_raw;
                if (cnt == 8'd9) begin
                    cnt <= 0;
                    if (iter != 2'd2) begin iter <= iter + 2'd1; st <= F_MEAS; end
                    else begin st <= P_MEAS; stage <= 2'd2; acc <= 0; end
                end
            end
            P_MEAS: begin
                acc <= acc_n; cnt <= cnt + 8'd1;
                if (out_win) outc <= outc + 4'd1;
                if (cnt == 8'd7) begin
                    cnt <= 0; acc <= 0; outc <= 0;
                    if (outc != 0 || out_win) begin pol_sel <= ~pol_sel; st <= P_FLIPW; end
                    else begin st <= P2_MEAS; stage <= 2'd3; end
                end
            end
            P_FLIPW: begin
                cnt <= cnt + 8'd1; acc <= 0;
                if (cnt == 8'd5) begin st <= P2_MEAS; cnt <= 0; stage <= 2'd3; end
            end
            P2_MEAS: begin
                acc <= acc_n; cnt <= cnt + 8'd1;
                if (cnt == 8'd15) begin ref_offset <= avg16; st <= S_DONE; done <= 1'b1; end
            end
            S_DONE: done <= 1'b1;
            default: st <= S_WAIT;
            endcase
        end
    end
endmodule

`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: DTC gain calibration
//  * feed-forward start value  G0 = T_ref /(FCW * LSB_dtc)  [DTC LSBs per DCO period]
//    computed by a sequential divider while AFC/CAPLL are still locking
//  * background sign-sign LMS correlating the TDC error with the DSM QE:
//        G <= G +/- MU   when sign(QE) == / != sign(e)
// Gain format: unsigned Q12.4
//==============================================================================
module dtc_gain_calibration #(
    parameter [39:0] NUM_RES0 = 40'd6206060606,     // Tref/1.1ps  *16*2^16
    parameter [39:0] NUM_RES1 = 40'd9102222222,     // Tref/0.75ps *16*2^16
    parameter [39:0] NUM_RES2 = 40'd18962962963,    // Tref/0.36ps *16*2^16
    parameter integer MU_Q4   = 4,                  // LMS step = 0.25 LSB of gain
    parameter integer QE_LAG  = 1                   // QE -> TDC pipeline alignment
)(
    input  wire              ckref,
    input  wire              rst_n,
    input  wire              init_start,
    input  wire [21:0]       fcw,
    input  wire [1:0]        dtc_res,
    input  wire              lms_en,
    input  wire signed [17:0] qe,
    input  wire signed [9:0]  err,
    output reg  [15:0]       gain_q4,
    output reg               init_done
);
    wire [39:0] num = (dtc_res == 2'd2) ? NUM_RES2 : ((dtc_res == 2'd1) ? NUM_RES1 : NUM_RES0);
    wire [39:0] q;
    wire dn, bz;
    reg  init_start_d;
    seq_divider #(.NW(40), .DW(22)) u_div (.clk(ckref), .rst_n(rst_n),
        .start(init_start && !init_start_d), .num(num), .den(fcw), .quo(q), .busy(bz), .done(dn));
    reg signed [17:0] qh0, qh1, qh2, qh3;
    wire signed [17:0] qsel = (QE_LAG == 0) ? qh0 : ((QE_LAG == 1) ? qh1 : ((QE_LAG == 2) ? qh2 : qh3));
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin
            qh0 <= 0; qh1 <= 0; qh2 <= 0; qh3 <= 0;
            gain_q4 <= 16'd0; init_done <= 1'b0; init_start_d <= 1'b0;
        end else begin
            init_start_d <= init_start;
            qh0 <= qe; qh1 <= qh0; qh2 <= qh1; qh3 <= qh2;
            if (!init_start) init_done <= 1'b0;
            if (dn) begin
                gain_q4   <= (q > 40'd60000) ? 16'd60000 : q[15:0];
                init_done <= 1'b1;
            end else if (lms_en && init_done) begin
                if (qsel != 0 && err != 0) begin
                    if ((qsel > 0) == (err > 0)) gain_q4 <= (gain_q4 > 16'd60000) ? gain_q4 : gain_q4 + MU_Q4;
                    else                         gain_q4 <= (gain_q4 < 16'd1024)  ? gain_q4 : gain_q4 - MU_Q4;
                end
            end
        end
    end
endmodule

`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Phase prediction logic                     [orange: low-power addition]
// Phase-prediction principle (Zhuang & Staszewski [9]; used with a DTC by Yan
// et al. [8]): in a fractional-N loop the divider edge does not coincide with
// the reference edge, but where it will land is KNOWN in advance from the FCW
// fraction.  This block predicts it, so the DTC can remove it and the TDC only
// has to measure the small residual (reduced-range TDC = the power saving).
//
// CKDIV domain (synchronous to the divider):
//   * fractional accumulator  a[j] = frac(a[j-1] + frac(FCW)),  carry c[j]
//     (= the reference-phase fraction PHR_F of [8])
//   * modulus for the divider n_mod = N_int + c        (fractional-N division)
//   * predicted lead of the divider edge after next, in DTC units:
//         pred = K * a      (K = Tdco / LSB_dtc = DTC codes per DCO period)
//     given as Q8.8 to the sigma-delta dither generator (pred_q8_next).
// FREF domain:
//   * K0 = Tref/(FCW*LSB_dtc) computed once at start (bit-serial divider)
//   * background DTC-gain estimation as in [8] Fig.8 (Zhuang & Staszewski [22]):
//     the gain error shows up as a sawtooth in the TDC output that is
//     correlated with PHR_F; here the increments are correlated (see below)
//         K <- K - mu * sgn(de) * sgn(da)             (sign-sign LMS)
//     mu = 1/4 code (fast, during gear 1) / 1/256 code (tracking).
//   * K is handed to the CKDIV domain with a toggle handshake (data held 4
//     FREF cycles, so the multi-bit transfer is always stable when sampled).
//==============================================================================
module phase_prediction_logic #(
    parameter [35:0] K0_NUM = 36'd8566797392    // (Tref/LSB_dtc)*16*65536 = 8169.93*2^20
)(
    input  wire              ckref,
    input  wire              ckdiv,
    input  wire              rst_n,
    input  wire              start,
    input  wire [22:0]       fcw,
    input  wire [6:0]        nint,
    input  wire [15:0]       frac,
    input  wire              div_restarted,
    input  wire signed [4:0] tdc_q,
    input  wire              lms_en,
    input  wire              lms_fast,
    output reg  [6:0]        n_mod,
    output wire [15:0]       pred_q8_next,    // Q8.8 DTC code for the next divider edge
    output reg  [7:0]        a_used,          // residue (Q0.8) of the edge the TDC just measured
    output reg  [15:0]       k_q4,            // DTC gain K, Q12.4 (FREF domain)
    output reg               k_valid
);
    //---------------------------------------------------- FREF domain: K0 and LMS
    reg  start_d;
    wire div_go = start & ~start_d;
    wire [35:0] quo; wire busy, done;
    seq_divider #(.NW(36), .DW(23)) u_k0 (.clk(ckref), .rst_n(rst_n), .start(div_go),
        .num(K0_NUM), .den(fcw), .quo(quo), .busy(busy), .done(done));

    // Gain error eps = K_true - K shows up in the TDC residual as e ~ -eps*a.
    // The residue a ramps slowly when frac(FCW) is small, so most of that
    // sawtooth is inside the loop bandwidth and is tracked out by the loop;
    // what is left is the step at each wrap of a.  The estimator therefore
    // correlates the CHANGE of the residual with the CHANGE of a (both are
    // free of the loop's slow correction and of the TDC mid-rise offset) and
    // only when a moved by at least 1/8 of a period (dead zone):
    //     K <- K - mu * sgn(e[n]-e[n-1]) * sgn(a[n]-a[n-1])
    reg  [7:0]        a_prev;
    reg  signed [4:0] e_prev;
    reg               v_prev;
    wire signed [8:0] da  = $signed({1'b0, a_used}) - $signed({1'b0, a_prev});
    wire signed [5:0] de  = $signed(tdc_q) - $signed(e_prev);
    wire       sat  = (tdc_q == 5'sd15) || (tdc_q == -5'sd16);
    wire       big  = (da >= 9'sd32) || (da <= -9'sd32);
    wire       s_de = de[5];
    wire       s_da = da[8];
    // K is accumulated with 8 extra fraction bits (Q12.12) so that the tracking
    // step can be small: a K that wanders by dK moves the DTC delay by dK*a,
    // which the loop cannot tell from reference phase noise (in-band).
    reg  [23:0] k_acc;
    wire [23:0] mu = lms_fast ? 24'd1024 : 24'd16;   // 1/4 code (gear 1), 1/256 code (track)
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin start_d <= 1'b0; k_q4 <= 16'd0; k_acc <= 24'd0; k_valid <= 1'b0;
                          a_prev <= 8'd0; e_prev <= 5'sd0; v_prev <= 1'b0; end
        else begin
            start_d <= start;
            a_prev  <= a_used; e_prev <= tdc_q; v_prev <= lms_en & ~sat;
            k_q4    <= k_acc[23:8];
            if (!start) begin k_acc <= 24'd0; k_valid <= 1'b0; end
            else if (done) begin k_acc <= {quo[15:0], 8'd0}; k_valid <= 1'b1; end
            else if (lms_en && k_valid && v_prev && !sat && big && (de != 6'sd0)
                     && (frac != 16'd0)) begin
                if (s_de == s_da) k_acc <= (k_acc > mu) ? k_acc - mu : 24'd0;
                else              k_acc <= (k_acc < 24'hFFFFFF - mu) ? k_acc + mu : 24'hFFFFFF;
            end
        end
    end

    // toggle handshake FREF -> CKDIV
    reg [1:0]  hs_cnt; reg k_tgl; reg [15:0] k_hold;
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin hs_cnt <= 2'd0; k_tgl <= 1'b0; k_hold <= 16'd0; end
        else begin
            hs_cnt <= hs_cnt + 2'd1;
            if (hs_cnt == 2'd0) begin k_hold <= k_q4; k_tgl <= ~k_tgl; end
        end
    end

    //---------------------------------------------------- CKDIV domain
    reg [2:0]  kt_sync; reg [15:0] k_div;
    reg [15:0] acc;
    reg [7:0]  a_dtc, a_dtc_d;
    wire [16:0] a_nxt = div_restarted ? 17'd0 : ({1'b0, acc} + {1'b0, frac});
    // Timing: the modulus written at divider edge j-1 is used for the period that
    // ends at edge j+1, so edge j is early by (frac + a[j-2])*Tdco.  The DTC code
    // registered at edge j-1 (applied at edge j) therefore uses the residue that
    // is in 'acc' BEFORE this update (a[j-2]); the constant frac*Tdco part is a
    // fixed offset that the loop removes.
    wire [31:0] prod  = k_div * acc;                  // Q12.4 * Q0.16 = Q12.20
    assign pred_q8_next = prod[27:12];               // Q8.8
    always @(posedge ckdiv or negedge rst_n) begin
        if (!rst_n) begin
            kt_sync <= 3'b0; k_div <= 16'd0; acc <= 16'd0; n_mod <= 7'd75;
            a_dtc <= 8'd0; a_dtc_d <= 8'd0;
        end else begin
            kt_sync <= {kt_sync[1:0], k_tgl};
            if (kt_sync[2] ^ kt_sync[1]) k_div <= k_hold;
            acc     <= a_nxt[15:0];
            n_mod   <= nint + {6'b0, a_nxt[16]};
            a_dtc   <= acc[15:8];
            a_dtc_d <= a_dtc;
        end
    end

    // residue of the edge just measured, captured half a FREF period after it
    always @(negedge ckref or negedge rst_n)
        if (!rst_n) a_used <= 8'd0; else a_used <= a_dtc_d;
endmodule

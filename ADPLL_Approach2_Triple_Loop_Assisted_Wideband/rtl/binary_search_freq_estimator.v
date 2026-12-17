`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Binary-search frequency estimator (SAR logic of Loop 1)  [orange]
// For each trial code the DCO cycles per reference period (cnt_diff) are summed
// over 2^M_LOG2 reference cycles and compared with FCW*2^M_LOG2 (+ half an AFC
// step so that the final code is the NEAREST one).  Bits are decided MSB->LSB,
// i.e. the frequency difference is halved every trial.
// Fast locking: the search starts as a WIN_BITS-bit window centred on the preset
// code.  A result on a window edge triggers the full 6-bit search (PVT-robust).
//==============================================================================
module binary_search_freq_estimator #(
    parameter M_LOG2   = 4,
    parameter SETTLE   = 5,
    parameter WIN_BITS = 4,
    parameter [15:0] HALF_STEP_Q16 = 16'd14187      // 0.5*K_afc/f_ref in Q16
)(
    input  wire        ckref,
    input  wire        rst_n,
    input  wire        en,
    input  wire [21:0] fcw,
    input  wire [7:0]  cnt_diff,
    input  wire [5:0]  preset,
    output reg  [5:0]  afc_code,
    output reg         done,
    output reg         full_search
);
    localparam S_IDLE = 3'd0, S_SETTLE = 3'd1, S_MEAS = 3'd2, S_DEC = 3'd3, S_DONE = 3'd4;
    reg [2:0]  st;
    reg [5:0]  base, x;
    reg [2:0]  bp;
    reg [7:0]  wcnt;
    reg [15:0] acc;

    wire [5:0]  base_calc  = (preset < 6'd8) ? 6'd0 : ((preset > 6'd56) ? 6'd48 : (preset - 6'd8));
    wire [31:0] meas_q16   = {acc, 16'b0};
    wire [31:0] target_q16 = ({10'b0, fcw} << M_LOG2) + ({16'b0, HALF_STEP_Q16} << M_LOG2);
    wire        too_fast   = (meas_q16 > target_q16);
    wire [5:0]  bitmask    = (6'd1 << bp);
    wire [5:0]  x_new      = too_fast ? x : (x | bitmask);
    wire [5:0]  top_x      = (6'd1 << WIN_BITS) - 6'd1;

    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n) begin
            st <= S_IDLE; base <= 0; x <= 0; bp <= 0; wcnt <= 0; acc <= 0;
            afc_code <= 6'd32; done <= 1'b0; full_search <= 1'b0;
        end else begin
            case (st)
            S_IDLE: begin
                done <= 1'b0; full_search <= 1'b0;
                if (en) begin
                    base <= base_calc; x <= 0; bp <= WIN_BITS-1;
                    afc_code <= base_calc + (6'd1 << (WIN_BITS-1));
                    wcnt <= 0; acc <= 0; st <= S_SETTLE;
                end else afc_code <= preset;
            end
            S_SETTLE: begin
                wcnt <= wcnt + 8'd1;
                if (wcnt == SETTLE-1) begin wcnt <= 0; acc <= 0; st <= S_MEAS; end
            end
            S_MEAS: begin
                acc  <= acc + {8'b0, cnt_diff};
                wcnt <= wcnt + 8'd1;
                if (wcnt == (8'd1 << M_LOG2) - 8'd1) st <= S_DEC;
            end
            S_DEC: begin
                if (bp == 0) begin
                    if (!full_search && ((x_new == 6'd0 && base != 6'd0) ||
                                         (x_new == top_x && (base + x_new) < 6'd63))) begin
                        full_search <= 1'b1; base <= 6'd0; x <= 6'd0; bp <= 3'd5;
                        afc_code <= 6'd32; wcnt <= 0; acc <= 0; st <= S_SETTLE;
                    end else begin
                        afc_code <= base + x_new; x <= x_new; done <= 1'b1; st <= S_DONE;
                    end
                end else begin
                    x <= x_new; bp <= bp - 3'd1;
                    afc_code <= base + (x_new | (6'd1 << (bp - 3'd1)));
                    wcnt <= 0; acc <= 0; st <= S_SETTLE;
                end
            end
            S_DONE: begin
                done <= 1'b1;
                if (!en) st <= S_IDLE;
            end
            default: st <= S_IDLE;
            endcase
        end
    end
endmodule

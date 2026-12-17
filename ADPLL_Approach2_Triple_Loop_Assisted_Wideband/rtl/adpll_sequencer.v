`timescale 1ps/1fs
//==============================================================================
// SUBSYSTEM: Loop-switching sequencer  AFC -> CAPLL -> SSPLL  (one after another)
// Also counts reference cycles from 'start' to final lock (hardware lock timer).
//==============================================================================
module adpll_sequencer (
    input  wire        ckref,
    input  wire        rst_n,
    input  wire        start,
    input  wire        afc_lock,
    input  wire        capll_lock,
    input  wire        sspll_lock,
    output wire        en_afc,
    output wire        en_capll,
    output wire        en_sspll,
    output wire        adpll_lock,
    output reg  [15:0] lock_cycles,
    output reg  [1:0]  phase          // 0 idle, 1 AFC, 2 CAPLL, 3 SSPLL
);
    assign en_afc     = start;
    assign en_capll   = start & afc_lock;
    assign en_sspll   = start & afc_lock & capll_lock;
    assign adpll_lock = en_sspll & sspll_lock;
    reg locked_once;
    always @(posedge ckref or negedge rst_n) begin
        if (!rst_n)      begin lock_cycles <= 0; locked_once <= 1'b0; phase <= 0; end
        else if (!start) begin lock_cycles <= 0; locked_once <= 1'b0; phase <= 0; end
        else begin
            phase <= !afc_lock ? 2'd1 : (!capll_lock ? 2'd2 : 2'd3);
            if (!locked_once) begin
                if (adpll_lock) locked_once <= 1'b1;
                else lock_cycles <= lock_cycles + 16'd1;
            end
        end
    end
endmodule

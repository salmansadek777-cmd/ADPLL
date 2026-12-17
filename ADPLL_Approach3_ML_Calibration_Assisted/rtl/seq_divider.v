`timescale 1ps/1fs
//==============================================================================
// seq_divider : restoring bit-serial divider (NW-bit numerator, DW-bit divisor).
// Used by the learned DCO gain predictor to turn a measured frequency step into a gain estimate.
//==============================================================================
module seq_divider #(parameter NW = 40, parameter DW = 22)(
    input  wire          clk,
    input  wire          rst_n,
    input  wire          start,
    input  wire [NW-1:0] num,
    input  wire [DW-1:0] den,
    output reg  [NW-1:0] quo,
    output reg           busy,
    output reg           done
);
    reg [NW-1:0] n_sh;
    reg [DW:0]   r;
    reg [DW-1:0] dd;
    reg [7:0]    cnt;
    wire [DW:0]  rn = {r[DW-1:0], n_sh[NW-1]};
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy <= 1'b0; done <= 1'b0; quo <= {NW{1'b0}};
            n_sh <= {NW{1'b0}}; r <= {(DW+1){1'b0}}; dd <= {DW{1'b0}}; cnt <= 8'd0;
        end else begin
            done <= 1'b0;
            if (start && !busy) begin
                busy <= 1'b1; n_sh <= num; r <= {(DW+1){1'b0}};
                dd <= (den == 0) ? {{(DW-1){1'b0}},1'b1} : den;
                cnt <= NW; quo <= {NW{1'b0}};
            end else if (busy) begin
                if (rn >= {1'b0, dd}) begin
                    r   <= rn - {1'b0, dd};
                    quo <= {quo[NW-2:0], 1'b1};
                end else begin
                    r   <= rn;
                    quo <= {quo[NW-2:0], 1'b0};
                end
                n_sh <= {n_sh[NW-2:0], 1'b0};
                cnt  <= cnt - 8'd1;
                if (cnt == 8'd1) begin busy <= 1'b0; done <= 1'b1; end
            end
        end
    end
endmodule

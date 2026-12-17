`timescale 1ps/1fs
//==============================================================================
// SIMULATION MODEL: on-chip temperature sensor and supply monitor
//   (the "operating conditions" inputs of the drift detector and predictor)
//   temp_code = round(temp_c)          1 degC LSB, +-0.5 LSB random error
//   vdd_code  = round(vdd_pct / 0.25)  0.25 % LSB
//   one conversion every 1 us.
// Knobs: temp_c, vdd_pct (set by the testbench, together with the DCO drift).
//==============================================================================
module pvt_sensor_model (
    input  wire              ckref,
    output reg signed [7:0]  temp_code,
    output reg signed [7:0]  vdd_code
);
    real temp_c  = 27.0;
    real vdd_pct = 0.0;
    integer n = 0, seed = 99;
    real e;
    initial begin temp_code = 8'sd27; vdd_code = 8'sd0; end
    always @(posedge ckref) begin
        n = n + 1;
        if (n >= 100) begin
            n = 0;
            e = (($random(seed) & 32'hffff) / 65536.0) - 0.5;
            temp_code <= #1 $rtoi($floor(temp_c + e + 0.5));
            vdd_code  <= #1 $rtoi($floor(vdd_pct / 0.25 + 0.5));
        end
    end
endmodule

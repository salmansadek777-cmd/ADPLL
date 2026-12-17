`timescale 1ps/1fs
//==============================================================================
// TB LOCK WAVEFORM : one lock to 3.5 GHz, for a clean waveform that shows the
// lock sequence step by step (scripts/wave_lock.tcl adds only these signals):
//   rst_n, start          inputs that start the sequence
//   step, step_name       current step of the lock sequence (1..10, letters A..J)
//                         (step 7 "G PS2 FLIP 180" only appears when the sampler
//                          polarity has to be flipped; otherwise it is skipped)
//   coarse_tuned          loop 1 done: AFC has chosen the coarse band   (afc_lock)
//   freq_locked           loop 2 done: CAPLL has locked the frequency   (capll_lock)
//   phase_locked          loop 3 done: SSPLL phase error stays small    (sspll_lock)
//   adpll_locked          final lock flag                               (adpll_lock)
//   f_err_khz             DCO frequency (16-cycle average) minus the set frequency,
//                         0 before start (show as Analog)
//   phase_err_ps          phase error measured by the TDC (1 LSB = 3.5 ps), 0 until
//                         the SSPLL is switched on in step 5 (show as Analog)
// At the end the event order is printed and written to lock_events.txt
// (wave_lock.tcl places a wave marker at each event).
//   plusarg: +FGHZ_X1000=<MHz>  e.g. +FGHZ_X1000=3500 (default 3500)
//==============================================================================
module tb_lock_waveform;
    adpll_bench b();

    // ---------------- the ONLY signals in this scope = the rows of the waveform
    wire        rst_n        = b.rst_n;
    wire        start        = b.start;
    wire [8*18:1] step_name  = b.mark;
    wire [3:0]  step = (b.mark == "- RESET")           ? 4'd0  :
                       (b.mark == "A RESET RELEASED")  ? 4'd1  :
                       (b.mark == "B AFC SEARCH")      ? 4'd2  :
                       (b.mark == "C CAPLL")           ? 4'd3  :
                       (b.mark == "D CAPLL LOCKED")    ? 4'd4  :
                       (b.mark == "E PS1 FREQUENCY")   ? 4'd5  :
                       (b.mark == "F PS2 CHECK")       ? 4'd6  :
                       (b.mark == "G PS2 FLIP 180")    ? 4'd7  :
                       (b.mark == "H PS3 ZERO POINT")  ? 4'd8  :
                       (b.mark == "I LOOP CLOSED")     ? 4'd9  : 4'd10;
    wire        coarse_tuned = b.afc_lock;
    wire        freq_locked  = b.capll_lock;
    wire        phase_locked = b.sspll_lock;
    wire        adpll_locked = b.adpll_lock;
    reg  signed [31:0] f_err_khz    = 32'sd0;
    reg  signed [15:0] phase_err_ps = 16'sd0;
    always @(posedge b.ckref) begin
        f_err_khz    <= (b.start && b.f_out_ghz > 0.0) ? $rtoi(b.f_err_mhz * 1.0e3) : 32'sd0;
        phase_err_ps <= (step >= 4'd5) ? $rtoi(b.dut.u_core.tdc_err * 3.5) : 16'sd0;   // TDC LSB = 3.5 ps
    end

    // ---------------- helpers live in their own scope (not shown by default)
    lock_event_log u_log (.step(step), .step_name(step_name), .coarse_tuned(coarse_tuned),
                          .freq_locked(freq_locked), .phase_locked(phase_locked), .adpll_locked(adpll_locked));

    initial begin : run
        integer lk, af, fmhz; real tl, ts, fe;
        if (!$value$plusargs("FGHZ_X1000=%d", fmhz)) fmhz = 3500;
        b.run_lock(fmhz * 1.0e6, 30.0, 1000, lk, tl, ts, fe, af);
        b.dline;
        $display(" LOCK WAVEFORM RUN : %0.3f GHz", fmhz / 1000.0);
        b.hline;
        u_log.report;
        b.hline;
        $display("  locked = %0d   lock flag %0.3f us after start   phase settled %0.3f us after start", lk, tl, ts);
        $display("  frequency error after lock = %0.4f ppm  (DCO %0.6f GHz)", fe, b.f_ideal_ghz * (1.0 + fe * 1.0e-6));
        $display("  final codes: AFC %0d, CAPLL %0d, SSPLL %0d, DTC gain %0.2f",
                 b.dut.u_core.afc_dctrl, b.dut.u_core.capll_dctrl, b.dut.u_core.sspll_code, b.dut.u_core.dtc_gain / 16.0);
        $display("  event times are absolute simulation times; marker file: lock_events.txt");
        b.dline;
        $finish;
    end
endmodule

// event log: time of every step change and flag rise -> console table + lock_events.txt
module lock_event_log (
    input wire [3:0] step, input wire [8*18:1] step_name,
    input wire coarse_tuned, input wire freq_locked, input wire phase_locked, input wire adpll_locked
);
    real    ev_t [0:31];
    reg [8*26:1] ev_s [0:31];
    integer ev_n = 0, k, fd;
    reg [3:0] step_logged = 4'd0;
    task log_ev; input [8*26:1] s; begin
        if (ev_n < 32) begin ev_t[ev_n] = $realtime; ev_s[ev_n] = s; ev_n = ev_n + 1; end
    end endtask
    always @(step) #0 if (step != 0 && step != step_logged) begin step_logged = step; log_ev(step_name); end
    always @(posedge coarse_tuned)   if ($realtime > 0) log_ev("coarse_tuned = 1");
    always @(posedge freq_locked)    if ($realtime > 0) log_ev("freq_locked = 1");
    always @(posedge phase_locked)   if ($realtime > 0) log_ev("phase_locked = 1");
    always @(posedge adpll_locked)   if ($realtime > 0) log_ev("adpll_locked = 1");
    task report; begin
        $display("  #   time (us)   event");
        for (k = 0; k < ev_n; k = k + 1) $display("  %2d  %9.3f   %0s", k + 1, ev_t[k] / 1.0e6, ev_s[k]);
        fd = $fopen("lock_events.txt", "w");
        for (k = 0; k < ev_n; k = k + 1) $fdisplay(fd, "%0.0f %0s", ev_t[k] / 1.0e3, ev_s[k]);
        $fclose(fd);
    end endtask
endmodule

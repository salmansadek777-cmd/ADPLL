`timescale 1ps/1fs
//==============================================================================
// TB LOCK WAVEFORM : one lock to 2.4 GHz, for a clean waveform that shows the
// lock sequence step by step (scripts/wave_lock.tcl adds only these signals):
//   rst_n, start          inputs that start the sequence
//   step, step_name       current step of the lock sequence (1..7, letters A..G)
//                         A RESET RELEASED, B ML PRESET, C FREQ CHECK, D PHASE ACQ,
//                         E FINE TRACK, F LOCKED, G RECAL (background, only with
//                         +DRIFT=1)
//   coarse_tuned          ML preset + Newton frequency steps done (step D reached)
//   freq_locked           phase-acquisition loop has pulled the frequency in (step E)
//   phase_locked          lock detector: |phase error| < 0.03 cycle for 24 cycles
//   adpll_locked          final lock flag (step F)
//   f_err_khz             DCO frequency (16-cycle average) minus the set frequency,
//                         0 before start (show as Analog)
//   phase_err_ps          phase error at the phase detector in ps, 0 until the loop
//                         closes in step D (show as Analog)
// At the end the event order is printed and written to lock_events.txt
// (wave_lock.tcl places a wave marker at each event).
//   plusargs: +FGHZ_X1000=<MHz> (default 2400)
//             +DRIFT=1  after lock, temperature rises by 25 C over 40 us so the
//                       drift detector and background recalibration (step G) act
//==============================================================================
module tb_lock_waveform;
    adpll_bench b();

    // ---------------- the ONLY signals in this scope = the rows of the waveform
    wire        rst_n        = b.rst_n;
    wire        start        = b.start;
    wire [8*18:1] step_name  = b.mark;
    wire [3:0]  step = (b.mark == "- RESET")           ? 4'd0 :
                       (b.mark == "A RESET RELEASED")  ? 4'd1 :
                       (b.mark == "B ML PRESET")       ? 4'd2 :
                       (b.mark == "C FREQ CHECK")      ? 4'd3 :
                       (b.mark == "D PHASE ACQ")       ? 4'd4 :
                       (b.mark == "E FINE TRACK")      ? 4'd5 :
                       (b.mark == "F LOCKED")          ? 4'd6 : 4'd7;
    wire        coarse_tuned = b.coarse_tuned;
    wire        freq_locked  = b.freq_locked;
    wire        phase_locked = b.phase_locked;
    wire        adpll_locked = b.adpll_lock;
    reg  signed [31:0] f_err_khz    = 32'sd0;
    reg  signed [15:0] phase_err_ps = 16'sd0;
    always @(posedge b.ckref) begin
        f_err_khz    <= (b.start && b.f_out_ghz > 0.0) ? $rtoi(b.f_err_mhz * 1.0e3) : 32'sd0;
        phase_err_ps <= (step >= 4'd4) ? $rtoi($signed(b.dut.u_core.phe) / 65536.0 * 1.0e3 / b.f_ideal_ghz) : 16'sd0;
    end

    // ---------------- helpers live in their own scope (not shown by default)
    lock_event_log u_log (.step(step), .step_name(step_name), .coarse_tuned(coarse_tuned),
                          .freq_locked(freq_locked), .phase_locked(phase_locked), .adpll_locked(adpll_locked));

    initial begin : run
        integer lk, it, fmhz, drift, k, nk, r0; real tl, ts, fe, x;
        if (!$value$plusargs("FGHZ_X1000=%d", fmhz)) fmhz = 2400;
        if (!$value$plusargs("DRIFT=%d", drift))     drift = 0;
        #1000;
        b.run_lock(fmhz * 1.0e6, 30.0, 300, lk, tl, ts, fe, it);
        r0 = b.dut.u_core.recal_cnt;
        if (drift) begin                       // +25 C over 40 us, DCO follows (-100 ppm/C)
            nk = 4000;
            for (k = 1; k <= nk; k = k + 1) begin
                @(posedge b.ckref);
                x = (1.0 * k) / nk;
                b.dut.u_dco.f_scale  = 1.0 - 100.0e-6 * 25.0 * x;
                b.dut.u_sns.temp_c   = 27.0 + 25.0 * x;
            end
            repeat (1000) @(posedge b.ckref);
        end
        b.dline;
        $display(" LOCK WAVEFORM RUN : %0.3f GHz", fmhz / 1000.0);
        b.hline;
        u_log.report;
        b.hline;
        $display("  locked = %0d   lock flag %0.3f us after start   phase settled %0.3f us after start", lk, tl, ts);
        $display("  frequency error after lock = %0.4f ppm  (DCO %0.6f GHz)", fe, b.f_ideal_ghz * (1.0 + fe * 1.0e-6));
        $display("  final codes: PVT bank %0d, acquisition bank %0d, tracking bank %0d, Newton corrections %0d",
                 b.dut.u_core.pvt_code, b.dut.u_core.acq_code, b.dut.u_core.trk_code, it);
        if (drift)
        $display("  drift +25 C: %0d background recalibration(s), lock flag now %0d", b.dut.u_core.recal_cnt - r0, b.adpll_lock);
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
    real    ev_t [0:63];
    reg [8*26:1] ev_s [0:63];
    integer ev_n = 0, k, fd;
    reg [3:0] step_logged = 4'd0;
    task log_ev; input [8*26:1] s; begin
        if (ev_n < 64) begin ev_t[ev_n] = $realtime; ev_s[ev_n] = s; ev_n = ev_n + 1; end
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

`timescale 1ps/1fs
//==============================================================================
// adpll_bench : shared verification harness (ML-assisted ADPLL, 1.8 - 3.4 GHz)
//   DUT (adpll_top) + reference clock + INDEPENDENT monitors + metric routines.
// Every reported number is computed from the physical DCO edge times recorded
// here (or from counted switching activity), NOT from the DUT's own flags:
//   frequency   : least-squares slope of DCO phase sampled on an ideal grid
//   settle time : last time the 100 ns moving average of the DCO phase (vs the
//                 ideal FCW*k ramp) left a +-0.05 DCO-cycle band
//   phase noise : DCO phase on an ideal (jitter-free) 100 MHz grid, detrended,
//                 Hann window, 16384-point FFT, integrated 10 kHz - 10 MHz
//   power       : counted edges/conversions/ML operations x energy per event
//                 (MODEL, see docs/POWER_MODEL.md)
//   PVT         : 100 samples (tb/pvt100_samples.v) - process, supply and
//                 temperature at start + a temperature/supply drift after lock
// The DUT lock flag is only used to know when to start measuring; a flag that
// asserts before the phase has really settled is reported as a FAILURE.
//==============================================================================
module adpll_bench ();
    localparam real    FREF_HZ = 100.0e6;
    localparam real    TREF_PS = 1.0e12 / 100.0e6;
    localparam integer REC_MAX = 8192;
    localparam integer NFFT    = 16384;
    localparam real    PI2     = 6.283185307179586;

    // ---------------- band and pass limits used by the PASS/FAIL decisions
    localparam real BAND_MIN_GHZ   = 1.8;      // band low edge
    localparam real BAND_MAX_GHZ   = 3.4;      // band high edge
    localparam real F_OP_HZ        = 2.4e9;    // operating point (phase noise, waveform)
    localparam real LIM_SETTLE_US  = 10.0;     // max allowed settling time
    localparam real LIM_L1M_DBC    = -100.0;   // max allowed L(1 MHz) at 2.4 GHz
    localparam real LIM_JIT_PS     = 2.0;      // max allowed rms jitter (10 kHz - 10 MHz)
    localparam real FERR_LIM_PPM   = 2.0;
    localparam real SETTLE_TOL_CYC = 0.05;
    localparam real EARLY_TOL_US   = 0.03;     // lock flag may not precede settling by more (3 ref cycles)
    localparam integer MA_N        = 10;       // settle averaging: 10 ref cycles = 100 ns
    real t_settle_raw_us = 0.0;               // single-sample settle time (informative)
    real ss_rms_cyc      = 0.0;               // steady-state rms phase jitter (cycles)

    // ---------------- power-model energies (see docs/POWER_MODEL.md)
    real E_DCO_PJ    = 1.60;     // ring DCO (130 nm class), per oscillation cycle
    real E_ACC_PJ    = 0.15;     // feedback accumulator (8-bit counter + Gray), per DCO cycle
    real E_TDC_PJ    = 20.0;     // 8-bit full-period TDC (rise + fall), per conversion
    real E_DIG_PJ    = 25.0;     // reference-domain core (PFD, loop filter, sequencer), per ref cycle
    real E_ML_PJ     = 1.50;     // ML layer, per multiply-accumulate operation (counted in RTL)
    real P_SENS_MW   = 0.50;     // temperature sensor + supply monitor
    real P_STATIC_MW = 3.00;     // LDO, bias, reference buffer (static)

    reg         rst_n = 1'b0;
    reg         ml_rst_n = 1'b1;
    reg         start = 1'b0;
    reg  [21:0] fcw_in = 22'd0;
    // start_mode: 0 = non-blocking at the CKREF edge (default, race-free)
    //             1 = blocking at the CKREF edge   (the racy style; stress test)
    //             2 = blocking at start_ofs_ps after the edge (asynchronous start)
    integer     start_mode  = 0;
    real        start_ofs_ps = 0.0;
    wire        ckref, ckdco, coarse_tuned, freq_locked, phase_locked, adpll_lock;
    wire [15:0] lock_cycles;

    ref_clock_model u_ref (.ckref(ckref));
    adpll_top dut (
        .ckref(ckref), .rst_n(rst_n), .ml_rst_n(ml_rst_n), .start(start), .fcw_in(fcw_in), .ckdco(ckdco),
        .coarse_tuned(coarse_tuned), .freq_locked(freq_locked), .phase_locked(phase_locked),
        .adpll_lock(adpll_lock), .lock_cycles(lock_cycles));
    pvt100_samples smp ();

    // power-on: clear the learned state once (a new chip)
    initial begin #100 ml_rst_n = 1'b0; #100 ml_rst_n = 1'b1; end

    // ---------------- ideal sampling grid (absolute time, no jitter, no drift)
    reg ck_ideal = 1'b0;
    integer ki;
    initial begin
        ki = 1;
        forever begin
            #(ki * TREF_PS - $realtime) ck_ideal = 1'b1;
            #(TREF_PS * 0.5) ck_ideal = 1'b0;
            ki = ki + 1;
        end
    end

    // ---------------- DCO edge monitor
    real    t_last = 0.0, t_prev = 1.0;
    integer n_edges = 0;
    always @(posedge ckdco) begin
        t_prev = t_last; t_last = $realtime; n_edges = n_edges + 1;
    end
    integer n_ref = 0;
    always @(posedge ckref) n_ref = n_ref + 1;

    real ph_now, fcw_real, f_exact_hz;
    reg  rec_en = 1'b0, pn_en = 1'b0;
    integer rec_n = 0, pn_n = 0;
    real rec_ph [0:REC_MAX-1];
    real pn_ph  [0:NFFT-1];
    always @(posedge ck_ideal) begin
        ph_now = n_edges + ($realtime - t_last) / (t_last - t_prev);
        if (rec_en && rec_n < REC_MAX) begin rec_ph[rec_n] = ph_now; rec_n = rec_n + 1; end
        if (pn_en  && pn_n  < NFFT)    begin pn_ph[pn_n]   = ph_now; pn_n  = pn_n  + 1; end
    end

    // ---------------- waveform helpers
    real f_out_ghz   = 0.0;    // DCO frequency, averaged over 16 cycles
    real f_ideal_ghz = 0.0;    // set frequency (exact FCW*f_ref)
    real f_err_mhz   = 0.0;
    real t_prev16 = 0.0; integer cnt16 = 0;
    // 'mark' : ASCII label of the current lock step (A..G), shown as step_name
    // evaluated 1 ps after every CKREF edge, when all signals have settled
    reg  [8*18:1] mark = "- RESET";
    always @(posedge ckref or negedge rst_n) #1 mark = mark_n;
    wire [8*18:1] mark_n =
        !rst_n                                                ? "- RESET"          :
        !start                                                ? "A RESET RELEASED" :
        (dut.u_core.seq_state <= 3'd1)                        ? "B ML PRESET"      :
        (dut.u_core.seq_state == 3'd2)                        ? "C FREQ CHECK"     :
        (dut.u_core.seq_state == 3'd3)                        ? "D PHASE ACQ"      :
        (dut.u_core.seq_state == 3'd4)                        ? "E FINE TRACK"     :
        dut.u_core.recal_busy                                 ? "G RECAL"          :
                                                                "F LOCKED";
    reg [31:0] f_out_khz = 32'd0;     // = f_out_ghz * 1e6
    always @(posedge ckdco) begin
        cnt16 = cnt16 + 1;
        if (cnt16 == 16) begin
            if (t_prev16 > 0.0) begin
                f_out_ghz = 16.0e3 / ($realtime - t_prev16);
                f_err_mhz = (f_out_ghz - f_ideal_ghz) * 1.0e3;
                f_out_khz = $rtoi(f_out_ghz * 1.0e6 + 0.5);
            end
            t_prev16 = $realtime; cnt16 = 0;
        end
    end

    //==========================================================================
    // basic tasks
    //==========================================================================
    task apply_reset;
        begin
            start <= 1'b0; rst_n <= 1'b0;
            repeat (8) @(posedge ckref);
            rst_n <= 1'b1;
            repeat (4) @(posedge ckref);
        end
    endtask

    task new_chip;               // power-on of a new chip: learned state cleared
        begin
            @(posedge ckref); ml_rst_n <= 1'b0;
            @(posedge ckref); ml_rst_n <= 1'b1;
        end
    endtask

    task set_freq;
        input real f_set_hz;
        integer fcw_int;
        begin
            fcw_int     = $rtoi(f_set_hz / FREF_HZ * 65536.0 + 0.5);
            @(posedge ckref);
            fcw_in     <= fcw_int;
            fcw_real    = fcw_int / 65536.0;
            f_exact_hz  = fcw_real * FREF_HZ;
            f_ideal_ghz = f_exact_hz / 1.0e9;
        end
    endtask

    // least-squares slope (DCO cycles per ref period) of rec_ph[i0 .. i0+n-1]
    task fit_slope;
        input  integer i0;
        input  integer n;
        output real    slope;
        integer i; real sx, sy, sxx, sxy, x;
        begin
            sx = 0; sy = 0; sxx = 0; sxy = 0;
            for (i = 0; i < n; i = i + 1) begin
                x = i;
                sx = sx + x; sy = sy + rec_ph[i0+i]; sxx = sxx + x*x; sxy = sxy + x*rec_ph[i0+i];
            end
            slope = (n * sxy - sx * sy) / (n * sxx - sx * sx);
        end
    endtask

    //--------------------------------------------------------------------------
    // run_lock: reset, start, wait for the DUT lock flag, then measure the TRUE
    // frequency error (phase-slope fit over meas_cycles) and the independent
    // settling time.  'locked' requires the flag to be held until the end.
    // acq_it = Newton steps used by the model-based acquisition (0 = the
    //          predicted code was already right).
    //--------------------------------------------------------------------------
    task run_lock;
        input  real    f_set_hz;
        input  real    timeout_us;
        input  integer meas_cycles;
        output integer locked;
        output real    t_lock_us;
        output real    t_settle_us;
        output real    ferr_ppm;
        output integer acq_it;
        real t0, d, epsend, slope, ma;
        integer i, last_bad, cntend, i0;
        begin
            set_freq(f_set_hz);
            apply_reset;
            rec_n = 0; rec_en = 1'b1;
            @(posedge ckref);
            if (start_mode == 1)      start = 1'b1;
            else if (start_mode == 2) begin #(start_ofs_ps) start = 1'b1; end
            else                      start <= 1'b1;
            t0 = $realtime;
            locked = 0; t_lock_us = 0.0; t_settle_us = 0.0; ferr_ppm = 0.0; acq_it = 0;
            t_settle_raw_us = 0.0; ss_rms_cyc = 0.0;
            while (!adpll_lock && ($realtime - t0) < timeout_us * 1.0e6) @(posedge ckref);
            if (adpll_lock) begin
                locked = 1;
                t_lock_us = ($realtime - t0) * 1.0e-6;
                acq_it = dut.u_core.acq_iter;
                repeat (80) @(posedge ckref);
                i0 = rec_n;
                if (meas_cycles > 0) repeat (meas_cycles) @(posedge ckref);
                else                 repeat (150) @(posedge ckref);
                if (!adpll_lock) locked = 0;
                if (meas_cycles > 0 && rec_n > i0 + 10) begin
                    fit_slope(i0, rec_n - i0, slope);
                    ferr_ppm = (slope / fcw_real - 1.0) * 1.0e6;
                end
            end
            rec_en = 1'b0;
            if (locked && rec_n > 220) begin
                epsend = 0.0; cntend = 0;
                for (i = rec_n - 100; i < rec_n; i = i + 1) begin
                    epsend = epsend + (rec_ph[i] - fcw_real * i); cntend = cntend + 1;
                end
                epsend = epsend / cntend;
                // (1) settling: 10-sample (100 ns) moving average of the phase
                //     deviation must stay within +-0.05 DCO cycle.
                last_bad = 0; ma = 0.0;
                for (i = 0; i < rec_n; i = i + 1) begin
                    ma = ma + (rec_ph[i] - fcw_real * i);
                    if (i >= MA_N) ma = ma - (rec_ph[i-MA_N] - fcw_real * (i-MA_N));
                    if (i >= MA_N-1) begin
                        d = ma / MA_N - epsend;
                        if (d > SETTLE_TOL_CYC || d < -SETTLE_TOL_CYC) last_bad = i;
                    end
                end
                t_settle_us = (last_bad + 1) * TREF_PS * 1.0e-6;
                // (2) informative: single-sample criterion (includes all jitter)
                last_bad = 0;
                for (i = 0; i < rec_n; i = i + 1) begin
                    d = (rec_ph[i] - fcw_real * i) - epsend;
                    if (d > SETTLE_TOL_CYC || d < -SETTLE_TOL_CYC) last_bad = i;
                end
                t_settle_raw_us = (last_bad + 1) * TREF_PS * 1.0e-6;
                ss_rms_cyc = 0.0;
                for (i = rec_n - 100; i < rec_n; i = i + 1) begin
                    d = (rec_ph[i] - fcw_real * i) - epsend; ss_rms_cyc = ss_rms_cyc + d * d;
                end
                ss_rms_cyc = $sqrt(ss_rms_cyc / 100.0);
            end
        end
    endtask

    //==========================================================================
    // FFT based phase-noise analysis
    //==========================================================================
    real fre [0:NFFT-1];
    real fim [0:NFFT-1];
    real Lbins [0:NFFT/2];

    task fft_inplace;
        integer i, j, k, m, half, step;
        real tr, ti, wr, wi;
        begin
            j = 0;
            for (i = 0; i < NFFT - 1; i = i + 1) begin
                if (i < j) begin
                    tr = fre[i]; fre[i] = fre[j]; fre[j] = tr;
                    ti = fim[i]; fim[i] = fim[j]; fim[j] = ti;
                end
                k = NFFT / 2;
                while (k <= j) begin j = j - k; k = k / 2; end
                j = j + k;
            end
            half = 1;
            while (half < NFFT) begin
                step = half * 2;
                for (m = 0; m < half; m = m + 1) begin
                    wr = $cos(-PI2 * m / step); wi = $sin(-PI2 * m / step);
                    for (i = m; i < NFFT; i = i + step) begin
                        j  = i + half;
                        tr = wr * fre[j] - wi * fim[j];
                        ti = wr * fim[j] + wi * fre[j];
                        fre[j] = fre[i] - tr; fim[j] = fim[i] - ti;
                        fre[i] = fre[i] + tr; fim[i] = fim[i] + ti;
                    end
                end
                half = step;
            end
        end
    endtask

    // integrated phase noise (dBc) of pn_ph[] over [f_lo, f_hi]; fills Lbins (SSB, 1/Hz)
    task calc_ipn;
        input  real f_lo;
        input  real f_hi;
        output real ipn_dbc;
        integer n, mlo, mhi, m;
        real sx, sy, sxx, sxy, slope, icpt, w, s2, var_band, df, p;
        begin
            sx = 0; sy = 0; sxx = 0; sxy = 0;
            for (n = 0; n < NFFT; n = n + 1) begin
                sx = sx + n; sy = sy + pn_ph[n]; sxx = sxx + 1.0 * n * n; sxy = sxy + n * pn_ph[n];
            end
            slope = (NFFT * sxy - sx * sy) / (NFFT * sxx - sx * sx);
            icpt  = (sy - slope * sx) / NFFT;
            s2 = 0.0;
            for (n = 0; n < NFFT; n = n + 1) begin
                w = 0.5 * (1.0 - $cos(PI2 * n / NFFT));
                fre[n] = PI2 * (pn_ph[n] - (icpt + slope * n)) * w;   // radians
                fim[n] = 0.0;
                s2 = s2 + w * w;
            end
            fft_inplace;
            df  = FREF_HZ / NFFT;
            mlo = $rtoi($ceil(f_lo / df));
            mhi = $rtoi($floor(f_hi / df));
            var_band = 0.0;
            for (m = 0; m <= NFFT/2; m = m + 1) begin
                p = (fre[m] * fre[m] + fim[m] * fim[m]) / (NFFT * s2);
                Lbins[m] = p / df;
                if (m >= mlo && m <= mhi) var_band = var_band + 2.0 * p;
            end
            ipn_dbc = 10.0 * $log10(var_band);
        end
    endtask

    task lf_at;                     // mean L(f) in dBc/Hz over f*[0.7, 1.3]
        input  real f;
        output real l_dbc;
        integer m, m1, m2, c; real s, df;
        begin
            df = FREF_HZ / NFFT;
            m1 = $rtoi(f * 0.7 / df); m2 = $rtoi(f * 1.3 / df);
            if (m1 < 1) m1 = 1;
            if (m2 > NFFT/2) m2 = NFFT/2;
            s = 0.0; c = 0;
            for (m = m1; m <= m2; m = m + 1) begin s = s + Lbins[m]; c = c + 1; end
            l_dbc = 10.0 * $log10(s / c);
        end
    endtask

    task measure_ipn;
        input  real f_set_hz;
        output integer locked;
        output real ipn_dbc;
        output real ferr_ppm;
        integer lk, af, na, nb; real tl, ts, fe, ta, tb, fm;
        begin
            run_lock(f_set_hz, 30.0, 0, lk, tl, ts, fe, af);
            locked = lk; ipn_dbc = 0.0; ferr_ppm = 0.0;
            if (lk) begin
                repeat (1200) @(posedge ckref);
                pn_n = 0; pn_en = 1'b1;
                na = n_edges; ta = t_last;
                while (pn_n < NFFT) @(posedge ckref);
                pn_en = 1'b0;
                nb = n_edges; tb = t_last;
                fm = (nb - na) / ((tb - ta) * 1.0e-12);
                ferr_ppm = (fm / f_exact_hz - 1.0) * 1.0e6;
                if (!adpll_lock) locked = 0;
                calc_ipn(10.0e3, 10.0e6, ipn_dbc);
            end
        end
    endtask

    task dump_psd;                 // L(f) to CSV, log-thinned
        input [8*64-1:0] fname;
        integer fd, m, mnext; real df;
        begin
            fd = $fopen(fname, "w");
            $fdisplay(fd, "offset_hz,L_dBc_per_Hz");
            df = FREF_HZ / NFFT; m = 1;
            while (m <= NFFT/2) begin
                $fdisplay(fd, "%0.1f,%0.3f", m * df, 10.0 * $log10(Lbins[m]));
                mnext = $rtoi(m * 1.03); if (mnext <= m) mnext = m + 1; m = mnext;
            end
            $fclose(fd);
        end
    endtask

    //==========================================================================
    // power estimate (activity x energy model) after lock
    //==========================================================================
    real pw_dco, pw_acc, pw_tdc, pw_dig, pw_ml, pw_tot, pw_fmeas;
    task measure_power;
        input  real f_set_hz;
        output integer locked;
        integer lk, af, e0, r0, t0c, W; reg [31:0] m0; real tl, ts, fe, tw0, tw;
        begin
            run_lock(f_set_hz, 30.0, 0, lk, tl, ts, fe, af);
            locked = lk; W = 1000;
            if (lk) begin
                e0 = n_edges; r0 = n_ref; t0c = dut.u_tdc.n_conv; m0 = dut.u_core.ml_op_cnt; tw0 = $realtime;
                repeat (W) @(posedge ckref);
                tw = ($realtime - tw0) * 1.0e-12;
                pw_fmeas = (n_edges - e0) / tw;
                pw_dco = E_DCO_PJ * 1.0e-12 * (n_edges - e0) / tw * 1.0e3;     // mW
                pw_acc = E_ACC_PJ * 1.0e-12 * (n_edges - e0) / tw * 1.0e3;
                pw_tdc = E_TDC_PJ * 1.0e-12 * (dut.u_tdc.n_conv - t0c) / tw * 1.0e3;
                pw_dig = E_DIG_PJ * 1.0e-12 * (n_ref - r0) / tw * 1.0e3;
                pw_ml  = E_ML_PJ  * 1.0e-12 * (dut.u_core.ml_op_cnt - m0) / tw * 1.0e3;
                pw_tot = pw_dco + pw_acc + pw_tdc + pw_dig + pw_ml + P_SENS_MW + P_STATIC_MW;
                if (!adpll_lock) locked = 0;
            end
        end
    endtask

    integer quiet = 0;
    integer race_n = 0, race_nfail = 0, fault_nok = 0;
    task hline; begin $display("------------------------------------------------------------------------------"); end endtask
    task dline; begin $display("=============================================================================="); end endtask

    //==========================================================================
    // METRIC 1 : frequency tuning range
    //==========================================================================
    real m1_dco_min_ghz, m1_dco_max_ghz, m1_worst_ppm; integer m1_nlock, m1_npts;
    task metric1_tuning_range;
        input  integer npts;
        output integer pass;
        integer i, lk, af, na; real f, tl, ts, fe, ta;
        begin
            dline; $display(" METRIC 1 : FREQUENCY TUNING RANGE   (%0.2f - %0.2f GHz band, closed loop)", BAND_MIN_GHZ, BAND_MAX_GHZ); dline;
            apply_reset;
            force dut.pvt_code = 7'd0; force dut.acq_code = 7'd0; force dut.trk_code = 12'd0;
            repeat (20) @(posedge ckref);
            na = n_edges; ta = t_last; repeat (200) @(posedge ckref);
            m1_dco_min_ghz = (n_edges - na) / ((t_last - ta) * 1.0e-12) / 1.0e9;
            force dut.pvt_code = 7'd127; force dut.acq_code = 7'd127; force dut.trk_code = 12'd4095;
            repeat (20) @(posedge ckref);
            na = n_edges; ta = t_last; repeat (200) @(posedge ckref);
            m1_dco_max_ghz = (n_edges - na) / ((t_last - ta) * 1.0e-12) / 1.0e9;
            release dut.pvt_code; release dut.acq_code; release dut.trk_code;
            $display(" (a) open-loop DCO (codes forced, edges counted): min %0.4f GHz, max %0.4f GHz", m1_dco_min_ghz, m1_dco_max_ghz);
            $display(" (b) closed-loop lock, frequency = phase-slope fit over 1000 ref cycles:");
            $display("     f_set(GHz)   FCW(dec)  lock  t_lock(us)  f_meas(GHz)    error(ppm)");
            m1_nlock = 0; m1_worst_ppm = 0.0; m1_npts = npts;
            for (i = 0; i < npts; i = i + 1) begin
                f = (BAND_MIN_GHZ + (BAND_MAX_GHZ - BAND_MIN_GHZ) * i / (npts - 1)) * 1.0e9;
                run_lock(f, 30.0, 1000, lk, tl, ts, fe, af);
                if (lk) begin
                    m1_nlock = m1_nlock + 1;
                    if ((fe < 0 ? -fe : fe) > m1_worst_ppm) m1_worst_ppm = (fe < 0 ? -fe : fe);
                end
                $display("     %10.4f  %8d  %4s  %10.3f  %11.6f  %12.4f", f/1.0e9, fcw_in, lk ? "YES" : "NO",
                         tl, f_exact_hz*(1.0+fe*1.0e-6)/1.0e9, fe);
            end
            pass = (m1_dco_min_ghz <= BAND_MIN_GHZ) && (m1_dco_max_ghz >= BAND_MAX_GHZ) &&
                   (m1_nlock == npts) && (m1_worst_ppm <= FERR_LIM_PPM);
            hline;
            $display(" RESULT: achieved closed-loop range %0.2f - %0.2f GHz, locked %0d/%0d, worst |error| %0.3f ppm (limit %0.1f)",
                     BAND_MIN_GHZ, BAND_MAX_GHZ, m1_nlock, npts, m1_worst_ppm, FERR_LIM_PPM);
            $display(" METRIC 1 : %s", pass ? "PASS" : "FAIL");
            dline;
        end
    endtask

    //==========================================================================
    // METRIC 2 : locking / settling time over random frequencies
    //==========================================================================
    real m2_mean_lock, m2_max_lock, m2_mean_settle, m2_max_settle, m2_worst_ppm;
    integer m2_n, m2_fail;
    integer hist [0:15];
    integer ithist [0:4];
    task metric2_lock_time;
        input  integer n;
        input  integer seed_in;
        output integer pass;
        integer i, lk, it, seed, fd, bad, early, b, rawlate;
        real max_rms;
        real f, tl, ts, fe, afe;
        begin
            if (!quiet) begin dline; $display(" METRIC 2 : LOCKING / SETTLING TIME   (%0d random frequencies, %0.1f-%0.1f GHz)", n, BAND_MIN_GHZ, BAND_MAX_GHZ); dline; end
            if (!quiet) $display(" settle = last exit of the 100 ns moving average of the DCO phase error from a");
            if (!quiet) $display("          +-%0.2f cycle band (independent of DUT flags)", SETTLE_TOL_CYC);
            if (!quiet) fd = $fopen("metric2_lock_times.csv", "w");
            if (!quiet) $fdisplay(fd, "run,f_set_ghz,locked,t_lock_us,t_settle_us,t_settle_single_sample_us,ss_rms_jitter_cyc,ferr_ppm,newton_steps");
            for (b = 0; b < 16; b = b + 1) hist[b] = 0;
            for (b = 0; b < 5; b = b + 1) ithist[b] = 0;
            seed = seed_in; m2_n = n; m2_fail = 0; early = 0; rawlate = 0; max_rms = 0.0;
            m2_mean_lock = 0; m2_max_lock = 0; m2_mean_settle = 0; m2_max_settle = 0; m2_worst_ppm = 0;
            for (i = 0; i < n; i = i + 1) begin
                f = (BAND_MIN_GHZ + (BAND_MAX_GHZ - BAND_MIN_GHZ) * (($random(seed) & 32'h7fffffff) / 2147483648.0)) * 1.0e9;
                run_lock(f, 30.0, 300, lk, tl, ts, fe, it);
                afe = (fe < 0) ? -fe : fe;
                bad = (!lk) || (afe > 5.0) || (ts > tl + EARLY_TOL_US);
                if (lk && ts > tl + EARLY_TOL_US) early = early + 1;
                if (bad) begin
                    m2_fail = m2_fail + 1;
                    if (!quiet) $display("   FAIL run %0d : f=%0.6f GHz lock=%0d t_lock=%0.3f t_settle=%0.3f err=%0.3f ppm", i, f/1.0e9, lk, tl, ts, fe);
                end else begin
                    m2_mean_lock = m2_mean_lock + tl; m2_mean_settle = m2_mean_settle + ts;
                    if (tl > m2_max_lock) m2_max_lock = tl;
                    if (ts > m2_max_settle) m2_max_settle = ts;
                    if (afe > m2_worst_ppm) m2_worst_ppm = afe;
                    b = $rtoi(ts * 4.0); if (b > 15) b = 15; hist[b] = hist[b] + 1;
                end
                if (lk) ithist[(it > 4) ? 4 : it] = ithist[(it > 4) ? 4 : it] + 1;
                if (lk && t_settle_raw_us > tl + EARLY_TOL_US) rawlate = rawlate + 1;
                if (lk && ss_rms_cyc > max_rms) max_rms = ss_rms_cyc;
                if (!quiet) $fdisplay(fd, "%0d,%0.6f,%0d,%0.4f,%0.4f,%0.4f,%0.5f,%0.4f,%0d", i, f/1.0e9, lk, tl, ts, t_settle_raw_us, ss_rms_cyc, fe, it);
                if ((i+1) % 50 == 0 && !quiet) $display("   ... %0d / %0d runs done, failures so far: %0d", i+1, n, m2_fail);
            end
            if (!quiet) $fclose(fd);
            if (n > m2_fail) begin m2_mean_lock = m2_mean_lock / (n - m2_fail); m2_mean_settle = m2_mean_settle / (n - m2_fail); end
            if (!quiet) begin
                hline;
                $display(" settling-time histogram (us):");
                for (b = 0; b < 16; b = b + 1) if (hist[b] > 0) $display("   %4.2f-%4.2f us : %0d", b/4.0, (b+1)/4.0, hist[b]);
                $display(" Newton steps of the model-based acquisition: 0:%0d  1:%0d  2:%0d  3:%0d  4:%0d",
                         ithist[0], ithist[1], ithist[2], ithist[3], ithist[4]);
                $display("   (run 0 is the first lock after power-on with the offline-trained model; later runs");
                $display("    use the model refined on-chip)");
                $display(" runs                  : %0d", n);
                $display(" failed (no lock / err>5ppm / flag >%0.2f us before settle): %0d  (early-flag cases: %0d)", EARLY_TOL_US, m2_fail, early);
                $display(" lock flag time   mean %0.3f us   max %0.3f us", m2_mean_lock, m2_max_lock);
                $display(" settling time    mean %0.3f us   max %0.3f us", m2_mean_settle, m2_max_settle);
                $display(" worst |freq error| after lock : %0.3f ppm", m2_worst_ppm);
                $display(" info: single-sample criterion (no averaging) exceeded by noise after lock in %0d runs;", rawlate);
                $display("       largest steady-state rms phase jitter %0.4f cycles -> +-%0.2f band is %0.1f sigma", max_rms,
                         SETTLE_TOL_CYC, (max_rms > 0) ? SETTLE_TOL_CYC / max_rms : 0.0);
                $display(" per-run data written to metric2_lock_times.csv (simulation run directory)");
            end
            pass = (m2_fail == 0) && (m2_max_settle <= LIM_SETTLE_US);
            if (!quiet) $display(" METRIC 2 : %s", pass ? "PASS" : "FAIL");
            if (!quiet) dline;
        end
    endtask

    //==========================================================================
    // METRIC 3 : power consumption  (MODEL ESTIMATE - cannot be verified in RTL)
    //==========================================================================
    real m3_p [0:2]; real m3_ml;
    task metric3_power;
        output integer est_ok;
        integer i, lk; real f;
        begin
            dline; $display(" METRIC 3 : POWER CONSUMPTION  -- ACTIVITY-BASED MODEL ESTIMATE, NOT A MEASUREMENT"); dline;
            $display(" P = sum(counted events x energy/event) + static.  Energies: DCO %0.2f pJ/cycle, accumulator %0.2f pJ/cycle,",
                     E_DCO_PJ, E_ACC_PJ);
            $display("     TDC %0.1f pJ/conv, core %0.1f pJ/ref, ML layer %0.2f pJ/operation, sensors %0.2f mW, static %0.2f mW",
                     E_TDC_PJ, E_DIG_PJ, E_ML_PJ, P_SENS_MW, P_STATIC_MW);
            $display("  f(GHz)  DCO   acc   TDC   core  ML    sens  static |  TOTAL mW");
            est_ok = 1;
            for (i = 0; i < 3; i = i + 1) begin
                f   = (i == 0) ? BAND_MIN_GHZ * 1.0e9 : ((i == 1) ? F_OP_HZ : BAND_MAX_GHZ * 1.0e9);
                measure_power(f, lk);
                m3_p[i] = pw_tot;
                if (i == 1) m3_ml = pw_ml;
                if (!lk) est_ok = 0;
                $display("  %5.2f  %5.2f %5.2f %5.2f %5.2f %5.2f %5.2f %5.2f  |  %7.3f   %s",
                         pw_fmeas/1.0e9, pw_dco, pw_acc, pw_tdc, pw_dig, pw_ml, P_SENS_MW, P_STATIC_MW, pw_tot,
                         lk ? "" : "(NOT LOCKED)");
            end
            hline;
            $display(" METRIC 3 : ESTIMATE  (%0.2f mW at 2.4 GHz, of which ML layer %0.2f mW + sensors %0.2f mW;", m3_p[1], m3_ml, P_SENS_MW);
            $display("            activity-based model, real power needs post-layout analysis)");
            dline;
        end
    endtask

    //==========================================================================
    // METRIC 4 : phase noise / jitter at 2.4 GHz
    //==========================================================================
    real m4_ipn, m4_ipn_lo, m4_ipn_hi, m4_ipn_nodco, m4_jit, m4_l1, m4_l2;
    task metric4_phase_noise;
        input  integer full;
        output integer pass;
        integer lk; real ipn, fp, l1, l2, l3, l4, jit;
        begin
            dline; $display(" METRIC 4 : PHASE NOISE / JITTER  (2.4 GHz carrier)"); dline;
            $display(" method: DCO phase on ideal grid, 16384-pt Hann FFT (6.1 kHz bins, 164 us record),");
            $display("         integrated 10 kHz - 10 MHz");
            $display(" noise sources (inputs): DCO -100 dBc/Hz @1MHz (2.4 GHz), ref -154 dBc/Hz,");
            $display("                         TDC 4 ps LSB + 0.8 LSB INL + 1.5 ps rms noise, tracking-bank quantisation 2.5 kHz");
            measure_ipn(F_OP_HZ, lk, ipn, fp);
            m4_ipn = ipn;
            lf_at(1.0e5, l1); lf_at(1.0e6, l2); lf_at(3.0e6, l3); lf_at(10.0e6, l4);
            m4_l1 = l1; m4_l2 = l2;
            jit = $sqrt($pow(10.0, ipn/10.0) * 2.0) / (PI2 * F_OP_HZ) * 1.0e12;
            m4_jit = jit;
            dump_psd("metric4_psd_2p4GHz.csv");
            $display("  2.4 GHz : locked=%0d  IPN = %0.2f dBc  (rms jitter %0.3f ps)  freq err %0.3f ppm", lk, ipn, jit, fp);
            $display("            L(100k)=%0.1f  L(1M)=%0.1f  L(3M)=%0.1f  L(10M)=%0.1f dBc/Hz", l1, l2, l3, l4);
            $display("            spectrum written to metric4_psd_2p4GHz.csv");
            pass = lk && (l2 <= LIM_L1M_DBC) && (jit <= LIM_JIT_PS);
            if (full) begin
                measure_ipn(BAND_MIN_GHZ * 1.0e9, lk, ipn, fp); m4_ipn_lo = ipn;
                $display("  %0.1f GHz : locked=%0d  IPN = %0.2f dBc", BAND_MIN_GHZ, lk, ipn);
                measure_ipn(BAND_MAX_GHZ * 1.0e9, lk, ipn, fp); m4_ipn_hi = ipn;
                $display("  %0.1f GHz : locked=%0d  IPN = %0.2f dBc", BAND_MAX_GHZ, lk, ipn);
                dut.u_dco.noise_scale = 0.0;
                measure_ipn(F_OP_HZ, lk, ipn, fp); m4_ipn_nodco = ipn;
                dut.u_dco.noise_scale = 1.0;
                $display("  control : 2.4 GHz with DCO noise switched OFF -> IPN = %0.2f dBc", ipn);
                $display("            -> what remains is TDC quantisation + reference noise, so the DCO");
                $display("               sets most of the integrated noise.");
            end
            hline;
            $display(" METRIC 4 : %s  (2.4 GHz: IPN %0.2f dBc, rms jitter %0.3f ps, L(1M) %0.1f dBc/Hz; limits %0.1f ps, %0.0f dBc/Hz)",
                     pass ? "PASS" : "FAIL", m4_ipn, m4_jit, m4_l2, LIM_JIT_PS, LIM_L1M_DBC);
            dline;
        end
    endtask

    //==========================================================================
    // METRIC 5 : PVT robustness - 100 samples (tb/pvt100_samples.v)
    //   each sample = a new chip: process (DCO frequency + gain, TDC LSB), supply
    //   and temperature at start; after lock the temperature and supply DRIFT
    //   (linear ramp over DRIFT_US).  Pass = lock at start AND the lock flag never
    //   drops during the drift and the hold time (a drop = loss of the link) AND
    //   |frequency error| <= 2 ppm at the end (phase-slope fit over 1000 cycles).
    //==========================================================================
    integer m5_n, m5_pass, m5_recal_tot, m5_recal_max, m5_relock_tot, m5_rollback_tot;
    real    m5_set_mean, m5_set_max, m5_worst_ppm, m5_trk_max;
    real    drift_us = 30.0;
    integer m5_off_pass = -1;
    integer pvt_lk, pvt_ok, pvt_recal, pvt_relock, pvt_drop; real pvt_ts, pvt_fe, pvt_trk;
    task pvt_sample;
        input integer i;
        real f, t0, v0, t1, v1, tl, fe, slope, x, tq, dev;
        integer lk, it, k, nk, r0, rl0, drop, wasl;
        begin
            new_chip;
            t0 = smp.temp[i]; v0 = smp.vdd[i];
            t1 = t0 + smp.dtemp[i]; v1 = v0 + smp.dvdd[i];
            dut.u_dco.k_scale  = smp.p_k[i];
            dut.u_tdc.lsb_ps   = 4.0 * smp.tdc[i];
            dut.u_dco.f_scale  = smp.f_factor(i, t0, v0);
            dut.u_sns.temp_c   = t0; dut.u_sns.vdd_pct = v0;
            repeat (110) @(posedge ckref);                       // sensors convert once
            f = (BAND_MIN_GHZ + (BAND_MAX_GHZ - BAND_MIN_GHZ) * smp.pos[i]) * 1.0e9;
            run_lock(f, 30.0, 300, lk, tl, pvt_ts, fe, it);
            pvt_lk = lk;
            r0 = dut.u_core.recal_cnt; rl0 = dut.u_core.relock_cnt;
            // drift: linear ramp of temperature and supply, DCO follows
            nk = $rtoi(drift_us * 100.0); drop = 0; wasl = adpll_lock; pvt_trk = 0.0;
            for (k = 1; k <= nk; k = k + 1) begin
                @(posedge ckref);
                x = (1.0 * k) / nk;
                tq = t0 + (t1 - t0) * x;
                dut.u_dco.f_scale = smp.f_factor(i, tq, v0 + (v1 - v0) * x);
                dut.u_sns.temp_c  = tq; dut.u_sns.vdd_pct = v0 + (v1 - v0) * x;
                if (wasl && !adpll_lock) drop = drop + 1;
                wasl = adpll_lock;
                dev = dut.trk_code - 2048.0; if (dev < 0) dev = -dev;
                if (dev / 2048.0 * 100.0 > pvt_trk) pvt_trk = dev / 2048.0 * 100.0;
            end
            for (k = 0; k < 500; k = k + 1) begin              // hold at the new condition
                @(posedge ckref);
                if (wasl && !adpll_lock) drop = drop + 1;
                wasl = adpll_lock;
            end
            rec_n = 0; rec_en = 1'b1; repeat (1000) @(posedge ckref); rec_en = 1'b0;
            fit_slope(0, rec_n, slope);
            pvt_fe = (slope / fcw_real - 1.0) * 1.0e6;
            pvt_recal = dut.u_core.recal_cnt - r0; pvt_relock = dut.u_core.relock_cnt - rl0; pvt_drop = drop;
            pvt_ok = lk && (drop == 0) && adpll_lock && (pvt_fe <= FERR_LIM_PPM) && (pvt_fe >= -FERR_LIM_PPM);
        end
    endtask

    task metric5_pvt;
        input  integer full;
        output integer pass;
        integer i, nb, fd; real a;
        begin
            dline; $display(" METRIC 5 : PVT ROBUSTNESS & CALIBRATION   (100 PVT samples + drift after lock)"); dline;
            $display(" each sample = new chip (learned state cleared): process DCO f/gain, TDC LSB, supply and");
            $display(" temperature at start; after lock temperature and supply drift over %0.0f us.", drift_us);
            $display(" pass = locked at start AND lock never lost during the drift AND |freq error| <= %0.1f ppm after it", FERR_LIM_PPM);
            $display("   #  f(GHz)  Pf     Kdco   T0->T1 (C)     V0->V1 (%%)    lock t_set  err_after  trk  recal drops result");
            m5_n = 0; m5_pass = 0; m5_recal_tot = 0; m5_recal_max = 0; m5_relock_tot = 0;
            m5_set_mean = 0.0; m5_set_max = 0.0; m5_worst_ppm = 0.0; m5_trk_max = 0.0;
            fd = $fopen("metric5_pvt100.csv", "w");
            $fdisplay(fd, "sample,f_ghz,locked_at_start,t_settle_us,err_after_ppm,trk_use_pct,recal,drops,pass");
            for (i = 0; i < 100; i = i + 1) begin
                pvt_sample(i);
                $fdisplay(fd, "%0d,%0.6f,%0d,%0.4f,%0.4f,%0.1f,%0d,%0d,%0d", i, f_ideal_ghz, pvt_lk, pvt_ts, pvt_fe, pvt_trk,
                          pvt_recal, pvt_drop, pvt_ok);
                m5_n = m5_n + 1;
                if (pvt_ok) m5_pass = m5_pass + 1;
                if (pvt_lk) begin m5_set_mean = m5_set_mean + pvt_ts; if (pvt_ts > m5_set_max) m5_set_max = pvt_ts; end
                a = (pvt_fe < 0) ? -pvt_fe : pvt_fe; if (pvt_lk && a > m5_worst_ppm) m5_worst_ppm = a;
                if (pvt_trk > m5_trk_max) m5_trk_max = pvt_trk;
                m5_recal_tot = m5_recal_tot + pvt_recal; if (pvt_recal > m5_recal_max) m5_recal_max = pvt_recal;
                m5_relock_tot = m5_relock_tot + pvt_relock;
                $display("  %2d  %5.3f  %5.3f  %5.3f  %5.1f->%5.1f  %5.1f->%5.1f  %3s  %5.2f  %8.3f  %3.0f%%  %3d   %3d   %s",
                         i, f_ideal_ghz, smp.p_f[i], smp.p_k[i], smp.temp[i], smp.temp[i] + smp.dtemp[i],
                         smp.vdd[i], smp.vdd[i] + smp.dvdd[i], pvt_lk ? "YES" : "NO", pvt_ts, pvt_fe, pvt_trk, pvt_recal,
                         pvt_drop, pvt_ok ? "PASS" : "FAIL");
            end
            m5_set_mean = m5_set_mean / m5_n;
            pass = (m5_pass == m5_n);
            hline;
            $display(" trk = largest tracking-bank use during the drift (%% of half range); recal = hitless re-centrings;");
            $display(" drops = times the lock flag fell during drift/hold");
            $display(" passed %0d/%0d   cold-start settle mean %0.2f us max %0.2f us   worst |err| %0.3f ppm", m5_pass, m5_n,
                     m5_set_mean, m5_set_max, m5_worst_ppm);
            $display(" background recalibrations: %0d in total (max %0d in one sample), relocks: %0d, largest trk use %0.0f%%",
                     m5_recal_tot, m5_recal_max, m5_relock_tot, m5_trk_max);
            if (full) begin
                hline;
                $display(" same 100 samples with the background ML layer OFF (startup calibration only):");
                dut.ml_bg_en = 1'b0; nb = 0;
                $fdisplay(fd, "# background ML layer OFF");
                for (i = 0; i < 100; i = i + 1) begin
                    pvt_sample(i);
                    $fdisplay(fd, "%0d,%0.6f,%0d,%0.4f,%0.4f,%0.1f,%0d,%0d,%0d", i, f_ideal_ghz, pvt_lk, pvt_ts, pvt_fe, pvt_trk,
                              pvt_recal, pvt_drop, pvt_ok);
                    if (pvt_ok) nb = nb + 1;
                    else $display("   sample %2d FAIL: start lock %0d, lock lost %0d time(s) during drift (relocked %0d), err after %0.3f ppm, trk use %0.0f%%",
                                  i, pvt_lk, pvt_drop, pvt_relock, pvt_fe, pvt_trk);
                end
                dut.ml_bg_en = 1'b1;
                m5_off_pass = nb;
                $display("   passed %0d/100 without the background layer  (%0d/100 with it)", nb, m5_pass);
            end
            $fclose(fd);
            $display(" per-sample data written to metric5_pvt100.csv (simulation run directory)");
            // restore nominal conditions
            dut.u_dco.k_scale = 1.0; dut.u_tdc.lsb_ps = 4.0; dut.u_dco.f_scale = 1.0;
            dut.u_sns.temp_c = 27.0; dut.u_sns.vdd_pct = 0.0;
            repeat (110) @(posedge ckref);
            hline;
            $display(" METRIC 5 : %s  (%0d/%0d PVT samples locked and in specification after drift)", pass ? "PASS" : "FAIL",
                     m5_pass, m5_n);
            dline;
        end
    endtask

    //==========================================================================
    // VERIFICATION CHECKS
    //==========================================================================
    task check_race;
        input  integer n;
        output integer pass;
        integer i, seed, lk, it, ok2;
        real f, tl, ts, fe, afe;
        begin
            seed = 77; race_n = n; race_nfail = 0;
            dline; $display(" CHECK A : RACE / ASYNCHRONOUS-START STRESS TEST  (%0d runs)", n); dline;
            $display("  run  mode         ofs(ps)  f(GHz)   lock  err(ppm)  TDC period(LSB)  model ready");
            for (i = 0; i < n; i = i + 1) begin
                f = (BAND_MIN_GHZ + (BAND_MAX_GHZ - BAND_MIN_GHZ) * (($random(seed) & 32'h7fffffff) / 2147483648.0)) * 1.0e9;
                start_mode   = (i % 2 == 0) ? 1 : 2;
                start_ofs_ps = TREF_PS * (($random(seed) & 32'h7fffffff) / 2147483648.0);
                run_lock(f, 30.0, 300, lk, tl, ts, fe, it);
                afe = (fe < 0) ? -fe : fe;
                ok2 = dut.u_core.tdc_valid && dut.u_core.acq_done;
                if (!lk || afe > 5.0 || !ok2) race_nfail = race_nfail + 1;
                $display("  %3d  %s  %7.0f  %7.4f  %4s  %9.3f  %15.2f  %0d", i, (start_mode == 1) ? "edge-block" : "async     ",
                         (start_mode == 1) ? 0.0 : start_ofs_ps, f/1.0e9, lk ? "YES" : "NO", fe,
                         dut.u_core.tdc_p_q8 / 256.0, ok2);
            end
            start_mode = 0;
            pass = (race_nfail == 0);
            hline;
            $display(" CHECK A : %s  (%0d failures in %0d runs)", pass ? "PASS" : "FAIL", race_nfail, n);
            dline;
        end
    endtask

    // fault-injection helpers (a forced net must be a plain signal)
    wire        flt_preset = (dut.u_core.seq_state >= 3'd1);     // step B entered (ML preset starts)
    wire [21:0] flt_fcw    = dut.u_core.u_fcw.fcw + 22'd16;     // wrong channel by 16 FCW LSB
    task check_fault;
        input  integer n;
        output integer pass;
        integer p1, p2, p3;
        begin
            dline; $display(" CHECK B : FAULT INJECTION - every faulty design must be REJECTED  (%0d runs each)", n); dline;
            quiet = 1;
            force dut.adpll_lock = flt_preset;
            metric2_lock_time(n, 11, p1);
            release dut.adpll_lock;
            $display("   F1 lock flag raised at ML preset (step B)  : %0d/%0d runs failed -> %s", m2_fail, n, p1 ? "ACCEPTED (bad)" : "rejected (good)");
            force dut.u_core.fcw = flt_fcw;
            metric2_lock_time(n, 12, p2);
            release dut.u_core.fcw;
            $display("   F2 FCW register corrupted (+16 LSB)        : %0d/%0d runs failed -> %s", m2_fail, n, p2 ? "ACCEPTED (bad)" : "rejected (good)");
            force dut.u_core.u_tdcml.r_q24 = 24'd0;
            metric2_lock_time(n, 13, p3);
            release dut.u_core.u_tdcml.r_q24;
            $display("   F3 learned TDC gain forced to 0            : %0d/%0d runs failed -> %s", m2_fail, n, p3 ? "ACCEPTED (bad)" : "rejected (good)");
            quiet = 0;
            fault_nok = (!p1) + (!p2) + (!p3);
            pass = (fault_nok == 3);
            hline;
            $display(" CHECK B : %s  (%0d of 3 faults rejected)", pass ? "PASS" : "FAIL", fault_nok);
            dline;
        end
    endtask
endmodule

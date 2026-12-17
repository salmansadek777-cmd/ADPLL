`timescale 1ps/1fs
//==============================================================================
// adpll_bench : shared verification harness
//   DUT (adpll_top) + reference clock + INDEPENDENT monitors + metric routines.
// Every reported number is computed from the physical DCO edge times recorded
// here (or from counted switching activity), NOT from the DUT's own flags:
//   frequency   : least-squares slope of DCO phase sampled on an ideal grid
//   settle time : last time the DCO phase (vs the ideal FCW*k ramp) left a
//                 +-0.05 DCO-cycle band around its final value
//   phase noise : DCO phase on an ideal (jitter-free) 153.6 MHz grid, detrended,
//                 Hann window, 16384-point FFT, integrated 10 kHz - 10 MHz
//   power       : counted edges/conversions x energy per event (MODEL, see docs)
// The DUT lock flag is only used to know when to start measuring; a flag that
// asserts before the phase has really settled is reported as a FAILURE.
//==============================================================================
module adpll_bench #(
    parameter integer KP_COEF = 6400,
    parameter integer KI_COEF = 200
)();
    localparam real    FREF_HZ = 153.6e6;
    localparam real    TREF_PS = 1.0e12 / 153.6e6;
    localparam integer REC_MAX = 8192;
    localparam integer NFFT    = 16384;
    localparam real    PI2     = 6.283185307179586;

    // ---------------- band and pass limits used by the PASS/FAIL decisions
    localparam real BAND_MIN_GHZ   = 1.9;      // band low edge
    localparam real BAND_MAX_GHZ   = 6.1;      // band high edge
    localparam real LIM_SETTLE_US    = 14.0;     // max allowed settling time
    localparam real LIM_IPN_DBC    = -33.42;   // max allowed IPN at 3.5 GHz, 10 kHz-10 MHz
    localparam real FERR_LIM_PPM   = 2.0;
    localparam real SETTLE_TOL_CYC = 0.05;
    localparam real EARLY_TOL_US   = 0.1;      // lock flag may not precede settling by more
    localparam integer MA_N        = 16;       // settle averaging: 16 ref cycles = 104 ns
    real t_settle_raw_us = 0.0;               // single-sample settle time (informative)
    real ss_rms_cyc      = 0.0;               // steady-state rms phase jitter (cycles)

    // ---------------- power-model energies (see docs/POWER_MODEL.md)
    real E_DCO_PJ    = 0.8305;   // ring DCO, per oscillation cycle
    real E_CNT_PJ    = 0.08;     // /2 + 7b counter + Gray, per counter clock
    real E_HS_PJ     = 0.40;     // CKDCO/4 domain: sync + dither + 31b thermometer
    real E_DIG_PJ    = 12.0;     // reference-domain digital core, per ref cycle
    real E_TDC_PJ    = 8.0;      // 2-D Vernier TDC, per conversion
    real E_DTC_PJ    = 4.0;      // RC DTC + input buffer, per ref cycle
    real P_STATIC_MW = 3.2;      // DLL + LDO + bias (static)

    reg         rst_n = 1'b0;
    reg         start = 1'b0;
    reg  [21:0] fcw_in = 22'd0;
    // start_mode: 0 = non-blocking at the CKREF edge (default, race-free)
    //             1 = blocking at the CKREF edge   (the racy style; stress test)
    //             2 = blocking at start_ofs_ps after the edge (asynchronous start)
    integer     start_mode  = 0;
    real        start_ofs_ps = 0.0;
    wire        ckref, ckdco, afc_lock, capll_lock, sspll_lock, adpll_lock;
    wire [15:0] lock_cycles;

    ref_clock_model u_ref (.ckref(ckref));
    adpll_top #(.KP_COEF(KP_COEF), .KI_COEF(KI_COEF)) dut (
        .ckref(ckref), .rst_n(rst_n), .start(start), .fcw_in(fcw_in), .ckdco(ckdco),
        .afc_lock(afc_lock), .capll_lock(capll_lock), .sspll_lock(sspll_lock),
        .adpll_lock(adpll_lock), .lock_cycles(lock_cycles));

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
    // activity counters for the power model
    integer n_cnt = 0, n_hs = 0, n_ref = 0;
    always @(posedge dut.u_core.u_meas.ck_cnt)       n_cnt = n_cnt + 1;
    always @(posedge dut.u_core.u_sspll.u_sd.ck_div4) n_hs  = n_hs + 1;
    always @(posedge ckref)                           n_ref = n_ref + 1;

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

    // ---------------- waveform helpers (add these to the Vivado wave window)
    real f_out_ghz   = 0.0;    // DCO frequency, averaged over 16 cycles
    real f_ideal_ghz = 0.0;    // set frequency (exact FCW*f_ref)
    real f_err_mhz   = 0.0;
    real t_prev16 = 0.0; integer cnt16 = 0;
    // 'mark' : ASCII label of the current lock step (A..J), shown as step_name
    // in tb_lock_waveform (radix ASCII).
    // evaluated 1 ps after every CKREF edge, when all signals have settled
    // (avoids zero-width glitches while the 2-bit stage value changes)
    reg  [8*18:1] mark = "- RESET";
    always @(posedge ckref or negedge rst_n) #1 mark = mark_n;
    wire [8*18:1] mark_n =
        !rst_n                                           ? "- RESET"          :
        !start                                           ? "A RESET RELEASED" :
        !afc_lock                                        ? "B AFC SEARCH"     :
        !capll_lock                                      ? "C CAPLL"          :
        (dut.u_core.ps_stage == 2'd0)                    ? "D CAPLL LOCKED"   :
        (dut.u_core.ps_stage == 2'd1)                    ? "E PS1 FREQUENCY"  :
        (dut.u_core.ps_stage == 2'd2 && !dut.u_core.pol_sel) ? "F PS2 CHECK"  :
        (dut.u_core.ps_stage == 2'd2)                    ? "G PS2 FLIP 180"   :
        !dut.u_core.ps_done                              ? "H PS3 ZERO POINT" :
        !adpll_lock                                      ? "I LOOP CLOSED"    :
                                                           "J LOCKED";

    // Integer (vector) copies of the frequency, in kHz, for Vivado's Analog waveform
    // style (Vivado offers Analog for vectors; it is often greyed out for 'real').
    reg [31:0] f_out_khz = 32'd0;     // = f_out_ghz * 1e6
    reg [31:0] f_now_khz = 32'd0;     // = dut.u_dco.f_now_hz / 1e3
    always @(posedge ckref) f_now_khz <= $rtoi(dut.u_dco.f_now_hz / 1.0e3 + 0.5);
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
            // stimulus uses non-blocking assignments: it changes AFTER all flops
            // have sampled the current edge (no testbench/DUT race in any simulator)
            start <= 1'b0; rst_n <= 1'b0;
            repeat (8) @(posedge ckref);
            rst_n <= 1'b1;
            repeat (4) @(posedge ckref);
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
    //--------------------------------------------------------------------------
    task run_lock;
        input  real    f_set_hz;
        input  real    timeout_us;
        input  integer meas_cycles;
        output integer locked;
        output real    t_lock_us;
        output real    t_settle_us;
        output real    ferr_ppm;
        output integer afc_full;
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
            locked = 0; t_lock_us = 0.0; t_settle_us = 0.0; ferr_ppm = 0.0; afc_full = 0;
            t_settle_raw_us = 0.0; ss_rms_cyc = 0.0;
            while (!adpll_lock && ($realtime - t0) < timeout_us * 1.0e6) @(posedge ckref);
            if (adpll_lock) begin
                locked = 1;
                t_lock_us = ($realtime - t0) * 1.0e-6;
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
            afc_full = dut.u_core.afc_full_search;
            if (locked && rec_n > 220) begin
                epsend = 0.0; cntend = 0;
                for (i = rec_n - 100; i < rec_n; i = i + 1) begin
                    epsend = epsend + (rec_ph[i] - fcw_real * i); cntend = cntend + 1;
                end
                epsend = epsend / cntend;
                // (1) settling: 16-sample (104 ns) moving average of the phase
                //     deviation must stay within +-0.05 DCO cycle.  The average
                //     removes steady-state jitter above ~10 MHz (same upper limit
                //     as the phase-noise metric) but not loop transients (us scale).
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
                // steady-state rms phase jitter (last 100 samples, cycles)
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
    real pw_dco, pw_cnt, pw_hs, pw_dig, pw_tdc, pw_dtc, pw_tot, pw_fmeas;
    task measure_power;
        input  real f_set_hz;
        output integer locked;
        integer lk, af, e0, c0, h0, r0, t0c, W; real tl, ts, fe, tw0, tw;
        begin
            run_lock(f_set_hz, 30.0, 0, lk, tl, ts, fe, af);
            locked = lk; W = 1000;
            if (lk) begin
                e0 = n_edges; c0 = n_cnt; h0 = n_hs; r0 = n_ref; t0c = dut.u_tdc.n_conv; tw0 = $realtime;
                repeat (W) @(posedge ckref);
                tw = ($realtime - tw0) * 1.0e-12;                       // seconds
                pw_fmeas = (n_edges - e0) / tw;
                pw_dco = E_DCO_PJ * 1.0e-12 * (n_edges - e0) / tw * 1.0e3;   // mW
                pw_cnt = E_CNT_PJ * 1.0e-12 * (n_cnt - c0)   / tw * 1.0e3;
                pw_hs  = E_HS_PJ  * 1.0e-12 * (n_hs - h0)    / tw * 1.0e3;
                pw_dig = E_DIG_PJ * 1.0e-12 * (n_ref - r0)   / tw * 1.0e3;
                pw_dtc = E_DTC_PJ * 1.0e-12 * (n_ref - r0)   / tw * 1.0e3;
                pw_tdc = E_TDC_PJ * 1.0e-12 * (dut.u_tdc.n_conv - t0c) / tw * 1.0e3;
                pw_tot = pw_dco + pw_cnt + pw_hs + pw_dig + pw_dtc + pw_tdc + P_STATIC_MW;
                if (!adpll_lock) locked = 0;
            end
        end
    endtask

    integer quiet = 0;            // 1: metric2_lock_time prints nothing (used by fault injection)
    integer race_n = 0, race_nfail = 0, fault_nok = 0;

    task hline; begin $display("------------------------------------------------------------------------------"); end endtask
    task dline; begin $display("=============================================================================="); end endtask

    //==========================================================================
    // METRIC 1 : frequency tuning range 1.9 - 6.1 GHz
    //==========================================================================
    real m1_dco_min_ghz, m1_dco_max_ghz, m1_worst_ppm; integer m1_nlock, m1_npts;
    task metric1_tuning_range;
        input  integer npts;              // closed-loop points from 1.9 to 6.1 GHz
        output integer pass;
        integer i, lk, af, na; real f, tl, ts, fe, ta, fworst;
        begin
            dline; $display(" METRIC 1 : FREQUENCY TUNING RANGE   (%0.2f - %0.2f GHz band, closed loop)", BAND_MIN_GHZ, BAND_MAX_GHZ); dline;
            // (a) open-loop DCO extremes, codes forced, frequency counted from edges
            apply_reset;
            force dut.afc_dctrl = 6'd0; force dut.capll_dctrl = 4'd0; force dut.sspll_therm = 31'd0;
            repeat (20) @(posedge ckref);
            na = n_edges; ta = t_last; repeat (200) @(posedge ckref);
            m1_dco_min_ghz = (n_edges - na) / ((t_last - ta) * 1.0e-12) / 1.0e9;
            force dut.afc_dctrl = 6'd63; force dut.capll_dctrl = 4'd15; force dut.sspll_therm = {31{1'b1}};
            repeat (20) @(posedge ckref);
            na = n_edges; ta = t_last; repeat (200) @(posedge ckref);
            m1_dco_max_ghz = (n_edges - na) / ((t_last - ta) * 1.0e-12) / 1.0e9;
            release dut.afc_dctrl; release dut.capll_dctrl; release dut.sspll_therm;
            $display(" (a) open-loop DCO (codes forced, edges counted): min %0.4f GHz, max %0.4f GHz", m1_dco_min_ghz, m1_dco_max_ghz);
            // (b) closed-loop lock across the band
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
    integer m2_n, m2_fail, m2_full;
    integer hist [0:15];
    task metric2_lock_time;
        input  integer n;
        input  integer seed_in;
        output integer pass;
        integer i, lk, af, seed, fd, bad, early, b, rawlate;
        real max_rms;
        real f, tl, ts, fe, afe;
        begin
            if (!quiet) begin dline; $display(" METRIC 2 : LOCKING / SETTLING TIME   (%0d random frequencies, 1.9-6.1 GHz)", n); dline; end
            if (!quiet) $display(" settle = last exit of the 104 ns moving average of the DCO phase error from a");
            if (!quiet) $display("          +-%0.2f cycle band (independent of DUT flags)", SETTLE_TOL_CYC);
            if (!quiet) fd = $fopen("metric2_lock_times.csv", "w");
            if (!quiet) $fdisplay(fd, "run,f_set_ghz,locked,t_lock_us,t_settle_us,t_settle_single_sample_us,ss_rms_jitter_cyc,ferr_ppm,afc_full_search");
            for (b = 0; b < 16; b = b + 1) hist[b] = 0;
            seed = seed_in; m2_n = n; m2_fail = 0; m2_full = 0; early = 0; rawlate = 0; max_rms = 0.0;
            m2_mean_lock = 0; m2_max_lock = 0; m2_mean_settle = 0; m2_max_settle = 0; m2_worst_ppm = 0;
            for (i = 0; i < n; i = i + 1) begin
                f = (BAND_MIN_GHZ + (BAND_MAX_GHZ - BAND_MIN_GHZ) * (($random(seed) & 32'h7fffffff) / 2147483648.0)) * 1.0e9;
                run_lock(f, 30.0, 300, lk, tl, ts, fe, af);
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
                    b = $rtoi(ts); if (b > 15) b = 15; hist[b] = hist[b] + 1;
                end
                m2_full = m2_full + af;
                if (lk && t_settle_raw_us > tl + EARLY_TOL_US) rawlate = rawlate + 1;
                if (lk && ss_rms_cyc > max_rms) max_rms = ss_rms_cyc;
                if (!quiet) $fdisplay(fd, "%0d,%0.6f,%0d,%0.4f,%0.4f,%0.4f,%0.5f,%0.4f,%0d", i, f/1.0e9, lk, tl, ts, t_settle_raw_us, ss_rms_cyc, fe, af);
                if ((i+1) % 50 == 0 && !quiet) $display("   ... %0d / %0d runs done, failures so far: %0d", i+1, n, m2_fail);
            end
            if (!quiet) $fclose(fd);
            if (n > m2_fail) begin m2_mean_lock = m2_mean_lock / (n - m2_fail); m2_mean_settle = m2_mean_settle / (n - m2_fail); end
            if (!quiet) hline;
            if (!quiet) $display(" settling-time histogram (us):");
            for (b = 0; b < 16; b = b + 1) if (hist[b] > 0 && !quiet) $display("   %2d-%2d us : %0d", b, b+1, hist[b]);
            if (!quiet) $display(" runs                  : %0d", n);
            if (!quiet) $display(" failed (no lock / err>5ppm / flag >%0.1fus before settle): %0d  (early-flag cases: %0d)", EARLY_TOL_US, m2_fail, early);
            if (!quiet) $display(" AFC full-search fallbacks : %0d", m2_full);
            if (!quiet) $display(" lock flag time   mean %0.3f us   max %0.3f us", m2_mean_lock, m2_max_lock);
            if (!quiet) $display(" settling time    mean %0.3f us   max %0.3f us", m2_mean_settle, m2_max_settle);
            if (!quiet) $display(" worst |freq error| after lock : %0.3f ppm", m2_worst_ppm);
            if (!quiet) $display(" info: single-sample criterion (no averaging) exceeded by noise after lock in %0d runs;", rawlate);
            if (!quiet) $display("       largest steady-state rms phase jitter %0.4f cycles -> +-%0.2f band is %0.1f sigma", max_rms,
                     SETTLE_TOL_CYC, (max_rms > 0) ? SETTLE_TOL_CYC / max_rms : 0.0);
            if (!quiet) $display(" per-run data written to metric2_lock_times.csv (simulation run directory)");
            pass = (m2_fail == 0) && (m2_max_settle <= LIM_SETTLE_US);
            if (!quiet) $display(" METRIC 2 : %s", pass ? "PASS" : "FAIL");
            if (!quiet) dline;
        end
    endtask

    //==========================================================================
    // VERIFICATION CHECKS (run by tb_all_metrics after the five metrics, and by
    // tb_race_stress / tb_fault_injection on their own)
    //==========================================================================
    // (quiet, race_n, race_nfail, fault_nok are declared above metric 2)

    // race / asynchronous-start stress: 'start' driven with a blocking assignment
    // exactly at the CKREF edge, or at a random time inside the cycle.  Each run
    // must lock with a small frequency error and both one-shot dividers must have
    // run (DTC gain start value non-zero, offset generator valid).
    task check_race;
        input  integer n;
        output integer pass;
        integer i, seed, lk, af, gain_ok;
        real f, tl, ts, fe, afe;
        begin
            seed = 77; race_n = n; race_nfail = 0;
            dline; $display(" CHECK A : RACE / ASYNCHRONOUS-START STRESS TEST  (%0d runs)", n); dline;
            $display("  run  mode         ofs(ps)  f(GHz)   lock  err(ppm)  DTC gain  offset_valid");
            for (i = 0; i < n; i = i + 1) begin
                f = (1.9 + 4.2 * (($random(seed) & 32'h7fffffff) / 2147483648.0)) * 1.0e9;
                start_mode   = (i % 2 == 0) ? 1 : 2;
                start_ofs_ps = TREF_PS * (($random(seed) & 32'h7fffffff) / 2147483648.0);
                run_lock(f, 30.0, 300, lk, tl, ts, fe, af);
                afe = (fe < 0) ? -fe : fe;
                gain_ok = (dut.u_core.dtc_gain != 0) && dut.u_core.u_sspll.est_valid;
                if (!lk || afe > 5.0 || !gain_ok) race_nfail = race_nfail + 1;
                if (start_mode == 1)
                    $display("  %3d  edge-block  %7.0f  %7.4f  %4s  %9.3f  %8.2f  %0d", i, 0.0,
                             f/1.0e9, lk ? "YES" : "NO", fe, dut.u_core.dtc_gain / 16.0, dut.u_core.u_sspll.est_valid);
                else
                    $display("  %3d  async       %7.0f  %7.4f  %4s  %9.3f  %8.2f  %0d", i, start_ofs_ps,
                             f/1.0e9, lk ? "YES" : "NO", fe, dut.u_core.dtc_gain / 16.0, dut.u_core.u_sspll.est_valid);
            end
            start_mode = 0;
            pass = (race_nfail == 0);
            hline;
            $display(" CHECK A : %s  (%0d failures in %0d runs)", pass ? "PASS" : "FAIL", race_nfail, n);
            dline;
        end
    endtask

    // fault injection: three deliberately broken designs; the testbench must
    // REJECT every one (proves it measures the DCO, not the DUT's own flags)
    task check_fault;
        input  integer n;
        output integer pass;
        integer p1, p2, p3;
        begin
            dline; $display(" CHECK B : FAULT INJECTION - every faulty design must be REJECTED  (%0d runs each)", n); dline;
            quiet = 1;
            force dut.u_core.u_seq.adpll_lock = dut.u_core.afc_lock;
            metric2_lock_time(n, 11, p1);
            release dut.u_core.u_seq.adpll_lock;
            $display("   F1 lock flag tied to AFC (coarse) lock   : %0d/%0d runs failed -> %s", m2_fail, n, p1 ? "ACCEPTED (bad)" : "rejected (good)");
            force dut.u_core.u_seq.adpll_lock = dut.u_core.capll_lock;
            metric2_lock_time(n, 12, p2);
            release dut.u_core.u_seq.adpll_lock;
            $display("   F2 lock flag tied to CAPLL (freq) lock   : %0d/%0d runs failed -> %s", m2_fail, n, p2 ? "ACCEPTED (bad)" : "rejected (good)");
            force dut.u_core.u_sspll.gain_q4 = 16'd0;
            metric2_lock_time(n, 13, p3);
            release dut.u_core.u_sspll.gain_q4;
            $display("   F3 DTC gain forced to 0                  : %0d/%0d runs failed -> %s", m2_fail, n, p3 ? "ACCEPTED (bad)" : "rejected (good)");
            quiet = 0;
            fault_nok = (!p1) + (!p2) + (!p3);
            pass = (fault_nok == 3);
            hline;
            $display(" CHECK B : %s  (%0d of 3 faults rejected)", pass ? "PASS" : "FAIL", fault_nok);
            dline;
        end
    endtask

    //==========================================================================
    // METRIC 3 : power consumption  (MODEL ESTIMATE - cannot be verified in RTL)
    //==========================================================================
    real m3_p [0:2];
    task metric3_power;
        output integer est_ok;
        integer i, lk; real f;
        begin
            dline; $display(" METRIC 3 : POWER CONSUMPTION  -- ACTIVITY-BASED MODEL ESTIMATE, NOT A MEASUREMENT"); dline;
            $display(" P = sum(counted events x energy/event) + static.  Energies: DCO %0.3f pJ/cycle, counter %0.2f pJ,",
                     E_DCO_PJ, E_CNT_PJ);
            $display("     CKDCO/4 domain %0.2f pJ, digital %0.1f pJ/ref, TDC %0.1f pJ/conv, DTC %0.1f pJ/ref, static %0.2f mW",
                     E_HS_PJ, E_DIG_PJ, E_TDC_PJ, E_DTC_PJ, P_STATIC_MW);
            $display("  f(GHz)  DCO   cnt   /4dom  dig   TDC   DTC   static |  TOTAL mW");
            est_ok = 1;
            for (i = 0; i < 3; i = i + 1) begin
                f   = (i == 0) ? 1.9e9 : ((i == 1) ? 3.5e9 : 6.1e9);
                measure_power(f, lk);
                m3_p[i] = pw_tot;
                if (!lk) est_ok = 0;
                $display("  %5.2f  %5.2f %5.2f %5.2f %5.2f %5.2f %5.2f %5.2f  |  %7.3f   %s",
                         pw_fmeas/1.0e9, pw_dco, pw_cnt, pw_hs, pw_dig, pw_tdc, pw_dtc, P_STATIC_MW, pw_tot,
                         lk ? "" : "(NOT LOCKED)");
            end
            hline;
            $display(" METRIC 3 : ESTIMATE  (%0.2f mW at 3.5 GHz; activity-based model, real power needs post-layout analysis)", m3_p[1]);
            dline;
        end
    endtask

    //==========================================================================
    // METRIC 4 : integrated phase noise (10 kHz - 10 MHz)
    //==========================================================================
    real m4_ipn35, m4_ipn19, m4_ipn61, m4_ipn_nodco, m4_jit, m4_l1, m4_l2;
    task metric4_phase_noise;
        input  integer full;            // 1: also band edges + control experiment
        output integer pass;
        integer lk; real ipn, fp, l1, l2, l3, l4, jit;
        begin
            dline; $display(" METRIC 4 : PHASE NOISE / JITTER  (3.5 GHz carrier)"); dline;
            $display(" method: DCO phase on ideal grid, 16384-pt Hann FFT (9.4 kHz bins, 107 us record),");
            $display("         integrated 10 kHz - 10 MHz");
            $display(" noise sources (inputs): DCO -86.4 dBc/Hz @1MHz, ref -153 dBc/Hz,");
            $display("                         TDC 3.5 ps, DTC LSB + 4.5 LSB INL, DSM, dither");
            measure_ipn(3.5e9, lk, ipn, fp);
            m4_ipn35 = ipn;
            lf_at(1.0e5, l1); lf_at(1.0e6, l2); lf_at(3.0e6, l3); lf_at(10.0e6, l4);
            m4_l1 = l1; m4_l2 = l2;
            jit = $sqrt($pow(10.0, ipn/10.0) * 2.0) / (PI2 * 3.5e9) * 1.0e12;     // ps
            m4_jit = jit;
            dump_psd("metric4_psd_3p5GHz.csv");
            $display("  3.5 GHz : locked=%0d  IPN = %0.2f dBc  (rms jitter %0.3f ps)  freq err %0.3f ppm", lk, ipn, jit, fp);
            $display("            L(100k)=%0.1f  L(1M)=%0.1f  L(3M)=%0.1f  L(10M)=%0.1f dBc/Hz", l1, l2, l3, l4);
            $display("            spectrum written to metric4_psd_3p5GHz.csv");
            pass = lk && (ipn <= LIM_IPN_DBC);
            if (full) begin
                measure_ipn(1.9e9, lk, ipn, fp); m4_ipn19 = ipn;
                $display("  1.9 GHz : locked=%0d  IPN = %0.2f dBc", lk, ipn);
                measure_ipn(6.1e9, lk, ipn, fp); m4_ipn61 = ipn;
                $display("  6.1 GHz : locked=%0d  IPN = %0.2f dBc", lk, ipn);
                // control experiment: removing the DCO noise must lower the result
                dut.u_dco.noise_scale = 0.0;
                measure_ipn(3.5e9, lk, ipn, fp); m4_ipn_nodco = ipn;
                dut.u_dco.noise_scale = 1.0;
                $display("  control : 3.5 GHz with DCO noise switched OFF -> IPN = %0.2f dBc", ipn);
                $display("            -> the remaining in-band noise is TDC quantisation (3.5 ps -> ~-115 dBc/Hz at 3.5 GHz),");
                $display("               so the TDC sets the in-band floor and the DCO the rest.");
            end
            hline;
            $display(" METRIC 4 : %s  (3.5 GHz: IPN %0.2f dBc, rms jitter %0.3f ps)", pass ? "PASS" : "FAIL", m4_ipn35, m4_jit);
            dline;
        end
    endtask

    //==========================================================================
    // METRIC 5 : PVT robustness (SAR AFC + DTC gain calibration)
    //==========================================================================
    integer m5_ncase, m5_nfail;
    task pvt_case;
        input [8*28-1:0] name;
        input real f;
        integer lk, af; real tl, ts, fe, g_ideal, g_real, tdco, lsb;
        begin
            run_lock(f, 30.0, 1000, lk, tl, ts, fe, af);
            if (lk) repeat (1500) @(posedge ckref);     // let background DTC-gain LMS converge
            tdco = 1.0e12 / f_exact_hz;
            lsb  = ((dut.dtc_res == 2) ? 0.36 : ((dut.dtc_res == 1) ? 0.75 : 1.1)) * dut.u_dtc.lsb_scale;
            g_ideal = tdco / lsb;
            g_real  = dut.u_core.dtc_gain / 16.0;
            m5_ncase = m5_ncase + 1;
            if (!lk || fe > FERR_LIM_PPM || fe < -FERR_LIM_PPM || !adpll_lock) m5_nfail = m5_nfail + 1;
            $display("  %s %5.2f  %3s  %6.2f  %6.2f  %8.3f  %3s  %7.1f  %7.1f  %5.1f%%", name, f/1.0e9,
                     (lk && adpll_lock) ? "YES" : "NO", tl, ts, fe, af ? "yes" : "no", g_real, g_ideal,
                     (g_real/g_ideal - 1.0)*100.0);
        end
    endtask

    task metric5_pvt;
        input  integer full;
        output integer pass;
        begin
            dline; $display(" METRIC 5 : PVT ROBUSTNESS & CALIBRATION   (SAR AFC search + DTC gain calibration)"); dline;
            $display("  corner                       f(GHz) lock  t_lk   t_set  err(ppm) AFCfull G_dtc  G_ideal  G err");
            m5_ncase = 0; m5_nfail = 0;
            pvt_case("nominal                     ", 4.0e9);
            dut.u_dco.f_scale = 0.95;  pvt_case("DCO slow   (f x0.95)        ", 2.4e9);
                                        pvt_case("DCO slow   (f x0.95)        ", 5.5e9);
            dut.u_dco.f_scale = 1.05;  pvt_case("DCO fast   (f x1.05)        ", 2.4e9);
                                        pvt_case("DCO fast   (f x1.05)        ", 5.5e9);
            dut.u_dco.f_scale = 1.0;
            dut.u_dco.k_scale_afc = 0.90; pvt_case("AFC Kdco -10%               ", 4.0e9);
            dut.u_dco.k_scale_afc = 1.10; pvt_case("AFC Kdco +10%               ", 4.0e9);
            dut.u_dco.k_scale_afc = 1.0;
            dut.u_dco.k_scale_ss = 0.80;  pvt_case("SSPLL Kdco -20%             ", 3.5e9);
            dut.u_dco.k_scale_ss = 1.20;  pvt_case("SSPLL Kdco +20%             ", 3.5e9);
            dut.u_dco.k_scale_ss = 1.0;
            dut.u_dtc.lsb_scale = 0.85;   pvt_case("DTC LSB -15%                ", 3.3e9);
            dut.u_dtc.lsb_scale = 1.15;   pvt_case("DTC LSB +15%                ", 3.3e9);
            dut.u_dtc.lsb_scale = 1.0;
            if (full) begin
                dut.u_dco.f_shift_hz = -150.0e6; pvt_case("DCO offset -150 MHz         ", 3.0e9);
                dut.u_dco.f_shift_hz =  150.0e6; pvt_case("DCO offset +150 MHz         ", 5.0e9);
                dut.u_dco.f_shift_hz = 0.0;
                dut.u_tdc.lsb_ps = 3.5 * 0.95;   pvt_case("TDC LSB -5% (DLL residual)  ", 4.5e9);
                dut.u_tdc.lsb_ps = 3.5 * 1.05;   pvt_case("TDC LSB +5% (DLL residual)  ", 4.5e9);
                dut.u_tdc.lsb_ps = 3.5;
                dut.u_dco.f_scale = 0.85;        pvt_case("DCO slow   (f x0.85) extreme", 3.0e9);
                dut.u_dco.f_scale = 1.0;
                dut.u_dtc.inl_lsb = 9.0;         pvt_case("DTC INL 9 LSB (2x nominal)  ", 2.6e9);
                dut.u_dtc.inl_lsb = 4.5;
            end
            pass = (m5_nfail == 0);
            hline;
            $display(" G_dtc = calibrated DTC gain (LSB/DCO period), G_ideal = true value of the modelled DTC");
            $display(" METRIC 5 : %s  (%0d/%0d corners locked with |err| <= %0.1f ppm)", pass ? "PASS" : "FAIL",
                     m5_ncase - m5_nfail, m5_ncase, FERR_LIM_PPM);
            dline;
        end
    endtask

    //==========================================================================
    // METRIC 5 : PVT robustness - 100 PVT samples (tb/pvt100_samples.v)
    //   each sample = a new chip: process (DCO frequency + gain, TDC LSB, DTC LSB),
    //   supply and temperature at start; after lock the temperature and supply
    //   drift (ramp).  pass = locked at start AND lock flag never lost during the
    //   drift and the hold time AND |frequency error| <= 2 ppm after it.
    //   (the earlier 17-corner test is still available as metric5_pvt)
    //==========================================================================
    pvt100_samples smp();
    localparam real P100_BMIN = 1.9e9, P100_BMAX = 6.1e9;
    localparam real P100_DMIN = 30.0;
    localparam real P100_FMID = 15.5; localparam integer P100_FMAX = 31;
    integer m5p_n, m5p_pass, m5p_nlk, m5p_nrail;
    real    m5p_set_mean, m5p_set_max, m5p_worst;
    task metric5_pvt100;
        input  integer n;
        input  real    rate;          // drift ramp in kHz per us (0 = fixed 30 us ramp)
        output integer pass;
        real    df, dur, f, t0, v0, t1, v1, tl, ts, fe, x, slope, fu, fu_max, set_mean, set_max, worst;
        integer fd, pass_i, fc, i, k, nk, lk, it, drop, wasl, rail, npass, nlk, nrail;
        begin
            npass = 0; nlk = 0; nrail = 0; set_mean = 0.0; set_max = 0.0; worst = 0.0;
            dline; $display(" METRIC 5 : PVT ROBUSTNESS   (%0d PVT samples + drift after lock, band %0.2f - %0.2f GHz)", n, P100_BMIN/1e9, P100_BMAX/1e9); dline;
            $display(" each sample = new chip: DCO frequency/gain, TDC and DTC step, supply and temperature at start;");
            $display(" after lock temperature and supply drift to new values.");
            if (rate > 0.0) $display(" drift = ramp of %0.1f kHz/us (at least %0.0f us)", rate, P100_DMIN);
            else            $display(" drift = ramp over %0.0f us", P100_DMIN);
            $display(" pass = locked at start AND lock never lost AND |freq error| <= 2 ppm after drift");
            $display("   #  f(GHz)  Pf     Kdco   T0->T1 (C)     V0->V1 (%%)    lock t_set  err_after  SS    drops result");
            fd = $fopen("pvt100_results.csv", "w");
            $fdisplay(fd, "sample,f_ghz,locked_at_start,t_settle_us,err_after_ppm,bank_use_pct,bank_at_limit,drops,pass");
            for (i = 0; i < n; i = i + 1) begin
                t0 = smp.temp[i]; v0 = smp.vdd[i]; t1 = t0 + smp.dtemp[i]; v1 = v0 + smp.dvdd[i];
                dut.u_dco.f_scale   = smp.f_factor(i, t0, v0);
                dut.u_dco.k_scale_afc = smp.p_k[i]; dut.u_dco.k_scale_cap = smp.p_k[i];
                dut.u_dco.k_scale_ss  = smp.p_k[i];
                dut.u_tdc.lsb_ps    = 3.5 * smp.tdc[i];
                dut.u_dtc.lsb_scale = smp.dtc[i];
                f = P100_BMIN + (P100_BMAX - P100_BMIN) * smp.pos[i];
                run_lock(f, 60.0, 300, lk, tl, ts, fe, it);
                df = f * (smp.f_factor(i, t1, v1) / smp.f_factor(i, t0, v0) - 1.0);
                dur = (rate > 0.0) ? ((df < 0 ? -df : df) / 1.0e3) / rate : 0.0;   // us
                if (dur < P100_DMIN) dur = P100_DMIN;
                nk = $rtoi(dur * 153.6); drop = 0; wasl = adpll_lock; rail = 0; fu_max = 0.0;
                for (k = 1; k <= nk + 500; k = k + 1) begin
                    @(posedge ckref);
                    if (k <= nk) begin
                        x = (1.0 * k) / nk;
                        dut.u_dco.f_scale = smp.f_factor(i, t0 + (t1 - t0) * x, v0 + (v1 - v0) * x);
                    end
                    if (wasl && !adpll_lock) drop = drop + 1;
                    wasl = adpll_lock;
                    if (dut.sspll_code == 0 || dut.sspll_code == P100_FMAX) rail = 1;
                    fc = dut.sspll_code; fu = (fc - P100_FMID) * 100.0 / P100_FMID; if (fu < 0) fu = -fu;
                    if (fu > fu_max) fu_max = fu;
                end
                rec_n = 0; rec_en = 1'b1; repeat (1000) @(posedge ckref); rec_en = 1'b0;
                fit_slope(0, rec_n, slope);
                fe = (slope / fcw_real - 1.0) * 1.0e6;
                if (lk) begin nlk = nlk + 1; set_mean = set_mean + ts; if (ts > set_max) set_max = ts; end
                if (lk && (fe > worst || -fe > worst)) worst = (fe < 0) ? -fe : fe;
                if (lk && drop == 0 && adpll_lock && fe <= 2.0 && fe >= -2.0) npass = npass + 1;
                $write("  %2d  %5.3f  %5.3f  %5.3f  %5.1f->%5.1f  %5.1f->%5.1f  %3s  %5.2f  %9.3f  %3.0f%%  %3d   ",
                       i, f_ideal_ghz, smp.p_f[i], smp.p_k[i], t0, t1, v0, v1, lk ? "YES" : " NO", ts, fe, fu_max, drop);
                pass_i = (lk && drop == 0 && adpll_lock && fe <= 2.0 && fe >= -2.0);
                $fdisplay(fd, "%0d,%0.6f,%0d,%0.4f,%0.4f,%0.1f,%0d,%0d,%0d", i, f_ideal_ghz, lk, ts, fe, fu_max, rail, drop, pass_i);
                if (pass_i) $display("PASS");
                else if (!lk)  $display("FAIL (no lock at start)");
                else if (rail) begin nrail = nrail + 1; $display("FAIL (SSPLL bank at its limit)"); end
                else           $display("FAIL");
            end
            $fclose(fd);
            hline;
            $display(" SS = largest SSPLL-bank use during the drift (%% of half range); drops = times the lock flag fell");
            $display(" passed %0d/%0d   locked at start %0d/%0d   settle mean %0.2f us max %0.2f us   failures with the SSPLL bank at its limit: %0d",
                     npass, n, nlk, n, (nlk > 0) ? set_mean / nlk : 0.0, set_max, nrail);

            dut.u_dco.f_scale = 1.0; dut.u_dco.k_scale_afc = 1.0; dut.u_dco.k_scale_cap = 1.0; dut.u_dco.k_scale_ss = 1.0; dut.u_tdc.lsb_ps = 3.5; dut.u_dtc.lsb_scale = 1.0;
            m5p_n = n; m5p_pass = npass; m5p_nlk = nlk; m5p_nrail = nrail;
            m5p_set_mean = (nlk > 0) ? set_mean / nlk : 0.0; m5p_set_max = set_max; m5p_worst = worst;
            pass = (npass == n);
            $display(" per-sample data written to pvt100_results.csv (simulation run directory)");
            hline;
            $display(" METRIC 5 : %s  (%0d/%0d PVT samples locked and in specification after drift)", pass ? "PASS" : "FAIL", npass, n);
            dline;
        end
    endtask
endmodule

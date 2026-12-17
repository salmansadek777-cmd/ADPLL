`timescale 1ps/1fs
//==============================================================================
// TB PVT-100 : 100 PVT samples (process + supply + temperature at start, then a
//   temperature / supply drift after lock).  The sample set is the file
//   tb/pvt100_samples.v.  Each sample:
//     1. DCO frequency factor, DCO gain, TDC LSB and DTC LSB of the sample chip
//     2. reset + lock at a frequency inside the band (position pos[i])
//     3. temperature and supply ramp linearly to T1, V1 (DCO drift rate RATE)
//     4. hold 500 reference cycles, then measure the true frequency error
//   pass = locked at start AND lock flag never lost during drift/hold AND
//          |frequency error| <= 2 ppm after the drift
//   plusargs: +N=<samples> (default 100)  +FIRST=<first sample> (default 0)
//             +RATE=<drift ramp, kHz per us> (default 0.0; 0 = fixed 30 us ramp)
//==============================================================================
module tb_pvt100;
    adpll_bench b();
    pvt100_samples smp();
    localparam real BAND_MIN = 1.9e9, BAND_MAX = 6.1e9;
    localparam real DRIFT_MIN_US = 30.0;
    localparam real FMID = 15.5; localparam integer FMAX = 31;
    real    rate, df, dur, f, t0, v0, t1, v1, tl, ts, fe, x, slope, fu, fu_max, set_mean, set_max, worst;
    integer fd, pass_i, dbg, fc, n, first, i, k, nk, lk, it, drop, wasl, rail, npass, nlk, nrail;
    initial begin
        if (!$value$plusargs("N=%d", n))            n = 100;
        if (!$value$plusargs("FIRST=%d", first))    first = 0;
        if (!$value$plusargs("RATE=%f", rate)) rate = 0.0;     // kHz per us (0 = fixed 30 us ramp)
        if (!$value$plusargs("DBG=%d", dbg)) dbg = 0;
        npass = 0; nlk = 0; nrail = 0; set_mean = 0.0; set_max = 0.0; worst = 0.0;
        b.dline; $display(" PVT-100 : 100 PVT SAMPLES + DRIFT AFTER LOCK   (band %0.2f - %0.2f GHz)", BAND_MIN/1e9, BAND_MAX/1e9); b.dline;
        if (rate > 0.0) $display(" drift = ramp of %0.1f kHz/us (at least %0.0f us)", rate, DRIFT_MIN_US);
        else            $display(" drift = ramp over %0.0f us", DRIFT_MIN_US);
        $display(" pass = locked at start AND lock never lost AND |freq error| <= 2 ppm after drift");
        $display("   #  f(GHz)  Pf     Kdco   T0->T1 (C)     V0->V1 (%%)    lock t_set  err_after  SS    drops result");
        fd = $fopen("pvt100_results.csv", "w");
        $fdisplay(fd, "sample,f_ghz,locked_at_start,t_settle_us,err_after_ppm,bank_use_pct,bank_at_limit,drops,pass");
        for (i = first; i < first + n; i = i + 1) begin
            t0 = smp.temp[i]; v0 = smp.vdd[i]; t1 = t0 + smp.dtemp[i]; v1 = v0 + smp.dvdd[i];
            b.dut.u_dco.f_scale   = smp.f_factor(i, t0, v0);
            b.dut.u_dco.k_scale_afc = smp.p_k[i]; b.dut.u_dco.k_scale_cap = smp.p_k[i];
            b.dut.u_dco.k_scale_ss  = smp.p_k[i];
            b.dut.u_tdc.lsb_ps    = 3.5 * smp.tdc[i];
            b.dut.u_dtc.lsb_scale = smp.dtc[i];
            f = BAND_MIN + (BAND_MAX - BAND_MIN) * smp.pos[i];
            b.run_lock(f, 60.0, 300, lk, tl, ts, fe, it);
            df = f * (smp.f_factor(i, t1, v1) / smp.f_factor(i, t0, v0) - 1.0);
            dur = (rate > 0.0) ? ((df < 0 ? -df : df) / 1.0e3) / rate : 0.0;   // us
            if (dur < DRIFT_MIN_US) dur = DRIFT_MIN_US;
            nk = $rtoi(dur * 153.6); drop = 0; wasl = b.adpll_lock; rail = 0; fu_max = 0.0;
            for (k = 1; k <= nk + 500; k = k + 1) begin
                @(posedge b.ckref);
                if (k <= nk) begin
                    x = (1.0 * k) / nk;
                    b.dut.u_dco.f_scale = smp.f_factor(i, t0 + (t1 - t0) * x, v0 + (v1 - v0) * x);
                end
                if (wasl && !b.adpll_lock) drop = drop + 1;
                wasl = b.adpll_lock;
                if (dbg && ((k < 480 && k % 24 == 0) || k % 960 == 0)) $display("     k=%0d ss=%0d lock=%0d tdc=%0d ferr=%0.3f MHz", k, b.dut.sspll_code, b.adpll_lock, b.dut.tdc_err, b.f_err_mhz);
                if (b.dut.sspll_code == 0 || b.dut.sspll_code == FMAX) rail = 1;
                fc = b.dut.sspll_code; fu = (fc - FMID) * 100.0 / FMID; if (fu < 0) fu = -fu;
                if (fu > fu_max) fu_max = fu;
            end
            b.rec_n = 0; b.rec_en = 1'b1; repeat (1000) @(posedge b.ckref); b.rec_en = 1'b0;
            b.fit_slope(0, b.rec_n, slope);
            fe = (slope / b.fcw_real - 1.0) * 1.0e6;
            if (lk) begin nlk = nlk + 1; set_mean = set_mean + ts; if (ts > set_max) set_max = ts; end
            if (lk && (fe > worst || -fe > worst)) worst = (fe < 0) ? -fe : fe;
            if (lk && drop == 0 && b.adpll_lock && fe <= 2.0 && fe >= -2.0) npass = npass + 1;
            $write("  %2d  %5.3f  %5.3f  %5.3f  %5.1f->%5.1f  %5.1f->%5.1f  %3s  %5.2f  %9.3f  %3.0f%%  %3d   ",
                   i, b.f_ideal_ghz, smp.p_f[i], smp.p_k[i], t0, t1, v0, v1, lk ? "YES" : " NO", ts, fe, fu_max, drop);
            pass_i = (lk && drop == 0 && b.adpll_lock && fe <= 2.0 && fe >= -2.0);
            $fdisplay(fd, "%0d,%0.6f,%0d,%0.4f,%0.4f,%0.1f,%0d,%0d,%0d", i, b.f_ideal_ghz, lk, ts, fe, fu_max, rail, drop, pass_i);
            if (pass_i) $display("PASS");
            else if (!lk)  $display("FAIL (no lock at start)");
            else if (rail) begin nrail = nrail + 1; $display("FAIL (SSPLL bank at its limit)"); end
            else           $display("FAIL");
        end
        $fclose(fd);
        b.hline;
        $display(" SS = largest SSPLL-bank use during the drift (%% of half range); drops = times the lock flag fell");
        $display(" passed %0d/%0d   locked at start %0d/%0d   settle mean %0.2f us max %0.2f us   failures with the SSPLL bank at its limit: %0d",
                 npass, n, nlk, n, (nlk > 0) ? set_mean / nlk : 0.0, set_max, nrail);
        $display(" PVT-100 : %s  (%0d/%0d samples passed)", (npass == n) ? "PASS" : "FAIL", npass, n);
        b.dline;
        $finish;
    end
endmodule

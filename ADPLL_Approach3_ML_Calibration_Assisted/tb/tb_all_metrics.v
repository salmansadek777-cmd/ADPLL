`timescale 1ps/1fs
//==============================================================================
// TB ALL METRICS : one "run all" prints every result of the design:
//   METRIC 1 tuning range, METRIC 2 locking/settling time, METRIC 3 power
//   (model estimate), METRIC 4 phase noise/jitter, METRIC 5 PVT robustness
//   (100 samples + drift), CHECK A race/asynchronous-start stress, CHECK B
//   fault injection, then one SUMMARY table.
//   plusargs: +N=<random frequencies for metric 2> (default 200)
//             +FULL=1  band-edge phase noise, DCO-noise control, PVT with ML layer OFF (default 1)
//             +CHECKS=1 run checks A and B (default 1)
//             +NRACE=<runs for check A> (default 40), +NFAULT=<runs per fault> (default 20)
//             +DRIFT_US=<drift ramp time in metric 5> (default 30)
//==============================================================================
module tb_all_metrics;
    adpll_bench b();
    integer p1, p2, p3, p4, p5, pa, pb, n, full, checks, nrace, nfault, nfail, nver, dus;
    real s_mean_settle, s_max_settle, s_mean_lock, s_max_lock;
    integer s_n, s_fail;
    initial begin
        if (!$value$plusargs("N=%d", n))           n = 200;
        if (!$value$plusargs("FULL=%d", full))     full = 1;
        if (!$value$plusargs("CHECKS=%d", checks)) checks = 1;
        if (!$value$plusargs("NRACE=%d", nrace))   nrace = 40;
        if (!$value$plusargs("NFAULT=%d", nfault)) nfault = 20;
        if ($value$plusargs("DRIFT_US=%d", dus))   b.drift_us = dus;
        #1000;
        b.dline;
        $display("  ML-ASSISTED SELF-ADAPTIVE ADPLL (1.8 - 3.4 GHz, 100 MHz reference) - ALL RESULTS");
        $display("  every number below is measured by the testbench from simulated DCO edges,");
        $display("  not taken from DUT status flags");
        $display("  order: METRIC 1..5, CHECK A (race), CHECK B (fault injection), SUMMARY");
        b.dline;
        b.metric1_tuning_range(17, p1);
        b.metric2_lock_time(n, 2026, p2);
        s_n = b.m2_n; s_fail = b.m2_fail; s_mean_settle = b.m2_mean_settle; s_max_settle = b.m2_max_settle;
        s_mean_lock = b.m2_mean_lock; s_max_lock = b.m2_max_lock;
        b.metric3_power(p3);
        b.metric4_phase_noise(full, p4);
        b.metric5_pvt(full, p5);
        pa = 1; pb = 1;
        if (checks) begin
            b.check_race(nrace, pa);
            b.check_fault(nfault, pb);
        end

        nfail = (p1 ? 0 : 1) + (p2 ? 0 : 1) + (p4 ? 0 : 1) + (p5 ? 0 : 1);
        nver  = checks ? ((pa ? 0 : 1) + (pb ? 0 : 1)) : 0;
        $display("");
        b.dline;
        $display("                         SUMMARY  -  SIMULATED RESULTS");
        b.dline;
        $display(" metric                 result                                          status");
        b.hline;
        $display(" 1 tuning range         %0.2f-%0.2f GHz closed loop, %0d/%0d locked          %s",
                 1.8, 3.4, b.m1_nlock, b.m1_npts, p1 ? "PASS" : "FAIL");
        $display("                        DCO open loop %0.3f-%0.3f GHz", b.m1_dco_min_ghz, b.m1_dco_max_ghz);
        $display(" 2 lock/settling        %0d/%0d locked, settle mean %0.2f us, max %0.2f us %s",
                 s_n - s_fail, s_n, s_mean_settle, s_max_settle, p2 ? "PASS" : "FAIL");
        $display("                        lock flag mean %0.2f us, max %0.2f us", s_mean_lock, s_max_lock);
        $display(" 3 power @ 2.4 GHz      %0.2f mW (1.8 GHz: %0.2f, 3.4 GHz: %0.2f)         ESTIMATE*",
                 b.m3_p[1], b.m3_p[0], b.m3_p[2]);
        $display("                        ML layer %0.2f mW + PVT sensors %0.2f mW included", b.m3_ml, b.P_SENS_MW);
        $display(" 4 integrated PN        %0.2f dBc / %0.3f ps rms jitter @2.4 GHz        %s",
                 b.m4_ipn, b.m4_jit, p4 ? "PASS" : "FAIL");
        $display("   L(100k) / L(1M)      %0.1f / %0.1f dBc/Hz  (10k-10M integration)", b.m4_l1, b.m4_l2);
        if (full)
        $display("   IPN at band edges    1.8 GHz %0.2f, 3.4 GHz %0.2f dBc", b.m4_ipn_lo, b.m4_ipn_hi);
        $display(" 5 PVT robustness       %0d/%0d samples in spec after drift              %s",
                 b.m5_pass, b.m5_n, p5 ? "PASS" : "FAIL");
        $display("                        cold-start settle mean %0.2f us, max %0.2f us", b.m5_set_mean, b.m5_set_max);
        $display("                        %0d hitless recalibrations, %0d relocks", b.m5_recal_tot, b.m5_relock_tot);
        if (full)
        $display("                        background ML layer OFF: %0d/100 samples in spec", b.m5_off_pass);
        b.hline;
        if (checks) begin
        $display(" A race / async start   %0d/%0d runs locked correctly                     %s",
                 b.race_n - b.race_nfail, b.race_n, pa ? "PASS" : "FAIL");
        $display(" B fault injection      %0d/3 faulty designs rejected                     %s",
                 b.fault_nok, pb ? "PASS" : "FAIL");
        b.hline;
        end
        $display(" * power is an activity-based model estimate; it cannot be measured in RTL simulation.");
        $display(" * DCO/TDC/PVT sensors/reference are behavioural models.");
        $display(" OVERALL: %0d of 4 verifiable metrics FAILED  ->  %0s", nfail, (nfail == 0) ? "ALL VERIFIABLE METRICS MET" : "NOT ALL METRICS MET");
        if (checks)
        $display("          %0d of 2 verification checks FAILED  ->  %0s", nver, (nver == 0) ? "TESTBENCH CHECKS PASSED" : "CHECK THE TESTBENCH");
        b.dline;
        $finish;
    end
endmodule

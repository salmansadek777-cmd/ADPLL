#==============================================================================
# create_project.tcl  -  builds the Vivado project for the ML-assisted
#                        self-adaptive ADPLL (1.8 - 3.4 GHz, 100 MHz reference)
# Usage (Vivado Tcl console):   cd <path-to-unzipped-folder>
#                               source scripts/create_project.tcl
# Creates one simulation set per testbench; pick one with
#   current_fileset -simset sim_m2   (or right-click it in Sources > "Make Active")
#==============================================================================
set root [file normalize [file join [file dirname [info script]] ..]]
set proj_dir [file join $root vivado_proj]

# Any installed 7-series part works; the part only matters for synthesising
# the digital core (simulation does not depend on it).
set part xc7a100tcsg324-1

create_project adpll_ml $proj_dir -part $part -force
set_property target_language Verilog [current_project]
set_property simulator_language Verilog [current_project]

# ---------------- design sources (synthesisable digital core incl. ML engines)
set rtl_files [lsort [glob [file join $root rtl *.v]]]
add_files -fileset sources_1 $rtl_files
set_property top adpll_core [get_filesets sources_1]
# adpll_core exposes debug ports to the testbench, so synthesise it
# out-of-context: this gives utilisation/timing of the core.
set_property -name {STEPS.SYNTH_DESIGN.ARGS.MORE OPTIONS} -value {-mode out_of_context} -objects [get_runs synth_1]

# ---------------- simulation sets
set model_files [lsort [glob [file join $root models *.v]]]
set bench   [file join $root tb adpll_bench.v]
set samples [file join $root tb pvt100_samples.v]

proc make_simset {name top plusargs} {
    global model_files bench samples root
    if {[llength [get_filesets -quiet $name]] == 0} { create_fileset -simset $name }
    set fs [get_filesets $name]
    add_files -fileset $fs $model_files
    add_files -fileset $fs $bench
    add_files -fileset $fs $samples
    add_files -fileset $fs [file join $root tb $top.v]
    set_property top $top $fs
    set_property top_lib xil_defaultlib $fs
    # do not auto-run 1000 ns: the user types "run all" in the Tcl console
    set_property -name {xsim.simulate.runtime} -value {0ns} -objects $fs
    set_property -name {xsim.simulate.log_all_signals} -value {false} -objects $fs
    if {$plusargs ne ""} {
        set_property -name {xsim.simulate.xsim.more_options} -value $plusargs -objects $fs
    }
}

make_simset sim_1     tb_all_metrics     {-testplusarg N=200 -testplusarg FULL=1}
make_simset sim_m1    tb_m1_tuning_range {-testplusarg NPTS=17}
make_simset sim_m2    tb_m2_lock_time    {-testplusarg N=500 -testplusarg SEED=2026}
make_simset sim_m3    tb_m3_power        {}
make_simset sim_m4    tb_m4_phase_noise  {}
make_simset sim_m5    tb_m5_pvt          {-testplusarg FULL=1}
make_simset sim_wave  tb_lock_waveform   {-testplusarg FGHZ_X1000=2400}
make_simset sim_race  tb_race_stress     {-testplusarg N=40}
make_simset sim_fault tb_fault_injection {-testplusarg N=20}

# sim_wave: add the marked signals and run automatically after launch_simulation.
# An absolute path is used because Vivado's working directory is usually not the
# package folder when the project is reopened later.
set_property -name {xsim.simulate.tcl.post} \
    -value [file join $root scripts wave_lock.tcl] -objects [get_filesets sim_wave]

current_fileset -simset [get_filesets sim_1]
update_compile_order -fileset sources_1
puts ""
puts "Project created in $proj_dir"
puts "Simulation sets: sim_1 (ALL METRICS), sim_m1..sim_m5 (one metric each; sim_m5 = 100 PVT samples with ML layer on AND off), sim_wave (lock waveform, signals added automatically), sim_race (start/reset race stress), sim_fault (fault injection - must be rejected)"
puts "Next:  launch_simulation   then   run all"

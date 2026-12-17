#==============================================================================
# wave_lock.tcl - clean lock waveform for simulation set sim_wave
# Projects made by create_project.tcl run this script automatically after
#   current_fileset -simset sim_wave ; launch_simulation
# To run it by hand from any working directory:
#   source [file join [file dirname [get_property DIRECTORY [current_project]]] scripts wave_lock.tcl]
#
# Rows (top to bottom), read them like a counter waveform - each event causes the next:
#   rst_n, start  ->  step / step_name (1..7 = A..G)  ->  coarse_tuned, freq_locked,
#   phase_locked, adpll_locked (staircase of "done" flags)  ->  f_err_khz, phase_err_ps
#   (analog: the frequency error and the phase error settle to ~0)
# A numbered marker is placed at every event listed in lock_events.txt.
#==============================================================================
set t /tb_lock_waveform

proc wl_try {cmd} { catch {uplevel 1 $cmd} }

# start from an empty wave window: remove every row Vivado added by default
# (if that is not possible, open a fresh wave configuration instead)
if {[catch {remove_wave [get_waves *]}]} {
    wl_try {create_wave_config lock_waveform}
}

add_wave_divider "inputs"
add_wave $t/rst_n $t/start
add_wave_divider "lock sequence step"
add_wave -radix unsigned $t/step
if {[catch {add_wave -radix ascii $t/step_name}]} { add_wave $t/step_name }
add_wave_divider "done flags (rise in this order)"
add_wave $t/coarse_tuned $t/freq_locked $t/phase_locked $t/adpll_locked
add_wave_divider "result"
# "dec" = signed decimal in Vivado
foreach s {f_err_khz phase_err_ps} {
    if {[catch {add_wave -radix dec $t/$s}]} { add_wave $t/$s }
}

# analog style for the two result rows (Waveform Style > Analog by hand if needed)
foreach s {f_err_khz phase_err_ps} {
    wl_try "set_property DISPLAY_STYLE analog \[get_waves $s\]"
    wl_try "set_property WAVEFORM_STYLE analog \[get_waves $s\]"
    wl_try "set_property ANALOG_HEIGHT 80 \[get_waves $s\]"
}

catch {run all}   ;# does nothing if the simulation has already finished

# one marker per event (file written by the testbench in the simulation folder)
if {![catch {open lock_events.txt r} fh]} {
    set k 0
    while {[gets $fh line] >= 0} {
        incr k
        set tns [lindex $line 0]
        if {[catch {add_wave_marker -name "$k" $tns ns}]} { catch {add_wave_marker $tns ns} }
    }
    close $fh
    puts "wave_lock.tcl: $k event markers added (numbers match the event table above)"
}
puts "wave_lock.tcl: use View > Zoom Fit, then zoom to 0 - 1 us (with +DRIFT=1 the recalibrations are at about 23 and 43 us)"

#==============================================================================
# run_metric.tcl - helper procs for the Vivado Tcl console (after create_project)
#   source [file join [file dirname [get_property DIRECTORY [current_project]]] scripts run_metric.tcl]
#   run_sim sim_m4          ;# makes sim_m4 active, compiles, runs to the end
#   run_every_tb            ;# every separate testbench, one after another:
#                           ;# sim_m1 .. sim_m5, sim_race, sim_fault
#   (sim_1 alone already prints all of them plus the summary after "run all")
#==============================================================================
proc run_sim {simset} {
    catch {close_sim -force -quiet}
    current_fileset -simset [get_filesets $simset]
    launch_simulation -simset $simset
    run all
}
proc run_every_tb {} {
    foreach s {sim_m1 sim_m2 sim_m3 sim_m4 sim_m5 sim_race sim_fault} { run_sim $s }
    puts "run_every_tb: done - scroll up in the Tcl console, or open each simset's simulate.log"
}
# old name kept so earlier notes still work
proc run_every_metric {} { run_every_tb }

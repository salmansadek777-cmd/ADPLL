#==============================================================================
# add_pvt100_to_simsets.tcl - for a project made BEFORE the 100-sample metric 5:
# adds tb/pvt100_samples.v to every simulation set that uses tb/adpll_bench.v
# (adpll_bench.v now instantiates the 100 PVT samples, so all sets need it).
# Use (Vivado Tcl console, project open):
#   source [file join [file dirname [get_property DIRECTORY [current_project]]] scripts add_pvt100_to_simsets.tcl]
#==============================================================================
set root [file normalize [file join [get_property DIRECTORY [current_project]] ..]]
set smp  [file join $root tb pvt100_samples.v]
foreach fs [get_filesets -filter {FILESET_TYPE == SimulationSrcs}] {
    set files [get_files -quiet -of_objects $fs]
    if {[lsearch -glob $files *adpll_bench.v] >= 0 && [lsearch -glob $files *pvt100_samples.v] < 0} {
        add_files -fileset $fs $smp
        puts "added pvt100_samples.v to $fs"
    }
}
current_fileset -simset [get_filesets sim_1]
puts "done - sim_1 is active. Next:  launch_simulation   then   run all"

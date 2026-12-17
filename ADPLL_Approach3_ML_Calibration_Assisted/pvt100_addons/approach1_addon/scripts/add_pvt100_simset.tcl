#==============================================================================
# add_pvt100_simset.tcl - adds simulation set sim_pvt100 (100 PVT samples +
# drift after lock) to the project made by scripts/create_project.tcl.
# Use (Vivado Tcl console, project open):
#   source [file join [file dirname [get_property DIRECTORY [current_project]]] scripts add_pvt100_simset.tcl]
# then:  current_fileset -simset sim_pvt100 ; launch_simulation ; run all
#==============================================================================
set root [file normalize [file join [get_property DIRECTORY [current_project]] ..]]
if {[llength [get_filesets -quiet sim_pvt100]] == 0} { create_fileset -simset sim_pvt100 }
set fs [get_filesets sim_pvt100]
add_files -fileset $fs [lsort [glob [file join $root models *.v]]]
add_files -fileset $fs [file join $root tb adpll_bench.v]
add_files -fileset $fs [file join $root tb pvt100_samples.v]
add_files -fileset $fs [file join $root tb tb_pvt100.v]
set_property top tb_pvt100 $fs
set_property top_lib xil_defaultlib $fs
set_property -name {xsim.simulate.runtime} -value {0ns} -objects $fs
set_property -name {xsim.simulate.log_all_signals} -value {false} -objects $fs
current_fileset -simset $fs
puts "sim_pvt100 added and made active.  Next:  launch_simulation   then   run all"

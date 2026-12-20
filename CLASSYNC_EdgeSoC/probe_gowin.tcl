set root [file dirname [file normalize [info script]]]
file mkdir $root/build/gowin
cd $root/build/gowin
file copy -force $root/sw/core0.mem $root/sw/core1.mem .
set_device GW1NR-LV9QN88PC6/I5
set_option -verilog_std sysv2017
set_option -synthesis_tool gowinsynthesis
set_option -top_module iot_ai_edgesoc
add_file $root/src/edgesoc_pkg.sv
foreach f [lsort [glob $root/src/*.sv]] {
    if {[file tail $f] ne "edgesoc_pkg.sv"} { add_file $f }
}
run syn

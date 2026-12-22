set root [file dirname [file normalize [info script]]]
set output $root/build
file mkdir $output
cd $output
set_device GW1NR-LV9QN88PC6/I5
set_option -top_module scheduler_lab
set_option -output_base_name scheduler_lab
add_file $root/../rtl/priority_events.v
add_file $root/../rtl/uart.v
add_file $root/scheduler_lab.v
add_file $root/scheduler_lab.cst
add_file $root/scheduler_lab.sdc
run all

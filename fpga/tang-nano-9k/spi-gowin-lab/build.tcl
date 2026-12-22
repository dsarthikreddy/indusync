set root [file dirname [file normalize [info script]]]
file mkdir $root/build
cd $root/build
set_device GW1NR-LV9QN88PC6/I5
set_option -verilog_std sysv2017
set_option -top_module spi_only
set_option -output_base_name SpiOnly
add_file $root/spi_only.v
add_file $root/spi_master.sv
add_file $root/spi_only.cst
add_file $root/spi_only.sdc
run all

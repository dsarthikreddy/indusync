set root [file dirname [file normalize [info script]]]
set out $root/build/dashboard-preview
file mkdir $out
cd $out
set_device GW1NR-LV9QN88PC6/I5
set_option -verilog_std sysv2017
set_option -top_module dashboard_preview
set_option -output_base_name dashboard_preview
add_file $root/rtl/dashboard_video.sv
add_file $root/rtl/dashboard_preview.sv
set target [open dashboard_preview.cst w]
set pins [open $root/rtl/tang_nano_9k.cst r]
foreach line [split [read $pins] "\n"] {
    if {[string match {*"clk"*} $line] || [string match {*"s1_n"*} $line]} { puts $target $line }
}
close $pins
set hdmi [open $root/rtl/tang_nano_9k_hdmi.cst r]
puts $target [read $hdmi]
close $hdmi
close $target
add_file $out/dashboard_preview.cst
set timing [open dashboard_preview.sdc w]
puts $timing {create_clock -name clk -period 37.037 [get_ports {clk}]}
set sdc [open $root/rtl/dashboard_video.sdc r]
set constraints [string map {"room/video/" "video/" "clk compact_clk" "clk"} [read $sdc]]
close $sdc
puts $timing $constraints
close $timing
add_file $out/dashboard_preview.sdc
run all

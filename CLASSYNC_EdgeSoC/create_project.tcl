# create_project.tcl - builds the IoT-AI EdgeSoC platform project in Vivado and runs the main simulation.
# Vivado > Tcl Console:   cd C:/IoT_AI_EdgeSoC     then     source create_project.tcl
# No FPGA board is needed. 8 simulation sets are created; switch with  Sources > Simulation Sources > (right-click) Make Active.
create_project iot_ai_edgesoc ./vivado_project -part xc7a100tcsg324-1 -force
add_files -norecurse [glob ./src/*.sv]
add_files -norecurse [glob ./src/*.svh]
add_files -norecurse [list ./src/core0.mem ./src/core1.mem]
set_property include_dirs [list [file normalize ./src]] [current_fileset]
set_property top iot_ai_edgesoc [current_fileset]
proc add_sim {name top files} {
  if {[llength [get_filesets -quiet $name]] == 0} { create_fileset -simset $name }
  add_files -fileset $name -norecurse $files
  set_property top $top [get_filesets $name]
  set_property include_dirs [list [file normalize ./src] [file normalize ./sim]] [get_filesets $name]
  set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets $name]
}
add_sim sim_1        tb_iot_ai_edgesoc        [list ./sim/tb_iot_ai_edgesoc.sv]
add_sim sim_room     tb_smart_room_controller [list ./sim/tb_smart_room_controller.sv]
add_sim sim_takeover tb_esp32_takeover        [list ./sim/rc522_model.sv ./sim/tb_esp32_takeover.sv]
add_sim sim_security tb_security              [list ./sim/sha256_ref.svh ./sim/tb_security.sv]
add_sim sim_cpu      tb_cpu_cluster           [list ./sim/sha256_ref.svh ./sim/tb_cpu_cluster.sv ./sw/selftest.mem ./sw/illegal.mem ./sw/selftest_expected.mem]
add_sim sim_can      tb_can                   [list ./sim/tb_can.sv]
add_sim sim_links    tb_links                 [list ./sim/tb_links.sv]
add_sim sim_platform tb_platform              [list ./sim/sha256_ref.svh ./sim/rc522_model.sv ./sim/ssd1306_model.sv ./sim/tb_platform.sv]
update_compile_order -fileset sources_1
foreach s {sim_1 sim_room sim_takeover sim_security sim_cpu sim_can sim_links sim_platform} { update_compile_order -fileset $s }
current_fileset -simset [get_filesets sim_1]
launch_simulation

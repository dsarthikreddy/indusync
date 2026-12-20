cd [file dirname [file normalize [info script]]]
open_project SmartRoom.gprj
set_option -synthesis_tool gowinsynthesis
set_option -top_module smartroom
run all

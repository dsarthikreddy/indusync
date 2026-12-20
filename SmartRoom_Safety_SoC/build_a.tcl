cd [file dirname [file normalize [info script]]]
open_project build_a.gprj
set_option -synthesis_tool gowinsynthesis
set_option -top_module build_a
run all

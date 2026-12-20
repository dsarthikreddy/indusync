cd [file dirname [file normalize [info script]]]
open_project build_b.gprj
set_option -synthesis_tool gowinsynthesis
set_option -top_module build_b
run all

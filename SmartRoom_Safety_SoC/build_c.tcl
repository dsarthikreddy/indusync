cd [file dirname [file normalize [info script]]]
open_project build_c.gprj
set_option -synthesis_tool gowinsynthesis
set_option -top_module build_c
run all

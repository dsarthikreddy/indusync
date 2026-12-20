cd [file dirname [file normalize [info script]]]
open_project BoardDiagnostic.gprj
set_option -synthesis_tool gowinsynthesis
set_option -top_module board_diagnostic
run all

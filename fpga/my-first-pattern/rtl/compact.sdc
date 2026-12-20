create_clock -name clk -period 37.037 [get_ports {clk}]
create_generated_clock -name compact_clk -source [get_ports {clk}] -divide_by 2 -master_clock clk [get_nets {room/clk_half}]
set_false_path -from [get_ports {s1_n s2_n uart_rx_pin}]

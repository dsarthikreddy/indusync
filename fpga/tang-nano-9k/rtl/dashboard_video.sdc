create_generated_clock -name video_serial -source [get_ports {clk}] -multiply_by 5 -master_clock clk [get_nets {room/video/serial_clk}]
create_generated_clock -name video_pixel -source [get_ports {clk}] -divide_by 1 -master_clock clk [get_nets {room/video/pixel_clk}]
set_clock_groups -asynchronous -group [get_clocks {clk compact_clk}] -group [get_clocks {video_serial video_pixel}]

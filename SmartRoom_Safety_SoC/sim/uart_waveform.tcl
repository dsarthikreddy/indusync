open_vcd safety.vcd
foreach path {/tb_uart/led_n /tb_uart/dut/mode /tb_uart/dut/qualified /tb_uart/dut/outputs} {
    log_vcd [get_objects $path]
}
run all
close_vcd
quit

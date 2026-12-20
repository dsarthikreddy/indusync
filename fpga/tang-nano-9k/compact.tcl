set root [file dirname [file normalize [info script]]]
set edge [file normalize $root/rtl/edge]
set variant compact_room
if {[info exists ::env(SMARTROOM_COMPACT_BUSES)] && $::env(SMARTROOM_COMPACT_BUSES) == 1} {
    set variant compact_full
}
set output $root/build/$variant-13m5
if {$variant eq "compact_full"} { append output "-classes" }
set cpu [expr {[info exists ::env(SMARTROOM_PROGRAMMABLE_CPU)] && $::env(SMARTROOM_PROGRAMMABLE_CPU) eq "1"}]
if {$cpu} {
    if {$variant ne "compact_full"} { error "The CPU profile requires SMARTROOM_COMPACT_BUSES=1" }
    append output "-cpu"
}
set dsp [expr {$cpu && [info exists ::env(SMARTROOM_CPU_DSP)] && $::env(SMARTROOM_CPU_DSP) eq "1"}]
if {$dsp} { append output "-dsp" }
set external_uart [expr {[info exists ::env(SMARTROOM_ESP32_UART)] && $::env(SMARTROOM_ESP32_UART) eq "1"}]
if {$external_uart} { append output "-esp32" }
file mkdir $output
cd $output
if {$cpu} {
    file copy -force $root/build/room-cpu-firmware/room_cpu.mem $output/room_cpu.mem
    set wrapper [open $output/cpu_profile.sv w]
    puts $wrapper {`define SMARTROOM_PROGRAMMABLE_CPU}
    if {$dsp} { puts $wrapper {`define SMARTROOM_CPU_DSP} }
    puts $wrapper "`include \"$root/rtl/compact_room.sv\""
    close $wrapper
}
set_device GW1NR-LV9QN88PC6/I5
set_option -verilog_std sysv2017
set_option -synthesis_tool gowinsynthesis
set_option -top_module $variant
set_option -output_base_name $variant
set listing [open $root/rtl/files.f r]
foreach source [read $listing] { add_file $root/$source }
close $listing
if {$cpu} {
    add_file $output/cpu_profile.sv
    add_file $root/rtl/room_rv32i.v
    add_file $root/rtl/room_cpu_peripheral.v
} else {
    add_file $root/rtl/compact_room.sv
}
add_file $root/rtl/compact_buses.sv
foreach peripheral {spi_master i2c_master} {
    add_file $edge/$peripheral.sv
}
add_file $edge/sha256_core.sv
add_file $edge/hmac_sha256.sv
if {$external_uart} {
    set source [open $root/rtl/tang_nano_9k.cst r]
    set constraints [read $source]
    close $source
    set target [open $output/tang_nano_9k_esp32.cst w]
    puts -nonewline $target [string map {
        {IO_LOC "uart_rx_pin" 18;} {IO_LOC "uart_rx_pin" 25;}
        {IO_LOC "uart_tx_pin" 17;} {IO_LOC "uart_tx_pin" 26;}
    } $constraints]
    close $target
    add_file $output/tang_nano_9k_esp32.cst
} else {
    add_file $root/rtl/tang_nano_9k.cst
}
add_file $root/rtl/compact.sdc
run all

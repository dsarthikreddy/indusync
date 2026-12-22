`timescale 1ns/1ps
module tb_cpu_array;
`ifdef SMARTROOM_CPU_DSP
    GSR GSR(.GSRI(1'b1));
`endif
    reg clk = 0;
    always #5 clk = !clk;
    compact_room #(.BUS_DEMOS(1), .CLASS_SCORES(1), .ROOM_CPU(1)) dut(
        .clk(clk), .s1_n(1'b1), .s2_n(1'b1), .uart_rx_pin(1'b1),
        .uart_tx_pin(), .led_n()
    );
    integer starts = 0;
    integer bus_commands = 0;
    integer request_clocks;
    integer clock_count = 0;
    always @(posedge dut.clk_half)
        if (!dut.reset) begin
            clock_count <= clock_count + 1;
            if (dut.start) starts <= starts + 1;
            if (dut.cpu_bus_start) bus_commands <= bus_commands + 1;
        end

    initial begin
        repeat (25) @(negedge dut.clk_half);
        for (integer request = 1; request <= 2; request++) begin
            force dut.sample_data = 24'h00060b;
            force dut.array_request = 1;
            request_clocks = clock_count;
            @(negedge dut.clk_half);
            release dut.array_request;
            release dut.sample_data;
            wait (dut.cpu_array_completed == request);
            wait (dut.class_status[8]);
            @(negedge dut.clk_half);
            if (starts != request || dut.cpu_array_checksum !== 32'h000febb1 ||
                dut.class_status !== 32'h434c0155)
                $fatal(1, "Wrong CPU-driven result or repeated request lost");
            if (clock_count - request_clocks > 1000)
                $fatal(1, "CPU response unexpectedly delayed");
        end
        if (bus_commands != 0) $fatal(1, "Array-only request started room buses");
        repeat (2) begin
            force dut.sample_data = 24'h001955;
            force dut.sample = 1;
            @(negedge dut.clk_half);
            release dut.sample;
            release dut.sample_data;
            repeat (600) @(negedge dut.clk_half);
            if (dut.bus_result !== 5'b00011 || dut.cpu_health[22:18] !== 5'b00011)
                $fatal(1, "CPU did not start and observe both buses");
        end
        if (bus_commands != 2) $fatal(1, "Identical room samples lost");
        $display("PASS CPU array firmware starts, polls, and reads all 16 scores");
        $display("PASS CPU starts both loopbacks including identical consecutive inputs");
        $finish;
    end
    initial #2000000 $fatal(1, "CPU array firmware timed out");
endmodule

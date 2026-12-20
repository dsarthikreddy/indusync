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
    always @(posedge dut.clk_half)
        if (!dut.reset && dut.start) starts <= starts + 1;

    initial begin
        repeat (25) @(negedge dut.clk_half);
        for (integer request = 1; request <= 2; request++) begin
            force dut.sample_data = 24'h00060b;
            force dut.array_request = 1;
            @(negedge dut.clk_half);
            release dut.array_request;
            release dut.sample_data;
            wait (dut.cpu_array_completed == request);
            wait (dut.class_status[8]);
            @(negedge dut.clk_half);
            if (starts != request || dut.cpu_array_checksum !== 32'h000febb1 ||
                dut.class_status !== 32'h434c0155)
                $fatal(1, "Wrong CPU-driven result or repeated request lost");
        end
        $display("PASS CPU array firmware starts, polls, and reads all 16 scores");
        $finish;
    end
    initial #2000000 $fatal(1, "CPU array firmware timed out");
endmodule

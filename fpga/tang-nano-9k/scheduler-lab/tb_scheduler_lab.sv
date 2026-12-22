`timescale 1ns/1ps
module tb_scheduler_lab;
    reg clk = 0;
    always #5 clk = ~clk;
    reg pc_reset = 1, send = 0;
    reg [7:0] value = 0;
    wire pc_tx, pc_busy, board_tx, received;
    wire [7:0] reply;
    scheduler_lab dut (.clk(clk), .uart_rx_pin(pc_tx), .uart_tx_pin(board_tx));
    uart_tx #(.BIT_CLOCKS(234)) pc_sender(clk, pc_reset, send, value, pc_tx, pc_busy);
    uart_rx #(.BIT_CLOCKS(234)) pc_receiver (
        .clk(clk), .reset(pc_reset), .rx(board_tx), .data(reply),
        .valid(received), .frame_error()
    );
    integer served = 0;

    task automatic test_mask(input reg [7:0] mask);
        integer start, step, index;
        reg [7:0] remaining, expected;
        begin
            @(negedge clk);
            value = mask;
            send = 1;
            @(negedge clk);
            send = 0;
            remaining = mask;
            while (remaining != 0) begin
                start = served % 8 == 7 ? (served / 8) % 8 : 0;
                expected = 0;
                for (step = 0; step < 8; step = step + 1) begin
                    index = (start + step) % 8;
                    if (remaining[index] && expected == 0) expected[index] = 1;
                end
                @(posedge received);
                #1;
                if (reply !== expected)
                    $fatal(1, "mask %h grant %d expected %h got %h", mask, served, expected, reply);
                remaining = remaining & ~expected;
                served = served + 1;
            end
            @(posedge received);
            #1;
            if (reply !== 0) $fatal(1, "Missing reply delimiter");
            // Allow the transmitter to finish its final stop bit.
            repeat (240) @(negedge clk);
        end
    endtask

    initial begin
        repeat (12) @(negedge clk);
        pc_reset = 0;
        test_mask(8'h31);
        test_mask(8'h4a);
        test_mask(8'hff);
        test_mask(8'h20);
        // Match the two rounds used by the interactive turn demo.
        while (served % 64 != 13) test_mask(8'h20);
        test_mask(8'h81);
        test_mask(8'h81);
        for (integer mask = 0; mask < 256; mask = mask + 1)
            test_mask(mask[7:0]);
        $display("PASS standalone UART scheduler with rotating-turn demo: %0d actual grants", served);
        $finish;
    end
    initial #60000000 $fatal(1, "Standalone test timeout");
endmodule

`timescale 1ps/1ps
module smartroom_tb;
    // The UART uses the board's actual divisor. Shorter control timers keep
    // each scenario quick while preserving the same clocked transitions.
    localparam HALF_CLK_PS = 18518;
    localparam UART_BIT_PS = 8680556;
    localparam WATCHDOG = 50000, DEBOUNCE = 16, HOLD = 14000, BLINK = 1250;
    reg clk = 0;
    reg s1_n = 1;
    reg rx = 1;
    wire tx;
    wire [5:0] led_n;
    integer i;
    reg saved_blink;

    always #HALF_CLK_PS clk = !clk;
    smartroom #(
        .WATCHDOG_CLOCKS(WATCHDOG), .DEBOUNCE_CLOCKS(DEBOUNCE),
        .HOLD_CLOCKS(HOLD), .BLINK_HALF_CLOCKS(BLINK)
    ) dut (
        .clk(clk), .s1_n(s1_n), .uart_rx_pin(rx),
        .uart_tx_pin(tx), .led_n(led_n)
    );

    task automatic tick(input integer cycles);
        repeat (cycles) @(negedge clk);
    endtask

    task automatic send_byte(input reg [7:0] value, input reg stop_bit = 1);
        integer bit_index;
        rx = 0;
        #UART_BIT_PS;
        for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
            rx = value[bit_index];
            #UART_BIT_PS;
        end
        rx = stop_bit;
        #UART_BIT_PS;
        rx = 1;
    endtask

    task automatic expect_reply(input reg [7:0] expected);
        reg [7:0] reply;
        integer bit_index;
        @(negedge tx);
        #(UART_BIT_PS / 2);
        if (tx !== 0) $fatal(1, "TX start bit");
        for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
            #UART_BIT_PS;
            reply[bit_index] = tx;
        end
        #UART_BIT_PS;
        if (tx !== 1 || reply !== expected)
            $fatal(1, "Expected reply %c, got %h (stop %b)", expected, reply, tx);
    endtask

    task automatic ask(input reg [7:0] expected);
        fork
            send_byte("?");
            expect_reply(expected);
        join
        #UART_BIT_PS;
    endtask

    task automatic expect_leds(input reg [4:0] lit, input string context_name);
        if (~led_n[4:0] !== lit)
            $fatal(1, "%s: expected lit LEDs %b, got %b", context_name, lit, ~led_n[4:0]);
    endtask

    initial begin
        tick(10);
        expect_leds(5'b00010, "cold startup");
        if (tx !== 1) $fatal(1, "TX idle");
        saved_blink = led_n[5];
        tick(BLINK);
        if (led_n[5] !== !saved_blink) $fatal(1, "clock-alive blink");
        ask("W");

        // A false start, invalid stop bit, unknown byte and a held-low line.
        rx = 0;
        #(UART_BIT_PS / 4);
        rx = 1;
        #UART_BIT_PS;
        send_byte("H", 0);
        tick(10);
        rx = 0;
        #(UART_BIT_PS * 24);
        rx = 1;
        #UART_BIT_PS;
        send_byte("h");
        ask("W");

        // Verify the exact timeout and refresh boundary.
        fork
            send_byte("H");
            begin
                @(negedge led_n[0]);
                tick(WATCHDOG);
                expect_leds(5'b00001, "last fresh cycle");
                tick(1);
                expect_leds(5'b00010, "timeout");
            end
        join
        send_byte("H");
        tick(WATCHDOG / 2);
        send_byte("H");
        tick(WATCHDOG / 2);
        ask("R");

        // Closely spaced queries exercise both active TX and the reply queue.
        fork
            begin
                send_byte("?");
                send_byte("?");
                send_byte("?");
            end
            begin
                for (i = 0; i < 3; i = i + 1)
                    expect_reply("R");
            end
        join

        send_byte("H");
        s1_n = 0;
        tick(DEBOUNCE / 2);
        s1_n = 1;
        tick(DEBOUNCE + 4);
        expect_leds(5'b00001, "filtered bounce");
        s1_n = 0;
        tick(DEBOUNCE + 4);
        expect_leds(5'b10100, "debounced exit");
        send_byte("C");
        expect_leds(5'b10100, "clear blocked while held");
        s1_n = 1;
        tick(DEBOUNCE + 4);
        expect_leds(5'b00100, "latched after release");
        ask("X");
        send_byte("C");
        expect_leds(5'b00001, "clear exit with fresh heartbeat");

        // Emergency requires a continuous hold and survives release and timeout.
        send_byte("H");
        s1_n = 0;
        @(negedge led_n[4]);
        tick(HOLD);
        expect_leds(5'b10100, "last pre-emergency cycle");
        tick(1);
        expect_leds(5'b11100, "long hold");
        ask("E");
        s1_n = 1;
        tick(WATCHDOG);
        expect_leds(5'b01110, "emergency plus timeout");
        send_byte("C");
        expect_leds(5'b01110, "clear blocked while stale");
        send_byte("H");
        expect_leds(5'b01100, "heartbeat leaves latches set");
        send_byte("C");
        expect_leds(5'b00001, "clear emergency after release and heartbeat");
        ask("R");

        $display("PASS SmartRoom UART, watchdog, S1 and LEDs");
        $finish;
    end

    initial begin
        #20ms;
        $fatal(1, "Testbench timed out");
    end
endmodule

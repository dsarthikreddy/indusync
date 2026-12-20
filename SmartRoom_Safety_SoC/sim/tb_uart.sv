`timescale 1ns/1ps
module tb_uart #(parameter TEST_BUILD = 2);
    reg clk = 0;
    always #5 clk = !clk;
    reg rx = 1, s1_n = 1, s2_n = 1;
    wire tx;
    wire [5:0] led_n;
    smartroom_top #(.BUILD(TEST_BUILD), .BIT_CLOCKS(8), .CLOCK_HZ(1_000_000), .DEBOUNCE_MS(2), .FIRE_HOLD_MS(12),
                    .ENTRY_MS(40), .LOCKOUT_MS(100)) dut
        (.clk(clk), .s1_n(s1_n), .s2_n(s2_n), .uart_rx_pin(rx), .uart_tx_pin(tx), .led_n(led_n));
    byte unsigned input_body [0:11];
    byte unsigned reply [0:14];
    byte unsigned sequence_id = 0;
    int checks = 0;

    function automatic logic [15:0] crc_byte(input logic [15:0] crc, input byte unsigned value);
        logic [15:0] r;
        r = crc ^ {value, 8'b0};
        repeat (8) r = r[15] ? (r << 1) ^ 16'h1021 : r << 1;
        return r;
    endfunction

    task automatic check(input bit ok, input string description);
        if (!ok) $fatal(1, "Check %0d failed: %s", checks + 1, description);
        checks++;
    endtask

    task automatic serial_write(input byte unsigned value);
        rx = 0;
        #80;
        for (int i = 0; i < 8; i++) begin rx = value[i]; #80; end
        rx = 1;
        #80;
    endtask

    task automatic serial_read(output byte unsigned value);
        @(negedge tx);
        #40;
        check(tx === 0, "TX start");
        for (int i = 0; i < 8; i++) begin #80; value[i] = tx; end
        #80;
        check(tx === 1, "TX stop");
    endtask

    task automatic exchange(input byte unsigned command, input int n,
                            input logic [63:0] payload, input byte unsigned expected_id,
                            input int expected_len, input bit corrupt = 0);
        logic [15:0] crc, computed;
        sequence_id++;
        input_body[0] = 1; input_body[1] = command;
        input_body[2] = n; input_body[3] = sequence_id;
        for (int i = 0; i < n; i++) input_body[4+i] = payload[i*8 +: 8];
        crc = '1;
        for (int i = 0; i < n+4; i++) crc = crc_byte(crc, input_body[i]);
        fork
            begin
                serial_write(8'ha5);
                for (int i = 0; i < n+4; i++) serial_write(input_body[i]);
                serial_write(crc[7:0] ^ {7'b0, corrupt});
                serial_write(crc[15:8]);
            end
            begin
                for (int i = 0; i < expected_len+7; i++) serial_read(reply[i]);
            end
        join
        check(reply[0] == 8'ha5 && reply[1] == 1, "header");
        check(reply[2] == expected_id && reply[3] == expected_len, "command and length");
        check(reply[4] == sequence_id, "sequence");
        computed = '1;
        for (int i = 1; i < expected_len+5; i++) computed = crc_byte(computed, reply[i]);
        check(computed == {reply[expected_len+6],reply[expected_len+5]}, "CRC");
        #100;
    endtask

    initial begin
        #200;
        if (TEST_BUILD == 0) begin
            fork
                for (int i = 0; i < 32; i++) serial_write(8'(i * 9));
                for (int i = 0; i < 32; i++) begin
                    serial_read(reply[0]);
                    check(reply[0] == 8'(i * 9), "raw UART echo");
                end
            join
            $display("PASS %0d checks", checks);
            $finish;
        end
        exchange(7, 1, 0, 8'h87, 4);
        check({reply[8],reply[7],reply[6],reply[5]} == 32'h53524f4d, "register ID");
        if (TEST_BUILD == 1) begin
            exchange(16, 1, 0, 8'hff, 1);
            check(reply[5] == 4, "Build B heartbeat write disabled");
            exchange(18, 1, 1, 8'hff, 1);
            check(reply[5] == 4, "Build B bench injection disabled");
            $display("PASS %0d checks", checks);
            $finish;
        end
        exchange(17, 3, 0, 8'hff, 1);
        check(reply[5] == 4, "injection is gated");
        exchange(1, 0, 0, 8'hff, 1, 1);
        check(reply[5] == 1, "bad CRC");
        serial_write(8'ha5);
        serial_write(1);
        #220000;
        exchange(2, 0, 0, 8'h82, 4);
        check((reply[7] & 8'ha0) == 8'ha0, "sticky CRC and partial timeout");
        exchange(18, 1, 1, 8'h92, 0);
        exchange(17, 3, 64'h7e00, 8'hff, 1);
        check(reply[5] == 6, "out-of-range temperature");
        repeat (2) begin exchange(16, 1, 0, 8'h90, 0); #900000; exchange(16, 1, 1, 8'h90, 0); #900000; end
        exchange(4, 0, 0, 8'h84, 4);
        check(reply[5] == 3, "qualified with prior warning");
        exchange(17, 3, 64'h1909, 8'h91, 0);
        exchange(5, 0, 0, 8'h85, 4);
        check((reply[5] & 8'h05) == 5, "entry door and occupancy lighting");
        #450000;
        exchange(5, 0, 0, 8'h85, 4);
        check(!reply[5][0], "door closes");
        exchange(17, 3, 64'h2908, 8'h91, 0);
        exchange(5, 0, 0, 8'h85, 4);
        check(reply[5][1], "temperature requests fan");
        exchange(17, 3, 64'h2918, 8'h91, 0);
        exchange(5, 0, 0, 8'h85, 4);
        check((reply[5] & 8'h1b) == 8'h19, "gas opens egress and stops fan");
        exchange(17, 3, 64'h1900, 8'h91, 0);
        exchange(19, 0, 0, 8'h93, 0);
        #5200000;
        exchange(4, 0, 0, 8'h84, 4);
        check(reply[5] == 5, "heartbeat timeout enters fail-safe");
        s1_n = 0;
        #180000;
        exchange(5, 0, 0, 8'h85, 4);
        check((reply[5] & 8'h19) == 8'h19, "local hold overrides fail-safe");
        s1_n = 1;
        #30000;
        exchange(19, 0, 0, 8'hff, 1);
        check(reply[5] == 5, "recovery blocked without heartbeat");
        exchange(3, 0, 0, 8'h83, 4);
        check(reply[5] > 0, "event count");
        exchange(6, 0, 0, 8'h86, 8);
        s2_n = 0;
        #1000;
        s2_n = 1;
        #1000;
        exchange(17, 3, 0, 8'hff, 1);
        check(reply[5] == 4, "reset clears test enable");
        $display("PASS %0d checks", checks);
        $finish;
    end
    initial begin #15000000; $fatal(1, "UART simulation timeout"); end
endmodule

module tb_build_a;
    tb_uart #(.TEST_BUILD(0)) echo_test();
endmodule

module tb_build_b;
    tb_uart #(.TEST_BUILD(1)) read_only_test();
endmodule

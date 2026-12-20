module build_c(input wire clk, s1_n, s2_n, uart_rx_pin,
               output wire uart_tx_pin, output wire [5:0] led_n);
    smartroom_top #(.BUILD(2)) controller(
        .clk(clk), .s1_n(s1_n), .s2_n(s2_n), .uart_rx_pin(uart_rx_pin),
        .uart_tx_pin(uart_tx_pin), .led_n(led_n));
endmodule

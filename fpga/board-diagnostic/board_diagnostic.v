module board_diagnostic #(
    parameter INTERVAL_CLOCKS = 13_500_000
) (
    input wire clk,
    input wire pin4_n,
    input wire pin3_n,
    input wire uart_rx_pin,
    output wire uart_tx_pin,
    output wire [5:0] led_n
);
    reg [3:0] startup = 0;
    wire reset = !startup[3];
    reg [1:0] pin4_sync, pin3_sync;
    reg saw_pin4, saw_pin3, saw_good_rx, blink;
    reg [$clog2(INTERVAL_CLOCKS+1)-1:0] counter;
    wire [7:0] received;
    wire valid;
    wire send = counter == INTERVAL_CLOCKS - 1;

    always @(posedge clk) begin
        startup <= {startup[2:0], 1'b1};
        if (reset) begin
            pin4_sync <= 2'b11;
            pin3_sync <= 2'b11;
            saw_pin4 <= 0;
            saw_pin3 <= 0;
            saw_good_rx <= 0;
            blink <= 0;
            counter <= 0;
        end else begin
            pin4_sync <= {pin4_sync[0], pin4_n};
            pin3_sync <= {pin3_sync[0], pin3_n};
            saw_pin4 <= saw_pin4 || !pin4_sync[1];
            saw_pin3 <= saw_pin3 || !pin3_sync[1];
            saw_good_rx <= saw_good_rx || (valid && received == "H");
            if (send) begin
                counter <= 0;
                blink <= !blink;
            end else begin
                counter <= counter + 1'b1;
            end
        end
    end

    // The two steady marker LEDs identify this image. Other LEDs latch input events.
    assign led_n = ~{blink, 1'b1, 1'b1, saw_pin3, saw_pin4, saw_good_rx};
    uart_rx receiver (
        .clk(clk), .reset(reset), .rx(uart_rx_pin), .data(received), .valid(valid)
    );
    uart_tx transmitter (
        .clk(clk), .reset(reset), .send(send), .data(8'h41 + {6'b0, saw_pin3, saw_pin4}),
        .tx(uart_tx_pin), .busy()
    );
endmodule

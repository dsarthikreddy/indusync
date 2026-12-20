module smartroom #(
    parameter BIT_CLOCKS = 234,
    parameter WATCHDOG_CLOCKS = 54_000_000,
    parameter DEBOUNCE_CLOCKS = 540_000,
    parameter HOLD_CLOCKS = 27_000_000,
    parameter BLINK_HALF_CLOCKS = 13_500_000
) (
    input wire clk,
    input wire s1_n,
    input wire uart_rx_pin,
    output wire uart_tx_pin,
    output wire [5:0] led_n
);
    // Gowin configuration initializes these flops low. Release reset on clk.
    reg [3:0] startup = 4'b0000;
    wire reset = !startup[3];
    always @(posedge clk)
        startup <= {startup[2:0], 1'b1};

    localparam DEBOUNCE_WIDTH = $clog2(DEBOUNCE_CLOCKS + 1);
    localparam HOLD_WIDTH = $clog2(HOLD_CLOCKS + 1);
    localparam WATCHDOG_WIDTH = $clog2(WATCHDOG_CLOCKS + 1);
    localparam BLINK_WIDTH = $clog2(BLINK_HALF_CLOCKS + 1);

    reg s1_meta, s1_sync, pressed;
    reg [DEBOUNCE_WIDTH-1:0] debounce_count;
    reg [HOLD_WIDTH-1:0] hold_count;
    reg [WATCHDOG_WIDTH-1:0] watchdog;
    reg [BLINK_WIDTH-1:0] blink_count;
    reg blink;
    reg exit_latched, emergency_latched;
    reg reply_pending;
    reg [7:0] reply_data;
    wire [7:0] received;
    wire received_valid, tx_busy;

    wire heartbeat = received_valid && (received == "H");
    wire clear = received_valid && (received == "C");
    wire query = received_valid && (received == "?");
    wire fresh = watchdog != 0;
    wire press_event = !s1_sync && !pressed &&
                       (debounce_count == DEBOUNCE_CLOCKS - 1);
    wire hold_event = pressed && !s1_sync && (hold_count == HOLD_CLOCKS - 1);
    wire clear_allowed = clear && s1_sync && !pressed && watchdog > 1;
    wire send_reply = reply_pending && !tx_busy;
    wire [7:0] status = emergency_latched ? "E" :
                        exit_latched ? "X" : fresh ? "R" : "W";

    uart_rx #(.BIT_CLOCKS(BIT_CLOCKS)) rx_inst (
        .clk(clk), .reset(reset), .rx(uart_rx_pin),
        .data(received), .valid(received_valid)
    );
    uart_tx #(.BIT_CLOCKS(BIT_CLOCKS)) tx_inst (
        .clk(clk), .reset(reset), .send(send_reply), .data(reply_data),
        .tx(uart_tx_pin), .busy(tx_busy)
    );

    // LEDs 1 through 6, from the LED1 end of the user LED row.
    assign led_n = ~{blink, pressed, emergency_latched, exit_latched,
                     !fresh, fresh && !exit_latched && !emergency_latched};

    always @(posedge clk) begin
        if (reset) begin
            s1_meta <= 1'b1;
            s1_sync <= 1'b1;
            pressed <= 1'b0;
            debounce_count <= 0;
            hold_count <= 0;
            watchdog <= 0;
            blink_count <= 0;
            blink <= 1'b0;
            exit_latched <= 1'b0;
            emergency_latched <= 1'b0;
            reply_pending <= 1'b0;
            reply_data <= "W";
        end else begin
            s1_meta <= s1_n;
            s1_sync <= s1_meta;
            if (s1_sync == !pressed) begin
                debounce_count <= 0;
            end else if (debounce_count == DEBOUNCE_CLOCKS - 1) begin
                pressed <= !s1_sync;
                debounce_count <= 0;
            end else begin
                debounce_count <= debounce_count + 1'b1;
            end

            if (!pressed || s1_sync)
                hold_count <= 0;
            else if (hold_count != HOLD_CLOCKS)
                hold_count <= hold_count + 1'b1;

            if (heartbeat)
                watchdog <= WATCHDOG_CLOCKS;
            else if (fresh)
                watchdog <= watchdog - 1'b1;

            if (clear_allowed) begin
                exit_latched <= 1'b0;
                emergency_latched <= 1'b0;
            end
            if (press_event)
                exit_latched <= 1'b1;
            if (hold_event)
                emergency_latched <= 1'b1;

            if (blink_count == BLINK_HALF_CLOCKS - 1) begin
                blink_count <= 0;
                blink <= !blink;
            end else begin
                blink_count <= blink_count + 1'b1;
            end

            // Keep one queued response while a previous response is on the wire.
            if (send_reply)
                reply_pending <= 1'b0;
            if (query && (!reply_pending || send_reply)) begin
                reply_data <= status;
                reply_pending <= 1'b1;
            end
        end
    end
endmodule

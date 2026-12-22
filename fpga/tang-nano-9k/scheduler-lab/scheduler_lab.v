// Small USB experiment using the unchanged priority_events module.
module scheduler_lab (
    input wire clk,
    input wire uart_rx_pin,
    output wire uart_tx_pin
);
    reg [3:0] startup = 0;
    always @(posedge clk) startup <= {startup[2:0], 1'b1};
    wire reset = !startup[3];

    wire [7:0] rx_byte;
    wire rx_valid, tx_busy;
    reg tx_send;
    reg [7:0] tx_byte;
    uart_rx #(.BIT_CLOCKS(234)) receiver (
        .clk(clk), .reset(reset), .rx(uart_rx_pin), .data(rx_byte),
        .valid(rx_valid), .frame_error()
    );
    uart_tx #(.BIT_CLOCKS(234)) transmitter (
        .clk(clk), .reset(reset), .send(tx_send), .data(tx_byte),
        .tx(uart_tx_pin), .busy(tx_busy)
    );

    localparam IDLE = 2'd0, COLLECT = 2'd1, REPORT = 2'd2, FINISH = 2'd3;
    reg [1:0] state;
    // The incoming byte is a mask. A 1 raises that event for one cycle.
    wire [7:0] requests = state == IDLE && rx_valid ? rx_byte : 8'd0;
    wire [7:0] grant;
    priority_events scheduler (
        .clk(clk), .reset(reset), .requests(requests), .grant(grant)
    );

    reg [7:0] winners [0:7];
    reg [3:0] count, sent;
    always @(posedge clk) begin
        tx_send <= 0;
        if (reset) begin
            state <= IDLE;
            count <= 0;
            sent <= 0;
            tx_byte <= 0;
        end else case (state)
            IDLE: if (rx_valid) begin
                // Grab the first winner on the very same cycle as requests.
                winners[0] <= grant;
                count <= grant != 0 ? 4'd1 : 4'd0;
                sent <= 0;
                state <= COLLECT;
            end
            COLLECT: if (grant != 0) begin
                winners[count[2:0]] <= grant;
                count <= count + 1'b1;
            end else begin
                state <= REPORT;
            end
            REPORT: if (!tx_send && !tx_busy) begin
                tx_send <= 1;
                if (sent < count) begin
                    tx_byte <= winners[sent[2:0]];
                    sent <= sent + 1'b1;
                end else begin
                    tx_byte <= 0; // Zero marks the end of the reply.
                    state <= FINISH;
                end
            end
            FINISH: if (!tx_send && !tx_busy) state <= IDLE;
            default: state <= IDLE;
        endcase
    end
endmodule

module uart_rx #(
    parameter BIT_CLOCKS = 234
) (
    input wire clk,
    input wire reset,
    input wire rx,
    output reg [7:0] data,
    output reg valid,
    output reg frame_error
);
    localparam IDLE = 3'd0, START = 3'd1, DATA = 3'd2, STOP = 3'd3,
               WAIT_HIGH = 3'd4;
    localparam COUNT_WIDTH = $clog2(BIT_CLOCKS);
    reg rx_meta, rx_sync;
    reg [2:0] state;
    reg [COUNT_WIDTH-1:0] clocks;
    reg [2:0] bit_index;
    reg [7:0] shift;

    always @(posedge clk) begin
        rx_meta <= reset ? 1'b1 : rx;
        rx_sync <= reset ? 1'b1 : rx_meta;
        valid <= 1'b0;
        frame_error <= 1'b0;
        if (reset) begin
            state <= IDLE;
            clocks <= 0;
            bit_index <= 0;
            shift <= 0;
            data <= 0;
        end else if (state == IDLE) begin
            if (!rx_sync) begin
                state <= START;
                clocks <= BIT_CLOCKS / 2 - 1;
            end
        end else if (state == WAIT_HIGH) begin
            if (rx_sync)
                state <= IDLE;
        end else if (clocks != 0) begin
            clocks <= clocks - 1'b1;
        end else begin
            clocks <= BIT_CLOCKS - 1;
            case (state)
                START: begin
                    state <= rx_sync ? IDLE : DATA;
                    bit_index <= 0;
                end
                DATA: begin
                    shift <= {rx_sync, shift[7:1]};
                    bit_index <= bit_index + 1'b1;
                    if (bit_index == 7)
                        state <= STOP;
                end
                STOP: begin
                    if (rx_sync) begin
                        data <= shift;
                        valid <= 1'b1;
                    end else
                        frame_error <= 1'b1;
                    state <= rx_sync ? IDLE : WAIT_HIGH;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule

module uart_tx #(
    parameter BIT_CLOCKS = 234
) (
    input wire clk,
    input wire reset,
    input wire send,
    input wire [7:0] data,
    output wire tx,
    output wire busy
);
    localparam COUNT_WIDTH = $clog2(BIT_CLOCKS);
    reg [9:0] frame;
    reg [3:0] bits_left;
    reg [COUNT_WIDTH-1:0] clocks;

    assign tx = frame[0];
    assign busy = bits_left != 0;

    always @(posedge clk) begin
        if (reset) begin
            frame <= 10'h3ff;
            bits_left <= 0;
            clocks <= 0;
        end else if (!busy) begin
            if (send) begin
                frame <= {1'b1, data, 1'b0};
                bits_left <= 10;
                clocks <= BIT_CLOCKS - 1;
            end
        end else if (clocks != 0) begin
            clocks <= clocks - 1'b1;
        end else begin
            frame <= {1'b1, frame[9:1]};
            bits_left <= bits_left - 1'b1;
            clocks <= BIT_CLOCKS - 1;
        end
    end
endmodule

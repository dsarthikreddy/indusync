// S1 tests SPI. Each success adds one steady light. S2 clears the result.
module spi_only #(
    parameter FILTER_CLOCKS = 270000, // About 10 ms at 27 MHz.
    parameter BLINK_CLOCKS = 6750000  // Toggle failure LEDs four times per second.
) (
    input wire clk, s1_n, s2_n,
    output wire [5:0] led_n
);
    reg [3:0] startup = 0;
    always @(posedge clk) startup <= {startup[2:0], 1'b1};
    wire starting = !startup[3];
    wire s1, s2;
    stable_button #(FILTER_CLOCKS) input_s1 (clk, starting, s1_n, s1);
    stable_button #(FILTER_CLOCKS) input_s2 (clk, starting, s2_n, s2);
    wire reset = starting || s2;

    reg s1_before, start, running, sweep, failed;
    wire done, serial_data, spi_sck;
    reg [2:0] passed;
    reg [7:0] tx;
    wire [7:0] rx;

    // Exact original SPI master. The outgoing data wire loops back inside
    // the FPGA. DIV=8 gives the same 1.6875 MHz SCK as the compact demo.
    spi_master #(.DIV(8)) spi (
        .clk(clk), .rst_n(!reset), .start(start), .tx(tx), .rx(rx),
        .busy(), .done(done), .sck(spi_sck), .mosi(serial_data), .miso(serial_data)
    );

    localparam BLINK_BITS = BLINK_CLOCKS > 1 ? $clog2(BLINK_CLOCKS) : 1;
    reg [BLINK_BITS-1:0] blink_count;
    reg flash_on;
    wire [5:0] steady_lights = 6'b111111 >> (6 - passed);
    assign led_n = ~(failed ? {6{flash_on}} : steady_lights);

    always @(posedge clk) begin
        start <= 0;
        s1_before <= s1;
        if (reset) begin
            s1_before <= s1;
            running <= 0;
            sweep <= 0;
            failed <= 0;
            passed <= 0;
            tx <= 0;
            blink_count <= 0;
            flash_on <= 0;
        end else begin
            if (blink_count == BLINK_CLOCKS - 1) begin
                blink_count <= 0;
                flash_on <= !flash_on;
            end else begin
                blink_count <= blink_count + 1'b1;
            end

            if (running && done) begin
                if (rx != tx) begin
                    failed <= 1;
                    running <= 0;
                end else if (sweep && tx != 8'hff) begin
                    tx <= tx + 1'b1;
                    start <= 1;
                end else begin
                    passed <= passed + 1'b1;
                    running <= 0;
                end
            end else if (!running && !failed && passed < 6 && s1 && !s1_before) begin
                case (passed)
                    0: tx <= 8'h00;
                    1: tx <= 8'hff;
                    2: tx <= 8'ha5;
                    3: tx <= 8'h5a;
                    4: tx <= 8'h81;
                    default: tx <= 8'h00;
                endcase
                sweep <= passed == 5;
                start <= 1;
                running <= 1;
            end
        end
    end
endmodule

module stable_button #(
    parameter FILTER_CLOCKS = 270000
) (
    input wire clk, reset, pin_n,
    output reg pressed
);
    localparam COUNT_BITS = FILTER_CLOCKS > 1 ? $clog2(FILTER_CLOCKS) : 1;
    reg meta, sync;
    reg [COUNT_BITS-1:0] count;
    always @(posedge clk) begin
        if (reset) begin
            meta <= 0;
            sync <= 0;
            pressed <= 0;
            count <= 0;
        end else begin
            meta <= !pin_n;
            sync <= meta;
            if (sync == pressed) begin
                count <= 0;
            end else if (count == FILTER_CLOCKS - 1) begin
                pressed <= sync;
                count <= 0;
            end else begin
                count <= count + 1'b1;
            end
        end
    end
endmodule

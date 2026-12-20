module compact_full (
    input wire clk, s1_n, s2_n, uart_rx_pin,
    output wire uart_tx_pin,
    output wire [5:0] led_n
);
    hello_room room (clk, s1_n, s2_n, uart_rx_pin, uart_tx_pin, led_n);
endmodule

module hello_room (
    input wire clk, s1_n, s2_n, uart_rx_pin,
    output wire uart_tx_pin,
    output wire [5:0] led_n
);
    reg clk_half = 0;
    always @(posedge clk)
        clk_half <= !clk_half;

    reg [3:0] startup = 0;
    reg [1:0] s2_sync = 2'b11;
    always @(posedge clk_half) begin
        startup <= {startup[2:0], 1'b1};
        s2_sync <= {s2_sync[0], s2_n};
    end
    wire reset = !startup[3] || !s2_sync[1];

    reg [31:0] rom [0:63];
    initial $readmemh("room_cpu.mem", rom);

    wire [31:0] pc, address, store_data;
    wire [3:0] store_mask;
    wire halted, uart_busy;
    wire [31:0] instruction = pc[31:8] == 0 ? rom[pc[7:2]] : 32'b0;
    reg [31:0] scratch; wire [31:0] load_data = address == 32'h100 ? {31'b0, uart_busy} : address[31:2] == 0 ? scratch : 32'b0;
    wire send = address == 32'h100 && store_mask == 4'b1111 && !uart_busy;

    room_rv32i #(.PIPELINED(1), .PC_BITS(8)) cpu (
        .clk(clk_half), .reset(reset),
        .fetch_addr(pc), .fetch_data(instruction),
        .data_addr(address), .store_data(store_data), .store_mask(store_mask),
        .load_data(load_data), .halted(halted)
    );

    uart_tx #(.BIT_CLOCKS(117)) tx (
        .clk(clk_half), .reset(reset), .send(send),
        .data(store_data[7:0]), .tx(uart_tx_pin), .busy(uart_busy)
    );

    reg led = 0; always @(posedge clk_half) if (!reset && address == 0 && store_mask == 4'b1111) scratch <= store_data;
    always @(posedge clk_half) begin
        if (reset)
            led <= 0;
        else if (address == 32'h104 && store_mask == 4'b1111)
            led <= store_data[0];
    end

    // Blink LED, S1 indicator, UART RX indicator, and CPU halt indicator.
    assign led_n = {2'b11, !halted, uart_rx_pin, s1_n, !led};
endmodule

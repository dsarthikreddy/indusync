`timescale 1ns/1ps
// Digital loopbacks. No external pins are driven.
module compact_buses (
    input wire clk, reset, start,
    input wire [7:0] sample,
    output reg [4:0] result
);
    reg [7:0] stimulus;
    reg kick;
    wire spi_wire, spi_done, spi_busy;
    wire [7:0] spi_rx;
    wire scl_lo, sda_lo, i2c_nack, i2c_busy;
    reg was_i2c_busy;
    reg [4:0] i2c_edges;
    reg previous_scl;
    reg [7:0] i2c_byte, i2c_address;
    wire ack_phase = i2c_edges == 8 || i2c_edges == 17 ||
                     (!scl_lo && (i2c_edges == 9 || i2c_edges == 18));

    spi_master #(.DIV(4)) spi (
        .clk(clk), .rst_n(!reset), .start(kick), .tx(stimulus), .rx(spi_rx),
        .busy(spi_busy), .done(spi_done), .sck(), .mosi(spi_wire), .miso(spi_wire)
    );
    i2c_master #(.QDIV(4)) i2c (
        .clk(clk), .rst_n(!reset), .addr(7'h3c), .tx_valid(kick), .tx_data(stimulus),
        .tx_last(1'b1), .tx_ready(), .busy(i2c_busy), .nack(i2c_nack), .scl_lo(scl_lo),
        .sda_lo(sda_lo), .sda_in(!ack_phase && !sda_lo)
    );
    always @(posedge clk) begin
        previous_scl <= scl_lo;
        was_i2c_busy <= i2c_busy;
        kick <= 0;
        if (reset) begin
            result <= 0;
            stimulus <= 0;
            i2c_edges <= 0;
            i2c_byte <= 0;
            i2c_address <= 0;
        end else if (start && !kick && !spi_busy && !i2c_busy) begin
            stimulus <= sample;
            result <= 0;
            kick <= 1;
            i2c_edges <= 0;
            i2c_byte <= 0;
            i2c_address <= 0;
        end else begin
            if (spi_done) result[0] <= spi_rx == stimulus;
            if (previous_scl && !scl_lo && i2c_edges < 18) begin
                i2c_edges <= i2c_edges + 1'b1;
                if (i2c_edges < 8)
                    i2c_address <= {i2c_address[6:0], !sda_lo};
                if (i2c_edges >= 9 && i2c_edges < 17)
                    i2c_byte <= {i2c_byte[6:0], !sda_lo};
            end
            if (was_i2c_busy && !i2c_busy)
                result[1] <= i2c_edges == 18 && i2c_address == 8'h78 &&
                             i2c_byte == stimulus && !i2c_nack && !sda_lo && !scl_lo;
        end
    end
endmodule

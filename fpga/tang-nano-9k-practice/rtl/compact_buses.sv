`timescale 1ns/1ps
// Digital loopbacks. No external pins are driven.
module compact_buses (
    input wire clk, reset, start,
    input wire [7:0] sample,
    output reg [4:0] result
);
    reg [7:0] stimulus;
    reg kick, send_eth, send_lane;
    wire spi_wire, spi_done;
    wire [7:0] spi_rx, eth_rx, lane_rx;
    wire scl_lo, sda_lo, i2c_nack;
    wire can_a, can_b, can_valid;
    wire [63:0] can_data;
    wire [10:0] can_id;
    wire [3:0] can_dlc;
    wire eth_ready, eth_valid, lane_ready, lane_valid;
    wire [7:0] eth_wire;
    wire eth_dv;
    wire [8:0] lane_wire;
    reg [8:0] lane_delay;
    reg [4:0] i2c_edges;
    reg previous_scl;
    reg [7:0] i2c_byte;
    reg waiting_eth, waiting_lane;
    wire ack_phase = i2c_edges == 8 || i2c_edges == 17 ||
                     (!scl_lo && (i2c_edges == 9 || i2c_edges == 18));

    spi_master #(.DIV(4)) spi (
        .clk(clk), .rst_n(!reset), .start(kick), .tx(stimulus), .rx(spi_rx),
        .busy(), .done(spi_done), .sck(), .mosi(spi_wire), .miso(spi_wire)
    );
    i2c_master #(.QDIV(4)) i2c (
        .clk(clk), .rst_n(!reset), .addr(7'h3c), .tx_valid(kick), .tx_data(stimulus),
        .tx_last(1'b1), .tx_ready(), .busy(), .nack(i2c_nack), .scl_lo(scl_lo),
        .sda_lo(sda_lo), .sda_in(!ack_phase && !sda_lo)
    );
    can_node #(.BIT_T(54)) controller_can (
        .clk(clk), .rst_n(!reset), .can_rx(can_a & can_b), .can_tx(can_a),
        .tx_req(kick), .tx_id(11'h123), .tx_dlc(4'd1), .tx_data({stimulus, 56'b0}),
        .tx_busy(), .tx_done(), .tx_fail(), .rx_valid(), .rx_id(), .rx_dlc(), .rx_data(), .rx_err()
    );
    can_node #(.BIT_T(54)) receiver_can (
        .clk(clk), .rst_n(!reset), .can_rx(can_a & can_b), .can_tx(can_b),
        .tx_req(1'b0), .tx_id(11'b0), .tx_dlc(4'b0), .tx_data(64'b0),
        .tx_busy(), .tx_done(), .tx_fail(), .rx_valid(can_valid), .rx_id(can_id),
        .rx_dlc(can_dlc), .rx_data(can_data), .rx_err()
    );
    eth_mac #(.GW_MAC(48'h02005e000001)) mac (
        .clk(clk), .rst_n(!reset), .s_tdata(stimulus), .s_tvalid(send_eth), .s_tlast(1'b1),
        .s_tready(eth_ready), .txd(eth_wire), .tx_en(eth_dv), .rxd(eth_wire), .rx_dv(eth_dv),
        .m_tdata(eth_rx), .m_tvalid(eth_valid), .m_tlast(), .rx_good(), .rx_bad()
    );
    hss_link #(.SLOTS(2), .MAXB(8)) link (
        .clk(clk), .rst_n(!reset), .s_tdata(stimulus), .s_tvalid(send_lane), .s_tlast(1'b1),
        .s_tready(lane_ready), .m_tdata(lane_rx), .m_tvalid(lane_valid), .m_tlast(),
        .lane_tx(lane_wire), .lane_rx(lane_delay), .link_up(), .replays(), .naks_sent(), .crc_errs()
    );
    always @(posedge clk) begin
        lane_delay <= lane_wire;
        previous_scl <= scl_lo;
        kick <= 0;
        if (reset) begin
            result <= 0;
            stimulus <= 0;
            send_eth <= 0;
            send_lane <= 0;
            waiting_eth <= 0;
            waiting_lane <= 0;
            i2c_edges <= 0;
            i2c_byte <= 0;
        end else if (start) begin
            stimulus <= sample;
            result <= 0;
            kick <= 1;
            send_eth <= 1;
            send_lane <= 1;
            waiting_eth <= 1;
            waiting_lane <= 1;
            i2c_edges <= 0;
            i2c_byte <= 0;
        end else begin
            if (spi_done) result[0] <= spi_rx == stimulus;
            if (previous_scl && !scl_lo && i2c_edges < 18) begin
                i2c_edges <= i2c_edges + 1'b1;
                if (i2c_edges >= 9 && i2c_edges < 17)
                    i2c_byte <= {i2c_byte[6:0], !sda_lo};
                if (i2c_edges == 17)
                    result[1] <= i2c_byte == stimulus && !i2c_nack;
            end
            if (can_valid) result[2] <= can_id == 11'h123 && can_dlc == 1 && can_data[63:56] == stimulus;
            if (send_eth && eth_ready) send_eth <= 0;
            if (send_lane && lane_ready) send_lane <= 0;
            if (eth_valid && waiting_eth) begin waiting_eth <= 0; result[3] <= eth_rx == stimulus; end
            if (lane_valid && waiting_lane) begin waiting_lane <= 0; result[4] <= lane_rx == stimulus; end
        end
    end
endmodule

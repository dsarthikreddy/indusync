module packet_uart (
    input wire clk, reset, ms_tick,
    input wire [7:0] rx_byte,
    input wire rx_empty,
    output wire rx_pop,
    output reg request,
    output reg [7:0] command,
    output reg [3:0] length,
    output reg [63:0] payload,
    output reg packet_fault,
    output reg format_error,
    output reg partial_timeout,
    input wire response,
    input wire [7:0] response_id,
    input wire [3:0] response_length,
    input wire [63:0] response_data,
    input wire tx_full,
    output wire tx_push,
    output reg [7:0] tx_byte
);
    localparam MARK = 0, VERSION = 1, COMMAND = 2, LENGTH = 3,
               SEQUENCE = 4, PAYLOAD = 5, CRC_LOW = 6, CRC_HIGH = 7;
    reg [2:0] state, data_index;
    reg [4:0] age;
    reg [15:0] rx_crc, tx_crc;
    reg [7:0] crc_low, sequence_id;
    reg pending, sending;
    reg [3:0] tx_index, tx_length;
    reg [7:0] tx_id;
    reg [63:0] tx_payload;
    wire expire = state != MARK && ms_tick && age == 19;
    wire [3:0] tx_payload_index = tx_index - 5;

    function [15:0] update_crc;
        input [15:0] crc;
        input [7:0] value;
        reg [15:0] bits;
        integer i;
        begin
            bits = crc ^ {value, 8'h00};
            for (i = 0; i < 8; i = i + 1)
                bits = (bits << 1) ^ (bits[15] ? 16'h1021 : 16'h0000);
            update_crc = bits;
        end
    endfunction

    assign rx_pop = !rx_empty && !pending && !sending && !expire;
    assign tx_push = sending && !tx_full;

    always @* begin
        case (tx_index)
            0: tx_byte = 8'ha5;
            1: tx_byte = 8'h01;
            2: tx_byte = tx_id;
            3: tx_byte = {4'b0, tx_length};
            4: tx_byte = sequence_id;
            default: begin
                if (tx_index == tx_length + 5)
                    tx_byte = tx_crc[7:0];
                else if (tx_index == tx_length + 6)
                    tx_byte = tx_crc[15:8];
                else
                    tx_byte = tx_payload[tx_payload_index * 8 +: 8];
            end
        endcase
    end

    always @(posedge clk) begin
        request <= 0;
        packet_fault <= 0;
        format_error <= 0;
        partial_timeout <= 0;
        if (reset) begin
            state <= MARK;
            age <= 0;
            data_index <= 0;
            command <= 0;
            length <= 0;
            payload <= 0;
            rx_crc <= 16'hffff;
            crc_low <= 0;
            sequence_id <= 0;
            pending <= 0;
            sending <= 0;
            tx_index <= 0;
            tx_length <= 0;
            tx_id <= 0;
            tx_payload <= 0;
            tx_crc <= 16'hffff;
        end else begin
            if (ms_tick && state != MARK)
                age <= age + 1'b1;
            if (expire) begin
                state <= MARK;
                partial_timeout <= 1;
            end
            if (rx_pop) begin
                if (state >= VERSION && state <= PAYLOAD)
                    rx_crc <= update_crc(rx_crc, rx_byte);
                case (state)
                    MARK: if (rx_byte == 8'ha5) begin
                        state <= VERSION;
                        rx_crc <= 16'hffff;
                        payload <= 0;
                        age <= 0;
                    end
                    VERSION: begin
                        state <= rx_byte == 1 ? COMMAND : rx_byte == 8'ha5 ? VERSION : MARK;
                        format_error <= rx_byte != 1;
                        if (rx_byte == 8'ha5) begin
                            rx_crc <= 16'hffff;
                            age <= 0;
                        end
                    end
                    COMMAND: begin command <= rx_byte; state <= LENGTH; end
                    LENGTH: begin
                        length <= rx_byte[3:0];
                        state <= rx_byte <= 8 ? SEQUENCE : MARK;
                        format_error <= rx_byte > 8;
                    end
                    SEQUENCE: begin
                        sequence_id <= rx_byte;
                        data_index <= 0;
                        state <= length == 0 ? CRC_LOW : PAYLOAD;
                    end
                    PAYLOAD: begin
                        payload[data_index * 8 +: 8] <= rx_byte;
                        data_index <= data_index + 1'b1;
                        if ({1'b0, data_index} == length - 1'b1)
                            state <= CRC_LOW;
                    end
                    CRC_LOW: begin crc_low <= rx_byte; state <= CRC_HIGH; end
                    CRC_HIGH: begin
                        state <= MARK;
                        pending <= 1;
                        if ({rx_byte, crc_low} == rx_crc)
                            request <= 1;
                        else begin
                            packet_fault <= 1;
                            sending <= 1;
                            pending <= 0;
                            tx_index <= 0;
                            tx_crc <= 16'hffff;
                            tx_id <= 8'hff;
                            tx_length <= 1;
                            tx_payload <= 64'h01;
                        end
                    end
                endcase
            end
            if (response && pending) begin
                pending <= 0;
                sending <= 1;
                tx_index <= 0;
                tx_crc <= 16'hffff;
                tx_id <= response_id;
                tx_length <= response_length;
                tx_payload <= response_data;
            end
            if (tx_push) begin
                if (tx_index != 0 && tx_index < tx_length + 5)
                    tx_crc <= update_crc(tx_crc, tx_byte);
                if (tx_index == tx_length + 6)
                    sending <= 0;
                else
                    tx_index <= tx_index + 1'b1;
            end
        end
    end
endmodule

module room_cpu_peripheral(
    input wire clk, reset, sample,
    input wire [23:0] sample_data,
    output wire [31:0] status, checksum,
    output reg led,
    output wire halted,
    input wire array_request,
    input wire [15:0] request_seed,
    input wire [31:0] array_status, array_value,
    output wire [3:0] array_index,
    output wire array_start,
    output wire [15:0] array_seed,
    output reg [31:0] array_checksum,
    output reg [15:0] array_completed,
    output wire array_completion_write,
    input wire blink,
    input wire [24:0] system_health,
    input wire [31:0] log_count,
    output wire bus_start,
    output wire [7:0] bus_data,
    output reg [24:0] cpu_health,
    output reg [31:0] cpu_log_count,
    output reg [10:0] cpu_score_gap
);
    wire [31:0] fetch_addr, data_addr, store_data;
    wire [3:0] store_mask;
    reg [31:0] rom [0:255];
    initial $readmemh("room_cpu.mem", rom);
    reg [23:0] latest_sample;
    reg [7:0] sample_number;
    reg [31:0] cpu_checksum;
    reg [7:0] transitions;
    reg upper_rom_seen;
    reg upper_ram_seen;
    reg [31:0] scratch [0:31];
    wire [4:0] word_index = data_addr[6:2];
    wire mmio = data_addr[31:4] == 28'h10;
    wire ram = data_addr[31:7] == 0;
    reg [15:0] requested_seed, request_number;
    assign array_index = data_addr[5:2];
    assign array_start = data_addr == 32'h114 && store_mask == 4'b1111;
    assign array_completion_write = data_addr == 32'h11c && store_mask == 4'b1111;
    assign array_seed = store_data[15:0];
    assign bus_start = data_addr == 32'h128 && store_mask == 4'b1111;
    assign bus_data = store_data[7:0];
    wire [31:0] read_data = data_addr == 32'h110 ? {request_number, requested_seed} :
                            data_addr == 32'h114 ? array_status :
                            data_addr == 32'h120 ? {31'b0, blink} :
                            data_addr == 32'h124 ? {sample_number, latest_sample} :
                            data_addr == 32'h128 ? {7'b0, system_health} :
                            data_addr == 32'h12c ? log_count :
                            data_addr[31:6] == 26'h5 ? array_value :
                            mmio ? {8'b0, latest_sample} : ram ? scratch[word_index] : 32'b0;
    wire [31:0] instruction = fetch_addr[31:10] == 0 ? rom[fetch_addr[9:2]] : 32'b0;
    room_rv32i #(.PIPELINED(1), .PC_BITS(10)) cpu(
        clk, reset, fetch_addr, instruction, data_addr, store_data, store_mask, read_data, halted
    );
    assign status = {16'h5256, transitions, 4'b0, upper_ram_seen, upper_rom_seen, halted, led};
    assign checksum = cpu_checksum;
    always @(posedge clk) begin
        if (reset) begin
            latest_sample <= 0;
            sample_number <= 0;
            cpu_health <= 0;
            cpu_log_count <= 0;
            cpu_score_gap <= 0;
            upper_rom_seen <= 0;
            upper_ram_seen <= 0;
            cpu_checksum <= 0;
            transitions <= 0;
            led <= 0;
            request_number <= 0;
            requested_seed <= 0;
            array_checksum <= 0;
            array_completed <= 0;
        end else begin
            if (sample) begin
                latest_sample <= sample_data;
                sample_number <= sample_number + 1'b1;
            end
            if (store_mask == 4'b1111) begin
                if (data_addr == 32'h130) cpu_health <= store_data[24:0];
                if (data_addr == 32'h134) cpu_log_count <= store_data;
                if (data_addr == 32'h138) cpu_score_gap <= store_data[10:0];
                if (data_addr == 32'h13c) begin
                    upper_rom_seen <= store_data[0];
                    upper_ram_seen <= store_data[1];
                end
            end
            if (sample || array_request) begin
                request_number <= request_number + 1'b1;
                requested_seed <= array_request ? request_seed : sample_data[15:0];
            end
            if (data_addr == 32'h118 && store_mask == 4'b1111)
                array_checksum <= store_data;
            if (array_completion_write)
                array_completed <= store_data[31:16];
            if (mmio && store_mask == 4'b1111) begin
                case (data_addr[3:2])
                    1: begin
                        if (led != store_data[0]) transitions <= transitions + 1'b1;
                        led <= store_data[0];
                    end
                    2: cpu_checksum <= store_data;
                    default: ;
                endcase
            end
        end
    end
    generate for (genvar lane = 0; lane < 4; lane = lane + 1) begin : ram_bytes
        always @(posedge clk)
            if (ram && store_mask[lane])
                scratch[word_index][lane*8 +: 8] <= store_data[lane*8 +: 8];
    end endgenerate
endmodule

module room_cpu_peripheral(
    input wire clk, reset, sample,
    input wire [23:0] sample_data,
    output wire [31:0] status, checksum,
    output reg led,
    output wire halted
);
    wire [31:0] fetch_addr, data_addr, store_data;
    wire [3:0] store_mask;
    reg [31:0] rom [0:63];
    initial $readmemh("room_cpu.mem", rom);
    reg [23:0] latest_sample;
    reg [31:0] cpu_checksum;
    reg [7:0] transitions;
    reg [31:0] scratch [0:15];
    wire [3:0] word_index = data_addr[5:2];
    wire mmio = data_addr[31:4] == 28'h10;
    wire ram = data_addr[31:6] == 0;
    wire [31:0] read_data = mmio ? {8'b0, latest_sample} : ram ? scratch[word_index] : 32'b0;
    wire [31:0] instruction = fetch_addr[31:8] == 0 ? rom[fetch_addr[7:2]] : 32'b0;
    room_rv32i #(.PIPELINED(1), .PC_BITS(8)) cpu(
        clk, reset, fetch_addr, instruction, data_addr, store_data, store_mask, read_data, halted
    );
    assign status = {16'h5256, transitions, 6'b0, halted, led};
    assign checksum = cpu_checksum;
    always @(posedge clk) begin
        if (reset) begin
            latest_sample <= 0;
            cpu_checksum <= 0;
            transitions <= 0;
            led <= 0;
        end else begin
            if (sample) latest_sample <= sample_data;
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

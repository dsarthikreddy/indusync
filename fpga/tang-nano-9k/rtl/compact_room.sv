// Tang Nano fit experiment. The classroom safety path remains in Build C.
`timescale 1ns/1ps
module compact_room #(parameter BUS_DEMOS = 0, parameter CLASS_SCORES = 0, parameter ROOM_CPU = 0) (
    input wire clk, s1_n, s2_n, uart_rx_pin,
    output wire uart_tx_pin,
    output wire [5:0] led_n
`ifdef SMARTROOM_HDMI
    ,output wire vid_clk_p, vid_clk_n, vid_b_p, vid_b_n,
                 vid_g_p, vid_g_n, vid_r_p, vid_r_n
`endif
);
    // Clocked by the 27 MHz oscillator. The entire compact SoC shares the
    // divided clock. UART and timebase parameters track that frequency.
    reg clk_half = 0;
    always @(posedge clk) clk_half <= !clk_half;
    wire [7:0] address;
    wire blink;
    wire [16:0] room_health;
    wire [23:0] sample_data;
    wire sample, reset;
    wire authenticate;
    wire [63:0] expected_tag;
    wire log_append, log_ready, array_request, cpu_array_start;
    wire [15:0] cpu_array_seed;
    wire [15:0] cpu_array_completed;
    wire cpu_array_completion_write;
    wire [7:0] extension_command;
    wire extension_write, extension_write_ready;
    reg request_pending, model_pending, model_active, model_a_valid;
    reg [63:0] model_a, model_b;
    wire model_run = extension_write && extension_command == 24;
    wire [31:0] array_status, cpu_array_value, cpu_array_checksum;
    wire [3:0] cpu_array_index;
    reg [31:0] read_data;
    wire [5:0] safety_led_n;
    smartroom_top #(.EXTENDED(1), .CLOCK_HZ(13500000), .BIT_CLOCKS(117)) safety (
        .clk(clk_half), .s1_n(s1_n), .s2_n(s2_n), .uart_rx_pin(uart_rx_pin),
        .uart_tx_pin(uart_tx_pin), .led_n(safety_led_n),
        .extension_addr(address), .extension_sample(sample),
        .extension_data(sample_data), .extension_reset(reset), .extension_read(read_data),
        .extension_auth(authenticate), .extension_tag(expected_tag),
        .extension_log(log_append), .extension_log_ready(log_ready), .extension_array(array_request),
        .extension_blink(blink), .extension_health(room_health),
        .extension_command(extension_command), .extension_write(extension_write),
        .extension_write_ready(extension_write_ready),
        .extension_sample_ready(!ROOM_CPU || !request_pending)
    );
    wire [31:0] cpu0_data, cpu1_data;
    wire [7:0] cpu0_cycles, cpu1_cycles;
    compact_rv32 #(.DOMAIN(1)) cpu0 (clk_half, reset, sample, sample_data, cpu0_data, cpu0_cycles);
    compact_rv32 #(.DOMAIN(2)) cpu1 (clk_half, reset, sample, sample_data, cpu1_data, cpu1_cycles);

    wire [31:0] cpu_status, cpu_checksum;
    wire [24:0] cpu_health, health;
    wire [31:0] cpu_log_count;
    wire [10:0] cpu_score_gap;
    reg [31:0] committed;
    wire cpu_bus_start;
    wire [7:0] cpu_bus_data;
    generate if (ROOM_CPU) begin : programmable
        wire firmware_led, cpu_halted;
        room_cpu_peripheral firmware(clk_half, reset, sample, sample_data,
                                     cpu_status, cpu_checksum, firmware_led, cpu_halted,
                                     array_request || model_run, sample_data[15:0], array_status,
                                     cpu_array_value, cpu_array_index, cpu_array_start,
                                     cpu_array_seed, cpu_array_checksum, cpu_array_completed,
                                     cpu_array_completion_write,
                                     blink, health, committed, cpu_bus_start, cpu_bus_data,
                                     cpu_health, cpu_log_count, cpu_score_gap);
        assign led_n = {safety_led_n[5:1], cpu_halted ? safety_led_n[0] : !firmware_led};
    end else begin : normal_leds
        assign cpu_status = 0;
        assign cpu_checksum = 0;
        assign cpu_array_start = 0;
        assign cpu_array_seed = 0;
        assign cpu_array_index = 0;
        assign cpu_array_checksum = 0;
        assign cpu_array_completed = 0;
        assign cpu_array_completion_write = 0;
        assign cpu_bus_start = 0;
        assign cpu_bus_data = 0;
        assign cpu_health = 0;
        assign cpu_log_count = 0;
        assign cpu_score_gap = 0;
        assign led_n = safety_led_n;
    end endgenerate

    wire [511:0] c_values;
    reg start;
    wire busy, done;
    reg result_ready;
    assign cpu_array_value = c_values[cpu_array_index*32 +: 32];
    assign array_status = {30'b0, result_ready && !start, busy || start};
    reg hmac_start, hmac_ready;
    reg tag_valid, tag_checked, tag_accepted;
    wire hmac_done;
    wire [255:0] mac;
    wire [4:0] bus_result;
    generate if (BUS_DEMOS) begin : buses
        compact_buses demo(clk_half, reset, ROOM_CPU ? cpu_bus_start : sample,
                           ROOM_CPU ? cpu_bus_data : sample_data[7:0], bus_result);
    end else begin : no_buses
        assign bus_result = 0;
    end endgenerate
    // Legacy bench tags use the public key. Attendance can use a
    // write-only per-session key, loaded from a trusted local host.
    reg [127:0] attendance_key;
    reg [1:0] key_parts;
    reg private_session, unacknowledged;
    reg [23:0] hmac_sample;
    reg [63:0] attendance_event;
    reg [255:0] previous_mac;
    reg attendance_hash, dma_active;
    reg [3:0] dma_word;
    reg [31:0] attendance_ram [0:63];
    wire [31:0] next_record = committed + 1'b1;
    wire [351:0] dma_record = {mac, attendance_event, next_record};
    wire log_idle = hmac_ready && !dma_active;
    // Dashboard accent is independent of safety colors and outputs.
    reg [2:0] dashboard_accent;
    wire [1:0] video_status;
`ifndef SMARTROOM_HDMI
    assign video_status = 0;
`endif
    // A small read-only tile map available on both USB and HDMI profiles.
    // Each row contains eight 3-bit RGB pixels, leftmost in bits 2:0.
    reg [23:0] dashboard_row;
    reg [2:0] room_color;
    assign log_ready = log_idle && committed != 32'hffffffff &&
                       (private_session ? !unacknowledged : key_parts == 0);
    wire key_setup = log_idle && committed == 0 && !private_session;
    assign extension_write_ready =
        extension_command == 23 ? ROOM_CPU && !request_pending :
        extension_command == 24 ? ROOM_CPU && !request_pending && model_a_valid :
        extension_command == 25 ? key_setup && key_parts < 2 :
        extension_command == 26 ? key_setup && key_parts == 2 :
        extension_command == 27 ? private_session && unacknowledged && log_idle &&
                                  expected_tag[63:32] == committed :
        extension_command == 30 ? expected_tag[63:59] == 0 : 1'b0;
    assign health = {log_ready, dma_active, bus_result, array_status[1],
                     room_health};
    always @* begin
        case (cpu_health[16:14])
            2: room_color = 3'b010;
            3: room_color = 3'b110;
            4,5: room_color = 3'b100;
            default: room_color = 3'b001;
        endcase
        case (address[2:0])
            1: dashboard_row = {3'b0, {6{dashboard_accent}}, 3'b0};
            3,4: dashboard_row = {3'b0, {6{room_color}}, 3'b0};
            6: dashboard_row = {3'b0, cpu_health[24] ? 3'b010 : 3'b100,
                               3'b0, cpu_health[17] ? 3'b010 : 3'b100,
                               3'b0, cpu_health[19] ? 3'b010 : 3'b100,
                               3'b0, cpu_health[18] ? 3'b010 : 3'b100};
            default: dashboard_row = 0;
        endcase
    end
    // Neither key loading (log_idle) nor the attendance/sample key selector
    // can change during an active digest. Reuse the source key registers.
    hmac_sha256 #(.MAXMSG(45), .HOLD_KEY_AT_SOURCE(1)) digest_engine (
        .clk(clk_half), .rst_n(!reset), .start(hmac_start),
        .key({attendance_hash && private_session ? attendance_key :
              {32'h4a656665, 96'b0}, 384'b0}),
        .msg(attendance_hash ? {8'h41, next_record, attendance_event, previous_mac} : {hmac_sample, 336'b0}),
        .msg_len(attendance_hash ? 6'd45 : 6'd3),
        .mac(mac), .done(hmac_done)
    );
    // Copy eleven words into the ring without CPU instructions. Publish the
    // sequence only after the last word is written.
    always @(posedge clk_half)
        if (dma_active && !reset)
            attendance_ram[{next_record[1:0], dma_word}] <= dma_record[dma_word*32 +: 32];
    reg [15:0] matrix_seed;
    always @(posedge clk_half) begin
        if (reset) begin
            start <= 0;
            request_pending <= 0;
            model_pending <= 0;
            model_active <= 0;
            model_a_valid <= 0;
            key_parts <= 0;
            attendance_key <= 0;
            private_session <= 0;
            unacknowledged <= 0;
            dashboard_accent <= 3'b011;
            matrix_seed <= 0;
            result_ready <= 0;
            hmac_start <= 0;
            hmac_ready <= 1;
            hmac_sample <= 0;
            attendance_event <= 0;
            previous_mac <= 0;
            committed <= 0;
            attendance_hash <= 0;
            dma_active <= 0;
            dma_word <= 0;
            tag_valid <= 0;
            tag_checked <= 0;
            tag_accepted <= 0;
        end else begin
            start <= 0;
            hmac_start <= 0;
            if (cpu_array_completion_write) begin
                request_pending <= 0;
            end
            if (ROOM_CPU && (sample || array_request || model_run)) begin
                request_pending <= 1;
                model_pending <= model_run;
            end
            if (extension_write) begin
                case (extension_command)
                    23: begin model_a <= expected_tag; model_a_valid <= 1; end
                    24: model_b <= expected_tag;
                    25: begin
                        attendance_key <= {attendance_key[63:0], expected_tag};
                        key_parts <= key_parts + 1'b1;
                    end
                    26: begin
                        private_session <= 1;
                        tag_valid <= 0;
                        tag_checked <= 0;
                    end
                    27: unacknowledged <= 0;
                    30: dashboard_accent <= expected_tag[58:56];
                    default: ;
                endcase
            end
            if (hmac_done) begin
                hmac_ready <= 1;
                if (attendance_hash) begin
                    dma_active <= 1;
                    dma_word <= 0;
                end else
                    tag_valid <= 1;
            end
            if (dma_active) begin
                if (dma_word == 4'd10) begin
                    dma_active <= 0;
                    previous_mac <= mac;
                    committed <= next_record;
                    if (private_session) unacknowledged <= 1;
                end else
                    dma_word <= dma_word + 1'b1;
            end
            if (authenticate) begin
                tag_checked <= 1;
                tag_accepted <= tag_valid && expected_tag == mac[255:192];
                tag_valid <= 0;
            end
            if (log_append) begin
                attendance_event <= expected_tag;
                attendance_hash <= 1;
                hmac_start <= 1;
                hmac_ready <= 0;
                tag_valid <= 0;
                tag_checked <= 0;
                tag_accepted <= 0;
            end else if (sample && hmac_ready && !dma_active) begin
                attendance_hash <= 0;
                hmac_sample <= sample_data;
                hmac_start <= 1;
                hmac_ready <= 0;
                tag_valid <= 0;
                tag_checked <= 0;
                tag_accepted <= 0;
            end
            if (done)
                result_ready <= 1;
            if ((ROOM_CPU ? cpu_array_start : sample || array_request) && !busy && !start) begin
                result_ready <= 0;
                start <= 1;
                model_active <= ROOM_CPU && model_pending;
                matrix_seed <= ROOM_CPU ? cpu_array_seed : sample_data[15:0];
            end
        end
    end
    compact_grid grid (
        .clk(clk_half), .reset(reset), .start(start), .seed(matrix_seed),
        .results(c_values), .busy(busy), .done(done),
        .model_active(model_active), .model_a(model_a), .model_b(model_b)
    );
    wire [31:0] class_status;
    generate if (CLASS_SCORES) begin : classifier
        wire [175:0] scores;
        for (genvar cell_index = 0; cell_index < 16; cell_index = cell_index + 1) begin : pack
            assign scores[cell_index*11 +: 11] = c_values[cell_index*32 +: 11];
        end
        wire ready;
        wire [7:0] labels;
        compact_score_labels decode(clk_half, reset, start, done, scores, ready, labels);
        assign class_status = {16'h434c, 7'b0, ready, labels};
    end else begin : no_classifier
        assign class_status = 0;
    end endgenerate
    always @* begin
        if (address[7:6] == 2'b10)
            read_data = committed != 0 && !dma_active && address[3:0] <= 10 &&
                        (committed >= 4 || (address[5:4] != 0 && {30'b0,address[5:4]} <= committed)) ?
                        attendance_ram[address[5:0]] : 32'b0;
        else if (address[7:4] == 4'h4)
            read_data = c_values[address[3:0]*32 +: 32];
        else if (address[7:3] == 5'b01110)
            read_data = {8'b0, dashboard_row};
        else if (address == 8'h58)
            read_data = mac[255:224];
        else if (address == 8'h59)
            read_data = mac[223:192];
        else begin
            case (address)
                8'h50: read_data = {30'b0, result_ready, busy};
                8'h51: read_data = cpu0_data;
                8'h52: read_data = cpu1_data;
                8'h53: read_data = {24'b0,cpu0_cycles};
                8'h54: read_data = {24'b0,cpu1_cycles};
                8'h55: read_data = {30'b0, tag_valid, hmac_ready};
                8'h56: read_data = {25'b0, 1'b1, BUS_DEMOS != 0, bus_result};
                8'h57: read_data = {29'b0, tag_valid, tag_checked, tag_accepted};
                8'h5a: read_data = class_status;
                8'h5b: read_data = cpu_status;
                8'h5c: read_data = cpu_checksum;
                8'h5d: read_data = committed;
                8'h5e: read_data = {16'h4154, 15'b0, log_ready};
                8'h5f: read_data = cpu_array_checksum;
                8'h60: read_data = {16'h4350, cpu_array_completed};
                8'h61: read_data = {7'b0, cpu_health};
                8'h62: read_data = cpu_log_count;
                8'h63: read_data = {21'b0, cpu_score_gap};
                8'h64: read_data = {16'h4d58, 10'b0, key_parts, unacknowledged,
                                    private_session, request_pending, model_a_valid};
                8'h65: read_data = (ROOM_CPU ? 32'd1024 : 32'd0);
                8'h66: read_data = (ROOM_CPU ? 32'd128 : 32'd0);
                8'h67: read_data = {29'b0, dashboard_accent};
                8'h68: read_data = {30'b0, video_status};
                default: read_data = 0;
            endcase
        end
    end
`ifdef SMARTROOM_HDMI
    dashboard_video video(
        .clk27(clk), .soc_clk(clk_half), .soc_reset(reset),
        .status({cpu_health[16:14], cpu_health[24], cpu_health[17],
                 cpu_health[19:18], dashboard_accent}),
        .video_status(video_status),
        .vid_clk_p(vid_clk_p), .vid_clk_n(vid_clk_n), .vid_b_p(vid_b_p),
        .vid_b_n(vid_b_n), .vid_g_p(vid_g_p), .vid_g_n(vid_g_n),
        .vid_r_p(vid_r_p), .vid_r_n(vid_r_n)
    );
`endif
endmodule

module compact_full (
    input wire clk, s1_n, s2_n, uart_rx_pin,
    output wire uart_tx_pin,
    output wire [5:0] led_n
`ifdef SMARTROOM_HDMI
    ,output wire vid_clk_p, vid_clk_n, vid_b_p, vid_b_n,
                 vid_g_p, vid_g_n, vid_r_p, vid_r_n
`endif
);
    compact_room #(.BUS_DEMOS(1), .CLASS_SCORES(1),
`ifdef SMARTROOM_PROGRAMMABLE_CPU
                   .ROOM_CPU(1)
`else
                   .ROOM_CPU(0)
`endif
    ) room (
        .clk(clk), .s1_n(s1_n), .s2_n(s2_n), .uart_rx_pin(uart_rx_pin),
        .uart_tx_pin(uart_tx_pin), .led_n(led_n)
`ifdef SMARTROOM_HDMI
        ,.vid_clk_p(vid_clk_p), .vid_clk_n(vid_clk_n),
         .vid_b_p(vid_b_p), .vid_b_n(vid_b_n), .vid_g_p(vid_g_p), .vid_g_n(vid_g_n),
         .vid_r_p(vid_r_p), .vid_r_n(vid_r_n)
`endif
    );
endmodule

module compact_score_labels (
    input wire clk, reset, start, done,
    input wire [175:0] scores,
    output reg ready,
    output reg [7:0] labels
);
    reg scanning;
    reg [3:0] index;
    reg signed [10:0] best_score;
    reg [1:0] best_column;
    wire signed [10:0] score = scores[index*11 +: 11];
    wire [1:0] column = index[1:0];
    wire better = column == 0 || score > best_score;
    wire [1:0] winner = better ? column : best_column;

    always @(posedge clk) begin
        if (reset || start) begin
            scanning <= 0;
            ready <= 0;
            index <= 0;
            labels <= 0;
            best_score <= 0;
            best_column <= 0;
        end else if (done) begin
            scanning <= 1;
        end else if (scanning) begin
            index <= index + 1'b1;
            if (better) begin
                best_score <= score;
                best_column <= column;
            end
            if (column == 3)
                labels <= {winner, labels[7:2]};
            if (index == 15) begin
                scanning <= 0;
                ready <= 1;
            end
        end
    end
endmodule

// A[row,k] = seed selected by k parity + row + k.
// B[k,col] = the other seed byte - k - col. Skewing the input cancels
// row/column in the arithmetic, avoiding two wide matrix-selector networks.
module compact_grid (
    input wire clk, reset, start,
    input wire [15:0] seed,
    output wire [511:0] results,
    output reg busy, done,
    input wire model_active,
    input wire [63:0] model_a, model_b
);
    reg [3:0] tick;
    reg clear;
    wire signed [3:0] a [0:3][0:4];
    wire signed [3:0] b [0:4][0:3];
    wire [3:0] a_even = seed[11:8] + tick;
    wire [3:0] a_odd  = seed[3:0] + tick;
    wire [3:0] b_even = seed[3:0] - tick;
    wire [3:0] b_odd  = seed[11:8] - tick;
    genvar i, j;
    generate
        for (i = 0; i < 4; i = i + 1) begin : rows
            reg [3:0] a_edge;
            wire [15:0] model_row = model_a[63-i*16 -: 16];
            wire [1:0] model_k = tick[1:0] - 2'(i);
            always @(posedge clk)
                if (reset || clear) a_edge <= 0;
                else if (busy)
                    a_edge <= model_active ? (tick >= i && tick < i+4 ?
                              model_row[15-model_k*4 -: 4] : 4'd0) :
                              (tick >= i && tick < i+8 ?
                              ((tick[0] ^ (i % 2 != 0)) ? a_odd : a_even) : 4'd0);
            assign a[i][0] = a_edge;
            for (j = 0; j < 4; j = j + 1) begin : cols
                wire signed [10:0] sum;
                // Explicit signed partial products keep the INT4 path in fabric
                // and give all sixteen cells identical pipeline semantics.
                reg signed [7:0] product;
`ifdef SMARTROOM_CPU_DSP
                wire [17:0] product_dsp;
                MULT9X9 #(.AREG(1'b0), .BREG(1'b0), .OUT_REG(1'b0),
                          .PIPE_REG(1'b0), .ASIGN_REG(1'b0), .BSIGN_REG(1'b0)) mult (
                    .DOUT(product_dsp), .SOA(), .SOB(),
                    .A({{5{a[i][j][3]}}, a[i][j]}), .B({{5{b[i][j][3]}}, b[i][j]}),
                    .SIA(9'b0), .SIB(9'b0), .ASEL(1'b0), .BSEL(1'b0),
                    .ASIGN(1'b1), .BSIGN(1'b1), .CLK(clk), .CE(1'b1), .RESET(1'b0)
                );
`else
                wire [7:0] sx = {{4{a[i][j][3]}}, a[i][j]};
                wire [7:0] low_pair = (b[i][j][0] ? sx : 8'b0)
                                     + (b[i][j][1] ? sx << 1 : 8'b0);
                wire [7:0] high_pair = (b[i][j][2] ? sx << 2 : 8'b0)
                                      - (b[i][j][3] ? sx << 3 : 8'b0);
`endif
                reg signed [10:0] accumulator;
                reg signed [3:0] a_forward, b_forward;
                always @(posedge clk) begin
                    if (reset || clear) begin
                        accumulator <= 0;
                        product <= 0;
                        a_forward <= 0;
                        b_forward <= 0;
                    end else if (busy) begin
                        accumulator <= accumulator + {{3{product[7]}},product};
`ifdef SMARTROOM_CPU_DSP
                        product <= product_dsp[7:0];
`else
                        product <= low_pair + high_pair;
`endif
                        a_forward <= a[i][j];
                        b_forward <= b[i][j];
                    end
                end
                assign a[i][j+1] = a_forward;
                assign b[i+1][j] = b_forward;
                assign sum = accumulator;
                assign results[(i*4+j)*32 +: 32] = {{21{sum[10]}},sum};
            end
        end
        for (j = 0; j < 4; j = j + 1) begin : columns
            reg [3:0] b_edge;
            wire [15:0] model_column = {model_b[63-j*4 -: 4], model_b[47-j*4 -: 4],
                                        model_b[31-j*4 -: 4], model_b[15-j*4 -: 4]};
            wire [1:0] model_k = tick[1:0] - 2'(j);
            always @(posedge clk)
                if (reset || clear) b_edge <= 0;
                else if (busy)
                    b_edge <= model_active ? (tick >= j && tick < j+4 ?
                              model_column[15-model_k*4 -: 4] : 4'd0) :
                              (tick >= j && tick < j+8 ?
                              ((tick[0] ^ (j % 2 != 0)) ? b_odd : b_even) : 4'd0);
            assign b[0][j] = b_edge;
        end
    endgenerate
    always @(posedge clk) begin
        done <= 0;
        clear <= 0;
        if (reset) begin
            tick <= 0;
            busy <= 0;
        end else if (start && !busy) begin
            tick <= 0;
            clear <= 1;
            busy <= 1;
        end else if (busy && !clear) begin
            tick <= tick + 1'b1;
            if (tick == 15) begin busy <= 0; done <= 1; end
        end
    end
endmodule

// Independent tiny RV32 instruction engines for the compact bench profile.
// This ROM uses LW, ADDI, XOR, SW, JAL. It is a rolling checksum demo, not
// a cryptographic diary. The full RV32I-subset CPU remains in the full SoC.
module compact_rv32 #(parameter [11:0] DOMAIN = 1) (
    input wire clk, reset, event_valid,
    input wire [23:0] event_data,
    output reg [31:0] checksum,
    output reg [7:0] cycles
);
    reg [2:0] pc;
    reg [31:0] registers [0:3];
    reg [31:0] inbox;
    reg pending;
    reg [31:0] instruction;
    wire [1:0] rd = instruction[8:7];
    wire [31:0] lhs = registers[instruction[16:15]];
    wire [31:0] rhs = registers[instruction[21:20]];
    always @* begin
        case (pc)
            0: instruction = 32'h00002083; // lw x1,0(x0)
            1: instruction = {DOMAIN,20'h10113}; // addi x2,x2,domain
            2: instruction = 32'h00114133; // xor x2,x2,x1
            3: instruction = 32'h00202223; // sw x2,4(x0)
            default: instruction = 32'hff1ff06f; // jal x0,-16
        endcase
    end
    always @(posedge clk) begin
        if (reset) begin
            registers[0] <= 0; registers[1] <= 0; registers[2] <= 0; registers[3] <= 0;
            pc <= 0; checksum <= 0; cycles <= 0; inbox <= 0; pending <= 0;
        end else begin
            if (event_valid) begin inbox <= {8'b0,event_data}; pending <= 1; end
            if (pc != 0 || pending) begin
                pc <= pc + 1'b1;
                cycles <= cycles + 1'b1;
                case (instruction[6:0])
                    7'h03: begin
                        registers[rd] <= inbox;
                        if (!event_valid) pending <= 0;
                    end
                    7'h13: registers[rd] <= lhs + {{20{instruction[31]}},instruction[31:20]};
                    7'h33: registers[rd] <= lhs ^ rhs;
                    7'h23: checksum <= rhs;
                    7'h6f: pc <= pc + instruction[24:22];
                    default: pc <= 0;
                endcase
            end
        end
    end
endmodule

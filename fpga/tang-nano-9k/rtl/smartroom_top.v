module smartroom_top #(
    parameter BUILD = 2,
    parameter BENCH = 1,
    parameter CLOCK_HZ = 27000000,
    parameter BIT_CLOCKS = 234,
    parameter DEBOUNCE_MS = 20,
    parameter FIRE_HOLD_MS = 2000,
    parameter ENTRY_MS = 3000,
    parameter LOCKOUT_MS = 30000,
    parameter STARTUP_MS = 1000,
    parameter LINK_MS = 1000,
    parameter SENSOR_MS = 2000,
    parameter HEARTBEAT_MS = 500,
    parameter CADENCE_MIN_MS = 50,
    parameter CADENCE_MAX_MS = 150,
    parameter TEMP_WARN = 40,
    parameter EXTENDED = 0
) (
    input wire clk, s1_n, s2_n, uart_rx_pin,
    output wire uart_tx_pin,
    output wire [5:0] led_n,
    output wire [7:0] extension_addr,
    output wire extension_sample,
    output wire [23:0] extension_data,
    output wire extension_reset,
    output wire extension_auth,
    output wire [63:0] extension_tag,
    output wire extension_log,
    output wire extension_array,
    output wire extension_blink,
    output wire [16:0] extension_health,
    output wire [7:0] extension_command,
    output wire extension_write,
    input wire extension_write_ready,
    input wire extension_sample_ready,
    input wire extension_log_ready,
    input wire [31:0] extension_read
);
    localparam RESET_MODE=0, INITIALIZATION=1, NORMAL=2, WARNING=3,
               EMERGENCY=4, FAILSAFE=5, RECOVERY=6;
    localparam MS_DIV = CLOCK_HZ / 1000;
    localparam US_DIV = CLOCK_HZ / 1000000;
    reg [3:0] startup = 0;
    reg [$clog2(MS_DIV+1)-1:0] ms_count;
    reg [$clog2(US_DIV+1)-1:0] us_count;
    reg [1:0] s1_sync, s2_sync;
    reg [5:0] s2_filter;
    wire reset = !startup[3] || !(|s2_filter);
    wire ms_tick = ms_count == MS_DIV-1;
    wire us_tick = us_count == US_DIV-1;
    always @(posedge clk) begin
        startup <= {startup[2:0], 1'b1};
        if (!startup[3]) begin
            s1_sync <= 2'b11;
            s2_sync <= 2'b11;
            s2_filter <= 6'b111111;
        end else begin
            s1_sync <= {s1_sync[0], s1_n};
            s2_sync <= {s2_sync[0], s2_n};
            if (us_tick)
                s2_filter <= {s2_filter[4:0], s2_sync[1]};
        end
        ms_count <= reset || ms_tick ? 0 : ms_count + 1'b1;
        // Keep the reset filter sampling while the logic is held in reset.
        us_count <= !startup[3] || us_tick ? 0 : us_count + 1'b1;
    end

    wire [7:0] serial_rx, rx_byte, tx_data, packet_tx_data;
    wire serial_valid, framing, rx_empty, rx_full, rx_pop, rx_over, rx_under;
    wire tx_empty, tx_full, tx_busy, tx_over, tx_under, packet_tx_push;
    wire tx_pop = !tx_empty && !tx_busy;
    wire echo_pop = !rx_empty && !tx_full;
    wire [4:0] rx_count, tx_count;
    uart_rx #(.BIT_CLOCKS(BIT_CLOCKS)) serial_receiver (
        .clk(clk), .reset(reset), .rx(uart_rx_pin), .data(serial_rx),
        .valid(serial_valid), .frame_error(framing)
    );
    uart_tx #(.BIT_CLOCKS(BIT_CLOCKS)) serial_transmitter (
        .clk(clk), .reset(reset), .send(tx_pop), .data(tx_data),
        .tx(uart_tx_pin), .busy(tx_busy)
    );
    byte_fifo rx_fifo (
        .clk(clk), .reset(reset), .push(serial_valid), .pop(BUILD == 0 ? echo_pop : rx_pop),
        .data_in(serial_rx), .data_out(rx_byte), .empty(rx_empty), .full(rx_full),
        .overflow(rx_over), .underflow(rx_under), .count(rx_count)
    );
    byte_fifo tx_fifo (
        .clk(clk), .reset(reset), .push(BUILD == 0 ? echo_pop : packet_tx_push), .pop(tx_pop),
        .data_in(BUILD == 0 ? rx_byte : packet_tx_data), .data_out(tx_data),
        .empty(tx_empty), .full(tx_full), .overflow(tx_over), .underflow(tx_under), .count(tx_count)
    );

    wire request, crc_bad, format_bad, packet_timeout;
    wire [7:0] command;
    wire [3:0] length;
    wire [63:0] payload;
    reg response;
    reg [7:0] response_id;
    reg [3:0] response_length;
    reg [63:0] response_data;
    packet_uart packetizer (
        .clk(clk), .reset(reset), .ms_tick(ms_tick), .rx_byte(rx_byte),
        .rx_empty(rx_empty), .rx_pop(rx_pop), .request(request), .command(command), .length(length),
        .payload(payload), .packet_fault(crc_bad), .format_error(format_bad), .partial_timeout(packet_timeout),
        .response(response), .response_id(response_id), .response_length(response_length),
        .response_data(response_data), .tx_full(tx_full), .tx_push(packet_tx_push), .tx_byte(packet_tx_data)
    );

    reg [31:0] elapsed_ms;
    reg [8:0] blink_age;
    reg blink;
    reg [7:0] activity;
    reg [15:0] press_age, hold_age, door_age, exit_age, lock_age;
    reg s1_pressed;
    reg [1:0] failed_attempts;
    reg test_enabled, sensor_seen;
    reg [7:0] sensor_bits, temperature;
    reg sensor_failure;
    reg [15:0] sample_age, heartbeat_age, link_age, startup_age;
    reg hb_seen, hb_value, ever_qualified;
    reg [1:0] hb_good;
    reg critical_latch, emergency_latch;
    reg [15:0] sticky_faults, fault_count;
    wire write_enabled = BUILD == 2 && BENCH && test_enabled;
    wire heartbeat = request && command == 8'h10 && length == 1 && payload[7:0] <= 1 && BUILD == 2;
    wire sample = request && command == 8'h11 && length == 3 && write_enabled &&
                  (EXTENDED == 0 || extension_sample_ready) &&
                  payload[15:8] <= 125 && payload[23:17] == 0;
    assign extension_addr = payload[7:0];
    assign extension_sample = sample;
    assign extension_data = payload[23:0];
    assign extension_reset = reset;
    assign extension_auth = request && command == 8'h14 && length == 8 && EXTENDED != 0 && write_enabled;
    assign extension_tag = {payload[7:0],payload[15:8],payload[23:16],payload[31:24],
                            payload[39:32],payload[47:40],payload[55:48],payload[63:56]};
    wire cadence_ok = heartbeat_age >= CADENCE_MIN_MS && heartbeat_age <= CADENCE_MAX_MS && hb_value != payload[0];
    wire qualified = hb_good == 3 && heartbeat_age < HEARTBEAT_MS;
    wire monitor_active = ever_qualified || startup_age == STARTUP_MS;
    wire link_fault = monitor_active && link_age >= LINK_MS;
    wire hb_fault = monitor_active && !qualified;
    wire stale = sensor_seen && sample_age >= SENSOR_MS;
    wire hazard = |sensor_bits[6:4] || (s1_pressed && hold_age >= FIRE_HOLD_MS);
    wire critical_source = hb_fault || link_fault || stale || sensor_failure || sensor_bits[7];
    wire warning = temperature >= TEMP_WARN || lock_age != 0 || sticky_faults != 0;
    wire [2:0] mode = reset ? RESET_MODE :
                      hazard || emergency_latch ? EMERGENCY :
                      critical_source || critical_latch ? (qualified && !critical_source ? RECOVERY : FAILSAFE) :
                      !qualified ? INITIALIZATION : warning ? WARNING : NORMAL;
    wire press = ms_tick && !s1_sync[1] && !s1_pressed && press_age == DEBOUNCE_MS-1;
    wire exit_request = s1_pressed || (sample && payload[2]);
    wire egress = exit_request || exit_age != 0 || hazard || emergency_latch;
    wire entry = sample && payload[0] && !payload[1] && !payload[7] &&
                 !(|payload[6:4]) && !payload[16] && lock_age == 0 &&
                 (mode == NORMAL || mode == WARNING);
    wire door = egress || (door_age != 0 && !critical_source && !critical_latch);
    wire [7:0] outputs = {qualified, (critical_source || critical_latch), warning,
                          (hazard || emergency_latch), egress, (sensor_bits[3] || egress),
                          (temperature >= TEMP_WARN && !hazard && !emergency_latch &&
                           !critical_latch && !critical_source), door};
    reg [7:0] command_error;
    assign extension_log = request && command == 8'h15 && command_error == 0;
    assign extension_array = request && command == 8'h16 && command_error == 0;
    assign extension_command = command;
    assign extension_write = request && (command >= 23 && command <= 27 || command == 30) &&
                             command_error == 0;
    wire invalid_command = request && (command_error == 2 || command_error == 3 ||
                                       (command_error == 6 && command != 8'h11));
    wire invalid_sample = request && command == 8'h11 && command_error == 6;
    wire [15:0] live_faults = {invalid_command, invalid_sample, sensor_failure, hazard, lock_age != 0, sensor_bits[7],
                              stale, framing, packet_timeout, format_bad, crc_bad,
                              rx_over || tx_over, rx_under || tx_under, link_fault, hb_fault,
                              heartbeat && hb_seen && !cadence_ok};
    wire recover = request && command == 8'h13 && length == 0 && write_enabled &&
                   !hazard && qualified && !critical_source;

    reg [63:0] events [0:31];
    reg [4:0] event_head, event_tail;
    reg [5:0] event_count;
    reg [15:0] event_lost;
    assign extension_blink = elapsed_ms[9];
    assign extension_health = {mode, outputs, event_count};
    reg [15:0] last_faults;
    reg [2:0] last_mode;
    wire pop_event = request && (command == 6 || command == 29) && command_error == 0;
    wire [7:0] event_requests = {request && command == 19 && recover, last_mode != mode,
                                 sample, entry || (sample && payload[1]),
                                 (last_faults ^ live_faults) != 0,
                                 mode == FAILSAFE && last_mode != FAILSAFE,
                                 hazard && last_mode != EMERGENCY,
                                 press || (sample && payload[2])};
    wire [7:0] event_kind;
    priority_events scheduler(.clk(clk), .reset(reset), .requests(event_requests), .grant(event_kind));
    wire push_event = BUILD == 2 && event_kind != 0;
    wire [63:0] event_record = {5'b0, mode, live_faults, event_kind, elapsed_ms};
    reg [31:0] reg_read;
    reg addr_valid;
    always @* begin
        addr_valid = 1;
        case (payload[7:0])
            0: reg_read = 32'h53524f4d;
            1: reg_read = 32'h00010000;
            2: reg_read = {29'b0, mode};
            3: reg_read = {24'b0, outputs};
            4: reg_read = {13'b0, hb_value, hb_good, heartbeat_age};
            5: reg_read = {15'b0, sensor_failure, temperature, sensor_bits};
            6: reg_read = {sticky_faults, live_faults};
            7: reg_read = {16'b0, fault_count};
            8: reg_read = {13'b0, event_tail, 3'b0, event_head, event_count};
            9: reg_read = {22'b0, tx_count, rx_count};
            10: reg_read = {31'b0, test_enabled};
            11: reg_read = {16'b0, sticky_faults};
            12: reg_read = {16'b0, event_lost};
            default: begin
                reg_read = EXTENDED ? extension_read : 32'b0;
                addr_valid = EXTENDED != 0 && ((payload[7:0] >= 8'h40 && payload[7:0] <= 8'h68) ||
                                                payload[7:3] == 5'b01110 ||
                                                payload[7:6] == 2'b10);
            end
        endcase
    end

    always @* begin
        command_error = 0;
        case (command)
            1,2,3,4,5,6,19: if (length != 0) command_error = 2;
            7,16,18: if (length != 1) command_error = 2;
            17: if (length != 3) command_error = 2;
            22: if (length != 2) command_error = 2;
            20,21,23,24,25: if (length != 8) command_error = 2;
            26: if (length != 0) command_error = 2;
            27: if (length != 4) command_error = 2;
            28: if (length != 0) command_error = 2;
            29: if (length != 8) command_error = 2;
            30: if (length != 1) command_error = 2;
            default: command_error = 3;
        endcase
        if (command_error == 0) begin
            if ((command == 16 && BUILD != 2) ||
                (command == 18 && (BUILD != 2 || !BENCH)) ||
                ((command == 17 || command == 19) && !write_enabled) ||
                (command >= 20 && command <= 30 && (EXTENDED == 0 || !write_enabled)))
                command_error = 4;
            else if (((command == 6 || command == 28 || command == 29) && event_count == 0) ||
                     (command == 29 && payload != events[event_head]) || (command == 19 && !recover) ||
                     (command == 21 && !extension_log_ready) ||
                     (EXTENDED != 0 && (command == 17 || command == 22) && !extension_sample_ready) ||
                     ((command >= 23 && command <= 27 || command == 30) && !extension_write_ready))
                command_error = 5;
            else if ((command == 7 && !addr_valid) || (command == 17 && !sample) ||
                     ((command == 16 || command == 18) && payload[7:0] > 1))
                command_error = 6;
        end
    end

    assign led_n = ~{critical_source || critical_latch, hazard || emergency_latch,
                     warning, qualified, activity != 0, blink};
    always @(posedge clk) begin
        response <= 0;
        if (reset) begin
            elapsed_ms <= 0; blink_age <= 0; blink <= 0; activity <= 0;
            press_age <= 0; hold_age <= 0; s1_pressed <= 0;
            door_age <= 0; exit_age <= 0; lock_age <= 0; failed_attempts <= 0;
            test_enabled <= 0; sensor_seen <= 0; sensor_bits <= 0; temperature <= 0;
            sensor_failure <= 0; sample_age <= 0; heartbeat_age <= 0; link_age <= 0;
            startup_age <= 0; hb_seen <= 0; hb_value <= 0; hb_good <= 0; ever_qualified <= 0;
            critical_latch <= 0; emergency_latch <= 0; sticky_faults <= 0; fault_count <= 0;
            response_id <= 0; response_length <= 0; response_data <= 0;
            event_head <= 0; event_tail <= 0; event_count <= 0; event_lost <= 0;
            last_faults <= 0; last_mode <= RESET_MODE;
        end else begin
            last_faults <= live_faults;
            last_mode <= mode;
            if (ms_tick) begin
                elapsed_ms <= elapsed_ms + 1'b1;
                if (blink_age == 499) begin blink_age <= 0; blink <= !blink; end
                else blink_age <= blink_age + 1'b1;
                if (activity != 0) activity <= activity - 1'b1;
                if (door_age != 0) door_age <= door_age - 1'b1;
                if (exit_age != 0) exit_age <= exit_age - 1'b1;
                if (lock_age != 0) lock_age <= lock_age - 1'b1;
                if (heartbeat_age < HEARTBEAT_MS) heartbeat_age <= heartbeat_age + 1'b1;
                if (link_age < LINK_MS) link_age <= link_age + 1'b1;
                if (sample_age < SENSOR_MS) sample_age <= sample_age + 1'b1;
                if (startup_age < STARTUP_MS) startup_age <= startup_age + 1'b1;
                if (s1_sync[1] == !s1_pressed) press_age <= 0;
                else if (press_age == DEBOUNCE_MS-1) begin
                    press_age <= 0;
                    s1_pressed <= !s1_sync[1];
                end else press_age <= press_age + 1'b1;
                if (!s1_pressed || s1_sync[1]) hold_age <= 0;
                else if (hold_age < FIRE_HOLD_MS) hold_age <= hold_age + 1'b1;
            end
            if (serial_valid || tx_pop || framing) activity <= 100;
            if (BUILD == 2) begin
                if (request) link_age <= 0;
                if (heartbeat_age >= HEARTBEAT_MS) hb_good <= 0;
                if (heartbeat) begin
                    hb_seen <= 1;
                    hb_value <= payload[0];
                    heartbeat_age <= 0;
                    if (!hb_seen || !cadence_ok) hb_good <= 1;
                    else if (hb_good != 3) begin
                        hb_good <= hb_good + 1'b1;
                        if (hb_good == 2) ever_qualified <= 1;
                    end
                end
                if (entry) door_age <= ENTRY_MS;
                if (press || (sample && payload[2])) exit_age <= ENTRY_MS;
                if (entry) failed_attempts <= 0;
                if (sample) begin
                    sensor_bits <= payload[7:0] & 8'hf8;
                    temperature <= payload[15:8];
                    sensor_failure <= payload[16];
                    sensor_seen <= 1;
                    sample_age <= 0;
                    if (payload[1] && lock_age == 0) begin
                        if (failed_attempts == 2) begin lock_age <= LOCKOUT_MS; failed_attempts <= 0; end
                        else failed_attempts <= failed_attempts + 1'b1;
                    end
                end
                if (hazard) emergency_latch <= 1;
                if (critical_source) critical_latch <= 1;
                if (recover) begin
                    emergency_latch <= 0;
                    critical_latch <= 0;
                end
            end
            sticky_faults <= (recover ? 16'b0 : sticky_faults) | live_faults;
            if (((live_faults & ~last_faults) != 0 || (request && command_error != 0)) && fault_count != 16'hffff)
                fault_count <= fault_count + 1'b1;
            if (push_event) begin
                events[event_tail] <= event_record;
                event_tail <= event_tail + 1'b1;
            end
            if (pop_event || (push_event && event_count == 32))
                event_head <= event_head + 1'b1;
            if (push_event && !pop_event && event_count == 32 && event_lost != 16'hffff)
                event_lost <= event_lost + 1'b1;
            if (push_event && !pop_event && event_count != 32)
                event_count <= event_count + 1'b1;
            else if (!push_event && pop_event)
                event_count <= event_count - 1'b1;
            if (request) begin
                response <= 1;
                response_id <= command | 8'h80;
                response_length <= 4;
                response_data <= 0;
                if (command_error != 0) begin
                    response_id <= 8'hff;
                    response_length <= 1;
                    response_data <= {56'b0, command_error};
                end else begin
                    case (command)
                        1: response_data <= {40'b0, 1'b0, test_enabled, qualified, 2'b0, mode, 8'b0, outputs};
                        2: response_data <= {32'b0, sticky_faults, live_faults};
                        3: response_data <= {58'b0, event_count};
                        4: response_data <= {61'b0, mode};
                        5: response_data <= {56'b0, outputs};
                        6,28: begin response_length <= 8; response_data <= events[event_head]; end
                        29,30: response_length <= 0;
                        7: response_data <= {32'b0, reg_read};
                        16,17,18,19,20,21,22,23,24,25,26,27: begin
                            response_length <= 0;
                            if (command == 18) test_enabled <= payload[0];
                        end
                        default: ;
                    endcase
                end
            end
        end
    end
endmodule

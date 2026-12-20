// esp32_supervisor.sv - watches the ESP32-S3's health through its heartbeat packets and takes over when it fails.
//   Detect (no / frozen / restarting heartbeat, low memory, corrupted link) -> Diagnose cause -> Isolate (ignore ESP32)
//   -> FPGA takeover of the door -> Recover (pulse ESP32 EN reset, growing wait) -> Verify (N healthy beats) -> Hand back.
// After MAX_RETRIES failed restarts it reports NEEDS REPAIR and keeps running the door (it cannot fix broken hardware).
// Heartbeat payload from the ESP32: counter[15:0] (main-loop count), free heap in KB, flags.
`timescale 1ns/1ps
module esp32_supervisor #(
  parameter logic [31:0] BOOT_GRACE    = 32'd1_000_000_000,  // 10 s for the first heartbeat after power-up
  parameter logic [31:0] SUSPECT_TIME  = 32'd150_000_000,    // 1.5 s without a heartbeat -> suspect
  parameter logic [31:0] FAIL_TIME     = 32'd300_000_000,    // 3 s -> failed
  parameter logic [31:0] RESET_PULSE   = 32'd10_000_000,     // 100 ms EN low
  parameter logic [31:0] BOOT_TIME     = 32'd500_000_000,    // 5 s to boot (doubles each retry)
  parameter int          VERIFY_N      = 3,                  // healthy beats needed before handing back
  parameter int          MAX_RETRIES   = 3,
  parameter int          STUCK_N       = 3,                  // beats with a frozen counter = stuck loop
  parameter logic [7:0]  HEAP_LOW_KB   = 8'd20,
  parameter int          HEAP_LOW_N    = 3,
  parameter int          REBOOT_N      = 2,                  // unexpected restarts inside the window = reboot loop
  parameter logic [31:0] REBOOT_WINDOW = 32'd3_000_000_000,
  parameter int          DUR_SHIFT     = 17                  // incident duration unit = 2^17 clocks (1.3 ms)
)(
  input  logic        clk, rst_n,
  input  logic        hb_valid,                // a heartbeat packet arrived (CRC already checked)
  input  logic [15:0] hb_count,
  input  logic [7:0]  hb_heap_kb,
  input  logic        link_quarantine,
  input  logic        force_maint,             // planned maintenance (e.g. ESP32 firmware update)
  output logic        takeover,                // FPGA controls the door, ESP32 inputs ignored
  output logic        esp_en_n,                // to the ESP32 EN pin (low = reset)
  output logic [2:0]  mode,
  output logic [3:0]  cause,
  output logic [3:0]  retries,
  output logic        low_mem,
  output logic [7:0]  last_heap,
  output logic        ev_warn, ev_takeover, ev_recovered, ev_repair,   // pulses
  output logic        inc_push,                // incident record ready
  output logic [31:0] inc_data                 // {cause, outcome, retries, 4'b0, duration[15:0]}
);
  localparam logic [2:0] M_BOOT = 3'd0, M_NORMAL = 3'd1, M_SUSPECT = 3'd2, M_RESET = 3'd3,
                         M_WAITBOOT = 3'd4, M_VERIFY = 3'd5, M_REPAIR = 3'd6, M_MAINT = 3'd7;
  localparam logic [3:0] C_NONE = 4'd0, C_NO_HB = 4'd1, C_STUCK = 4'd2, C_LINK = 4'd3, C_REBOOT = 4'd4, C_LOWMEM = 4'd5;
  localparam logic [3:0] O_RECOVERED = 4'd1, O_REPAIR = 4'd2, O_REPAIRED = 4'd3;   // 3 = fixed by a person

  logic [31:0] hb_t, wait_t, inc_t, rb_t, limit;
  logic [15:0] last_cnt;
  logic        have_last;
  logic [7:0]  stuck_run, heap_run, rb_cnt, good_n;
  logic        good, stuck_beat, reboot_beat, from_repair;

  assign good        = hb_valid && (!have_last || hb_count == last_cnt + 16'd1 || hb_count > last_cnt + 16'd1);
  assign stuck_beat  = hb_valid && have_last && (hb_count == last_cnt);
  assign reboot_beat = hb_valid && have_last && (hb_count < last_cnt);
  assign limit       = BOOT_TIME << retries;                         // exponential back-off

  task automatic start_takeover(input logic [3:0] c);
    takeover <= 1'b1; cause <= c; retries <= '0; inc_t <= '0; ev_takeover <= 1'b1;
    mode <= M_RESET; wait_t <= '0; esp_en_n <= 1'b0; have_last <= 1'b0;
  endtask

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      mode <= M_BOOT; takeover <= 1'b0; esp_en_n <= 1'b1; cause <= C_NONE; retries <= '0; low_mem <= 1'b0; last_heap <= '0;
      hb_t <= '0; wait_t <= '0; inc_t <= '0; rb_t <= '0; last_cnt <= '0; have_last <= 1'b0;
      stuck_run <= '0; heap_run <= '0; rb_cnt <= '0; good_n <= '0; from_repair <= 1'b0;
      {ev_warn, ev_takeover, ev_recovered, ev_repair, inc_push} <= '0; inc_data <= '0;
    end else begin
      {ev_warn, ev_takeover, ev_recovered, ev_repair, inc_push} <= '0;
      hb_t  <= (good || reboot_beat) ? 32'd0 : hb_t + 1;
      inc_t <= inc_t + 1;
      if (rb_cnt != 0) begin rb_t <= rb_t + 1; if (rb_t >= REBOOT_WINDOW) begin rb_cnt <= '0; rb_t <= '0; end end
      if (hb_valid) begin
        last_cnt <= hb_count; have_last <= 1'b1; last_heap <= hb_heap_kb;
        if (hb_heap_kb < HEAP_LOW_KB) begin
          if (int'(heap_run) + 1 >= HEAP_LOW_N && !low_mem) begin low_mem <= 1'b1; ev_warn <= 1'b1; end   // predictive warning
          if (heap_run != 8'hFF) heap_run <= heap_run + 1'b1;
        end else begin heap_run <= '0; low_mem <= 1'b0; end
        stuck_run <= stuck_beat ? stuck_run + 1'b1 : 8'd0;
      end

      if (force_maint && mode != M_MAINT) begin                       // planned hand-over (no reset, no incident)
        mode <= M_MAINT; takeover <= 1'b1; esp_en_n <= 1'b1;
      end else case (mode)
        M_BOOT: if (good) mode <= M_NORMAL;
                else if (hb_t >= BOOT_GRACE) start_takeover(C_NO_HB);      // ESP32 never started
        M_NORMAL, M_SUSPECT: begin
          if (stuck_beat && int'(stuck_run) + 1 >= STUCK_N) start_takeover(C_STUCK);
          else if (reboot_beat && int'(rb_cnt) + 1 >= REBOOT_N) start_takeover(C_REBOOT);
          else begin
            if (reboot_beat) begin rb_cnt <= rb_cnt + 1'b1; rb_t <= '0; end
            if (good || reboot_beat) mode <= M_NORMAL;
            else if (hb_t >= FAIL_TIME) start_takeover(link_quarantine ? C_LINK : (low_mem ? C_LOWMEM : C_NO_HB));
            else if (hb_t >= SUSPECT_TIME && mode == M_NORMAL) begin mode <= M_SUSPECT; ev_warn <= 1'b1; end
          end
        end
        M_RESET: begin                                                // hold the ESP32 in reset
          wait_t <= wait_t + 1;
          if (wait_t >= RESET_PULSE - 1) begin esp_en_n <= 1'b1; wait_t <= '0; mode <= M_WAITBOOT; end
        end
        M_WAITBOOT: begin
          wait_t <= wait_t + 1;
          if (hb_valid) begin mode <= M_VERIFY; good_n <= 8'd1; end
          else if (wait_t >= limit) begin
            if (int'(retries) + 1 >= MAX_RETRIES) begin
              retries <= retries + 1'b1; mode <= M_REPAIR; ev_repair <= 1'b1; inc_push <= 1'b1;
              inc_data <= {cause, O_REPAIR, 4'(retries + 1'b1), 4'd0, 16'(inc_t >> DUR_SHIFT)};
            end else begin retries <= retries + 1'b1; mode <= M_RESET; wait_t <= '0; esp_en_n <= 1'b0; end
          end
        end
        M_VERIFY: begin
          if (stuck_beat || reboot_beat || hb_t >= FAIL_TIME) begin   // not healthy yet: try again
            if (int'(retries) + 1 >= MAX_RETRIES) begin
              retries <= retries + 1'b1; mode <= M_REPAIR; ev_repair <= 1'b1; inc_push <= 1'b1;
              inc_data <= {cause, O_REPAIR, 4'(retries + 1'b1), 4'd0, 16'(inc_t >> DUR_SHIFT)};
            end else begin retries <= retries + 1'b1; mode <= M_RESET; wait_t <= '0; esp_en_n <= 1'b0; have_last <= 1'b0; end
          end else if (good) begin
            if (int'(good_n) + 1 >= VERIFY_N) begin                  // healthy again: hand control back
              mode <= M_NORMAL; takeover <= 1'b0; ev_recovered <= 1'b1; inc_push <= 1'b1; rb_cnt <= '0;
              inc_data <= {cause, from_repair ? O_REPAIRED : O_RECOVERED, retries, 4'd0, 16'(inc_t >> DUR_SHIFT)};
              from_repair <= 1'b0;
            end else good_n <= good_n + 1'b1;
          end
        end
        M_REPAIR: if (hb_valid) begin mode <= M_VERIFY; good_n <= 8'd1; retries <= '0; from_repair <= 1'b1; end   // replaced board
        M_MAINT: if (!force_maint) begin
          if (good) begin mode <= M_NORMAL; takeover <= 1'b0; end
          else if (hb_t >= FAIL_TIME) start_takeover(C_NO_HB);           // did not come back after the update
        end
        default: mode <= M_NORMAL;
      endcase
    end
  end
endmodule

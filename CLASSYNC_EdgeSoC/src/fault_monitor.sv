// fault_monitor.sv - the self-healing guard. Counts every kind of fault and reacts:
//  * 4 bad packets in a row (CRC / invalid)  -> QUARANTINE the link for QUAR_TIME (only emergencies get in)
//  * the same sensor snapshot STUCK_LIMIT times in a row -> STUCK SENSOR fault
//  * Mini-TPU busy longer than WD_LIMIT -> WATCHDOG aborts it so the rest of the chip keeps working
`timescale 1ns/1ps
module fault_monitor #(
  parameter int          QUAR_THRESH = 4,
  parameter logic [31:0] QUAR_TIME   = 32'd10_000_000,
  parameter int          STUCK_LIMIT = 5,
  parameter logic [31:0] WD_LIMIT    = 32'd10_000
)(
  input  logic clk, rst_n, clear_stats,
  input  logic ev_ok, ev_crc, ev_timeout, ev_overflow, ev_invalid, ev_quar_drop,
  input  logic row_done, row_stuck,
  input  logic tpu_busy,
  output logic quarantine, quar_enter, wd_abort, fault_pulse,
  output logic [31:0] crc_cnt, timeout_cnt, ovf_cnt, invalid_cnt, stuck_cnt, wd_cnt, dropq_cnt
);
  logic [7:0]  bad_run, stuck_run;
  logic [31:0] qt, busy_t;
  logic        stuck_fault;
  assign fault_pulse = ev_crc | ev_timeout | ev_overflow | ev_invalid | stuck_fault | wd_abort;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      quarantine <= 1'b0; quar_enter <= 1'b0; wd_abort <= 1'b0; stuck_fault <= 1'b0;
      bad_run <= '0; stuck_run <= '0; qt <= '0; busy_t <= '0;
      {crc_cnt, timeout_cnt, ovf_cnt, invalid_cnt, stuck_cnt, wd_cnt, dropq_cnt} <= '0;
    end else begin
      quar_enter <= 1'b0; wd_abort <= 1'b0; stuck_fault <= 1'b0;
      if (clear_stats) {crc_cnt, timeout_cnt, ovf_cnt, invalid_cnt, stuck_cnt, wd_cnt, dropq_cnt} <= '0;
      else begin
        if (ev_crc)       crc_cnt     <= crc_cnt + 1;
        if (ev_timeout)   timeout_cnt <= timeout_cnt + 1;
        if (ev_overflow)  ovf_cnt     <= ovf_cnt + 1;
        if (ev_invalid)   invalid_cnt <= invalid_cnt + 1;
        if (ev_quar_drop) dropq_cnt   <= dropq_cnt + 1;
        if (stuck_fault)  stuck_cnt   <= stuck_cnt + 1;
        if (wd_abort)     wd_cnt      <= wd_cnt + 1;
      end
      // quarantine (isolate a misbehaving link, then recover by itself)
      if (ev_ok) bad_run <= '0;
      else if (ev_crc || ev_invalid) begin
        if (int'(bad_run) + 1 >= QUAR_THRESH) begin
          bad_run <= '0;
          if (!quarantine) quar_enter <= 1'b1;
          quarantine <= 1'b1; qt <= '0;
        end else bad_run <= bad_run + 1'b1;
      end
      if (quarantine) begin
        qt <= qt + 1;
        if (qt >= QUAR_TIME - 1) quarantine <= 1'b0;
      end
      // stuck sensor
      if (row_done) begin
        if (!row_stuck) stuck_run <= '0;
        else begin
          if (int'(stuck_run) + 2 == STUCK_LIMIT) stuck_fault <= 1'b1;   // previous + this = STUCK_LIMIT identical
          if (stuck_run != 8'hFF) stuck_run <= stuck_run + 1'b1;
        end
      end
      // TPU watchdog
      if (!tpu_busy) busy_t <= '0;
      else begin
        busy_t <= busy_t + 1;
        if (busy_t == WD_LIMIT - 1) wd_abort <= 1'b1;
      end
    end
  end
endmodule

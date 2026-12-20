// packet_engine.sv - receives packets from the ESP32 byte by byte, checks them (CRC-8, type, length),
// stores the payload in the packet buffer and hands a small "ticket" (descriptor) to the scheduler.
// Recovery: a packet that stops in the middle is abandoned after TIMEOUT clocks (no lock-up).
// Isolation: while quarantined, only emergency packets and register commands are accepted.
`timescale 1ns/1ps
module packet_engine import edgesoc_pkg::*; #(
  parameter logic [31:0] TIMEOUT = 32'd100_000      // 1 ms at 100 MHz between bytes
)(
  input  logic        clk, rst_n,
  input  logic [7:0]  s_tdata,                     // AXI-Stream style input
  input  logic        s_tvalid,
  output logic        s_tready,
  input  logic        quarantine,
  input  logic        alloc_ok,
  input  logic [3:0]  used_count,                  // slots in use (1 slot is kept for commands/emergencies)
  input  logic [2:0]  alloc_slot,
  output logic        alloc,
  output logic        wr_en,
  output logic [2:0]  wr_slot,
  output logic [4:0]  wr_idx,
  output logic [7:0]  wr_data,
  output logic        free_a,
  output logic [2:0]  free_a_slot,
  input  logic [4:0]  q_full,                      // [4] = control lane
  output logic        enq_valid,
  output desc_t       enq_desc,
  output logic        ev_ok, ev_crc, ev_timeout, ev_overflow, ev_invalid, ev_quar_drop   // 1-clock pulses
);
  typedef enum logic [2:0] {S_SYNC, S_HDR, S_SEQ, S_LEN, S_PAY, S_CRC} st_t;
  st_t st;
  logic [7:0]  crc, seq;
  logic [3:0]  ptype;
  logic [1:0]  prio;
  logic [5:0]  len, cnt;
  logic        bad, have_slot;
  logic [2:0]  slot;
  logic [31:0] tmr;
  logic        take, len_ok, exempt;

  assign s_tready = 1'b1;                          // never stalls the sender: drops instead
  assign take     = s_tvalid;
  assign len_ok   = (s_tdata <= 8'd32) && (s_tdata[5:0] == expected_len(ptype));
  assign alloc    = (st == S_LEN) && take && len_ok && !bad && alloc_ok && (exempt || used_count < 4'd7);
  assign wr_en    = (st == S_PAY) && take && have_slot;
  assign wr_slot  = slot;
  assign wr_idx   = cnt[4:0];
  assign wr_data  = s_tdata;
  assign exempt   = (prio == P_EMERGENCY) || (ptype == T_REG_RD) || (ptype == T_REG_WR) || (ptype == T_PING) || (ptype == T_HEARTBEAT) || (ptype == T_AUTH);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st <= S_SYNC; crc <= '0; seq <= '0; ptype <= '0; prio <= '0; len <= '0; cnt <= '0;
      bad <= 1'b0; have_slot <= 1'b0; slot <= '0; tmr <= '0;
      free_a <= 1'b0; free_a_slot <= '0; enq_valid <= 1'b0; enq_desc <= '0;
      {ev_ok, ev_crc, ev_timeout, ev_overflow, ev_invalid, ev_quar_drop} <= '0;
    end else begin
      free_a <= 1'b0; enq_valid <= 1'b0;
      {ev_ok, ev_crc, ev_timeout, ev_overflow, ev_invalid, ev_quar_drop} <= '0;
      if (take) tmr <= '0;
      else if (st != S_SYNC) tmr <= tmr + 1'b1;

      if (!take && st != S_SYNC && tmr >= TIMEOUT - 1) begin       // sender stopped mid-packet: recover
        ev_timeout <= 1'b1;
        if (have_slot) begin free_a <= 1'b1; free_a_slot <= slot; end
        have_slot <= 1'b0; st <= S_SYNC;
      end else if (take) begin
        case (st)
          S_SYNC: if (s_tdata == SYNC) begin st <= S_HDR; crc <= '0; bad <= 1'b0; have_slot <= 1'b0; end
          S_HDR: begin
            ptype <= s_tdata[7:4]; prio <= s_tdata[1:0];
            bad   <= !valid_type(s_tdata[7:4]);
            crc   <= crc8_upd(crc, s_tdata); st <= S_SEQ;
          end
          S_SEQ: begin seq <= s_tdata; crc <= crc8_upd(crc, s_tdata); st <= S_LEN; end
          S_LEN: begin
            crc <= crc8_upd(crc, s_tdata); cnt <= '0;
            if (s_tdata > 8'd32) begin ev_invalid <= 1'b1; st <= S_SYNC; end          // impossible length
            else begin
              len <= s_tdata[5:0];
              if (!len_ok) bad <= 1'b1;
              if (alloc) begin slot <= alloc_slot; have_slot <= 1'b1; end
              st <= (s_tdata == 8'd0) ? S_CRC : S_PAY;
            end
          end
          S_PAY: begin
            crc <= crc8_upd(crc, s_tdata); cnt <= cnt + 1'b1;
            if (cnt == len - 1'b1) st <= S_CRC;
          end
          S_CRC: begin
            st <= S_SYNC;
            if (crc != s_tdata)          ev_crc <= 1'b1;
            else if (bad)                ev_invalid <= 1'b1;
            else if (!have_slot)         ev_overflow <= 1'b1;   // packet buffer full
            else if (quarantine && !exempt) ev_quar_drop <= 1'b1;
            else if (ptype != T_SENSOR ? q_full[4] : q_full[{1'b0, prio}]) ev_overflow <= 1'b1;   // queue full
            else begin
              enq_valid <= 1'b1; ev_ok <= 1'b1;
              enq_desc.ptype <= ptype; enq_desc.prio <= prio; enq_desc.slot <= slot;
              enq_desc.len <= len; enq_desc.tstamp <= 16'd0; enq_desc.seq <= seq;
            end
            if (have_slot && !((crc == s_tdata) && !bad && !(quarantine && !exempt) && !(ptype != T_SENSOR ? q_full[4] : q_full[{1'b0, prio}]))) begin
              free_a <= 1'b1; free_a_slot <= slot;                // packet rejected: give the slot back
            end
            have_slot <= 1'b0;
          end
          default: st <= S_SYNC;
        endcase
      end
    end
  end
endmodule

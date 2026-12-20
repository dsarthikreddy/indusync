// can_node.sv - CAN 2.0A (11-bit ID) controller for the building bus: every room's FPGA sits on one 2-wire bus.
// Implements: SOF/ID/RTR/IDE/r0/DLC/data/CRC-15/delimiters/ACK/EOF/intermission, bit stuffing + destuffing,
// bitwise arbitration (lowest ID wins, loser retries automatically), ACK by receivers, retry if not acknowledged.
// Simplified (honest): hard sync on start-of-frame only (no re-sync), no error frames / error counters (a bad frame
// is simply not acknowledged, so the sender retries).
`timescale 1ns/1ps
module can_node #(parameter int BIT_T = 200, parameter int MAX_RETRY = 8) (   // 100 MHz / 200 = 500 kbit/s
  input  logic        clk, rst_n,
  input  logic        can_rx,                       // bus level (wired-AND of all nodes)
  output logic        can_tx,                       // 0 = dominant, 1 = recessive
  input  logic        tx_req,                       // pulse: send this frame
  input  logic [10:0] tx_id,
  input  logic [3:0]  tx_dlc,
  input  logic [63:0] tx_data,
  output logic        tx_busy, tx_done, tx_fail,
  output logic        rx_valid,
  output logic [10:0] rx_id,
  output logic [3:0]  rx_dlc,
  output logic [63:0] rx_data,
  output logic        rx_err                        // pulse: CRC / stuffing error seen
);
  typedef enum logic [2:0] {IDLE, FRAME, CDEL, ACKS, ADEL, EOFS} st_t;
  st_t st;
  logic [15:0] cnt;
  logic [10:0] id_q; logic [3:0] dlc_q; logic [63:0] dat_q; logic [3:0] retries;
  logic        pending, txing, own, prev_rx, last_bit, stuff_next, crc_ok, acked, drive;
  logic [2:0]  same;
  logic [7:0]  k, kend, idle_n;
  logic [3:0]  fdlc;                               // length of the frame currently on the bus
  logic [14:0] crc, crc_rx;
  logic        smp, drv_pt;
  assign smp    = (cnt == 16'(BIT_T / 2));
  assign drv_pt = (cnt == 16'd0);
  assign tx_busy = pending;

  function automatic logic field_bit(input logic [7:0] kk);          // the bit our frame has at destuffed index kk
    if (kk == 0) return 1'b0;                                         // SOF
    if (kk <= 11) return id_q[11 - kk];
    if (kk <= 14) return 1'b0;                                        // RTR, IDE, r0
    if (kk <= 18) return dlc_q[18 - kk];
    if (kk < 19 + 8 * dlc_q) return dat_q[63 - (kk - 19)];
    return crc[14 - (kk - (19 + 8 * dlc_q))];                         // CRC (frozen by then)
  endfunction

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st <= IDLE; cnt <= '0; pending <= 1'b0; txing <= 1'b0; own <= 1'b0; prev_rx <= 1'b1; last_bit <= 1'b1; stuff_next <= 1'b0;
      same <= '0; k <= '0; kend <= 8'd34; fdlc <= '0; idle_n <= '0; crc <= '0; crc_rx <= '0; crc_ok <= 1'b0; acked <= 1'b0; drive <= 1'b1;
      can_tx <= 1'b1; id_q <= '0; dlc_q <= '0; dat_q <= '0; retries <= '0;
      {tx_done, tx_fail, rx_valid, rx_err} <= '0; rx_id <= '0; rx_dlc <= '0; rx_data <= '0;
    end else begin
      {tx_done, tx_fail, rx_valid, rx_err} <= '0;
      prev_rx <= can_rx;
      cnt <= (cnt == 16'(BIT_T - 1)) ? 16'd0 : cnt + 1'b1;
      if (tx_req && !pending) begin pending <= 1'b1; id_q <= tx_id; dlc_q <= (tx_dlc > 4'd8) ? 4'd8 : tx_dlc; dat_q <= tx_data; retries <= '0; end
      case (st)
        IDLE: begin
          can_tx <= 1'b1;
          if (smp) idle_n <= can_rx ? ((idle_n == 8'hFF) ? idle_n : idle_n + 1'b1) : 8'd0;
          if (!can_rx && prev_rx) begin                               // someone else started: hard sync
            cnt <= 16'd2; st <= FRAME; txing <= 1'b0; own <= 1'b0; k <= '0; crc <= '0; same <= '0; stuff_next <= 1'b0;
          end else if (drv_pt && pending && idle_n >= 8'd11) begin    // bus free: start our frame (SOF)
            can_tx <= 1'b0; drive <= 1'b0; st <= FRAME; txing <= 1'b1; own <= 1'b1; k <= '0; crc <= '0; same <= '0; stuff_next <= 1'b0;
          end
        end
        FRAME: begin
          if (drv_pt && txing && k != 0) begin                       // drive our next bit
            drive <= stuff_next ? !last_bit : field_bit(k); can_tx <= stuff_next ? !last_bit : field_bit(k);
          end else if (drv_pt && !txing) can_tx <= 1'b1;
          if (smp) begin
            if (stuff_next) begin                                     // this bit must be the stuff bit
              stuff_next <= 1'b0; same <= 3'd1; last_bit <= can_rx;
              if (can_rx == last_bit) begin rx_err <= 1'b1; st <= IDLE; idle_n <= '0; txing <= 1'b0; end   // stuff error
            end else begin
              if (txing && k >= 1 && k <= 12 && drive && !can_rx) txing <= 1'b0;   // lost arbitration -> listen
              if (txing && k > 12 && can_rx != drive) begin                           // BIT ERROR: wire differs from what we sent
                txing <= 1'b0; st <= IDLE; idle_n <= '0; can_tx <= 1'b1; rx_err <= 1'b1;
                if (int'(retries) + 1 >= MAX_RETRY) begin tx_fail <= 1'b1; pending <= 1'b0; end else retries <= retries + 1'b1;
              end
              if (k == 0 || can_rx != last_bit) same <= 3'd1; else same <= same + 1'b1;
              if (k != 0 && can_rx == last_bit && same == 3'd4) stuff_next <= 1'b1;
              last_bit <= can_rx;
              if (k < 19 + 8 * fdlc || k <= 18) crc <= {crc[13:0], 1'b0} ^ ((crc[14] ^ can_rx) ? 15'h4599 : 15'h0);
              if (k >= 1 && k <= 11) rx_id <= {rx_id[9:0], can_rx};
              if (k >= 15 && k <= 18) rx_dlc <= {rx_dlc[2:0], can_rx};
              if (k == 18) fdlc <= ({rx_dlc[2:0], can_rx} > 4'd8) ? 4'd8 : {rx_dlc[2:0], can_rx};
              if (k >= 19 && k < 19 + 8 * fdlc) rx_data <= {rx_data[62:0], can_rx};
              if (k >= 19 + 8 * fdlc) crc_rx <= {crc_rx[13:0], can_rx};
              k <= k + 1'b1;
            end
          end
          // leave the stuffed part after the last CRC bit (and its possible stuff bit)
          if (smp && !stuff_next && k > 18 && k == 8'(19 + 8 * fdlc + 15) - 1'b1 && !(can_rx == last_bit && same == 3'd4)) st <= CDEL;
          if (smp && stuff_next && k > 18 && k == 8'(19 + 8 * fdlc + 15)) st <= CDEL;
        end
        CDEL: begin
          if (drv_pt) can_tx <= 1'b1;
          if (smp) begin crc_ok <= (crc_rx == crc); st <= ACKS; end
        end
        ACKS: begin
          if (drv_pt) can_tx <= (txing || !crc_ok) ? 1'b1 : 1'b0;     // receivers with a good CRC acknowledge
          if (smp) begin acked <= !can_rx; if (!crc_ok && !txing) rx_err <= 1'b1; st <= ADEL; end
        end
        ADEL: begin if (drv_pt) can_tx <= 1'b1; if (smp) begin st <= EOFS; k <= '0; end end
        EOFS: begin
          if (drv_pt) can_tx <= 1'b1;
          if (smp) begin
            k <= k + 1'b1;
            if (k == 8'd9) begin                                      // 7 EOF + 3 intermission bits
              st <= IDLE; idle_n <= 8'd11;
              if (txing) begin
                if (acked) begin tx_done <= 1'b1; pending <= 1'b0; end
                else if (int'(retries) + 1 >= MAX_RETRY) begin tx_fail <= 1'b1; pending <= 1'b0; end
                else retries <= retries + 1'b1;
              end else if (crc_ok) begin rx_valid <= 1'b1; rx_dlc <= fdlc; rx_data <= rx_data << (64 - 8 * int'(fdlc)); end
              txing <= 1'b0;
            end
          end
        end
        default: st <= IDLE;
      endcase
    end
  end
endmodule

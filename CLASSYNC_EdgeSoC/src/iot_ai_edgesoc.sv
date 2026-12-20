// iot_ai_edgesoc.sv - TOP: "IoT-AI EdgeSoC" = your Smart Room Controller + a small AI system-on-chip.
//   ESP32 --packets--> packet engine -> priority scheduler -> DMA -> Mini-TPU (AI) / registers
//   results, answers and room events --packets--> ESP32.   Fault monitor + interrupts + performance counters.
// Register map (REG_RD / REG_WR packets, 32-bit):
//  00 ID 'ESOC'  01 VERSION  02 STATUS  03 IRQ_PENDING (write 1 to clear)  04 IRQ_MASK  05 CONTROL (b0 TPU on, b1 clear stats)
//  06 RX_OK  07 RX_DROPPED  08 CRC_ERRORS  09 TIMEOUTS  0A OVERFLOWS  0B INVALID  0C STUCK_SENSOR  0D WATCHDOG
//  0E TPU_BATCHES  0F TPU_BUSY_CYCLES  10 MAX_LAT_EMERGENCY  11 MAX_LAT_NORMAL  12 MAX_LAT_BACKGROUND
//  13 LAST_RESULT {seq,class}  14 ROOM_STATUS  15 RESULTS_LOST  16 QUARANTINE_DROPS
//  17 ESP32_HEALTH {heap, retries, cause, mode, low_mem, takeover}  18 INCIDENT (reading takes the oldest)  19 INCIDENTS_WAITING
//  20-23 ALLOWED CARD UIDs (used in takeover)  24 TAKEOVER_POLICY (0 card-only, 1 lockdown)  25 TAKEOVER_STATS {granted, cards read}
//  CONTROL bit2 = planned maintenance hand-over (FPGA runs the door while the ESP32 is updated)
//  26 SECURITY_STATUS {model_ok, enforce, session_ready, rng_fail, rng_ready, boot_ok, boot_done, tamper, key_valid}
//  27 SESSION_ID  28 LAST_AUTH_COUNTER  29 AUTH_FAILURES  2A RANDOM_WORD (each read = new number)  2B REPLAYS  2C TAMPER_EVENTS
//  30-37 KEY words (service jumper only)  38 KEY_COMMIT  39 ENFORCE (write 1: signatures required, cannot be undone)
//  2D DIARY_SEAL (hash-chain seal from the CPU cluster)  2E DIARY_BLOCKS  2F CPU_STATUS {illegal[1:0], alive[1:0]}
//  3A CAN_STATUS {fails[7:0], tx[11:0], rx[11:0]}  3B LINKS {hss_up, eth_rx_good[14:0], eth_rx_bad[15:0]}  3C HSS_STATS {replays, crc_errors}
`timescale 1ns/1ps
module iot_ai_edgesoc import edgesoc_pkg::*; #(
  // room controller (clock cycles at 100 MHz)
  parameter logic [31:0] OPEN_TIME = 32'd300_000_000, FACE_TIMEOUT = 32'd600_000_000, LOCK_TIME = 32'd3_000_000_000,
  parameter logic [31:0] STABLE = 32'd5_000_000, PASS_TIMEOUT = 32'd200_000_000, ALARM_TIME = 32'd200_000_000,
  parameter logic [31:0] HELD_TIME = 32'd2_000_000_000,
  parameter logic [7:0]  CAPACITY = 8'd40,
  // SoC
  parameter logic [31:0] RX_TIMEOUT = 32'd100_000, BATCH_TIMEOUT = 32'd1_000_000, QUAR_TIME = 32'd10_000_000,
  parameter logic [31:0] WD_LIMIT = 32'd10_000, AI_FIRE_HOLD = 32'd1_000_000_000,
  parameter int QDEPTH = 8, AGE_LIMIT = 4, STUCK_LIMIT = 5,
  // ESP32 supervisor + takeover card reader
  parameter logic [31:0] BOOT_GRACE = 32'd1_000_000_000, SUSPECT_TIME = 32'd150_000_000, FAIL_TIME = 32'd300_000_000,
  parameter logic [31:0] RESET_PULSE = 32'd10_000_000, BOOT_TIME = 32'd500_000_000, REBOOT_WINDOW = 32'd3_000_000_000,
  parameter int VERIFY_N = 3, MAX_RETRIES = 3, HB_STUCK_N = 3, HEAP_LOW_N = 3, REBOOT_N = 2, DUR_SHIFT = 17,
  parameter logic [7:0]  HEAP_LOW_KB = 8'd20,
  parameter logic [31:0] RFID_POLL = 32'd20_000_000, RFID_HOLDOFF = 32'd200_000_000,
  parameter int SPI_DIV = 25,
  // security
  parameter bit          SECURE_ENFORCE = 1'b1,                 // signatures required from power-up
  parameter logic [255:0] FACTORY_KEY = 256'h5341525448494b2d524f4f4d2d4b45592d3230323600000000000000000000ff,
  // CPU cluster
  parameter ROM0 = "core0.mem", parameter ROM1 = "core1.mem", parameter logic [31:0] CORE_WD = 32'd1_000_000,
  // communication
  parameter logic [7:0] ROOM_ID = 8'd1, parameter int CAN_BIT_T = 200, parameter logic [31:0] BFIRE_HOLD = 32'd1_000_000_000,
  parameter int I2C_QDIV = 63, parameter logic [31:0] OLED_REFRESH = 32'd50_000_000
)(
  input  logic clk, rst_n,
  // ESP32 link (AXI-Stream style)
  input  logic [7:0] s_rx_tdata, input logic s_rx_tvalid, output logic s_rx_tready,
  output logic [7:0] m_tx_tdata, output logic m_tx_tvalid, output logic m_tx_tlast, input logic m_tx_tready,
  output logic irq,
  input  logic link_ok,                        // ESP32 says Wi-Fi / cloud is up
  // room (same as the Smart Room Controller)
  input  logic card_ok, card_bad, face_ok, face_bad, flame_raw, gas_raw, motion_raw, beam_a_raw, beam_b_raw, door_contact,
  input  logic [7:0] temp_c, input logic [4:0] hour, input logic [5:0] minute,
  output logic door_open, buzzer, lights_on, fan_on, room_full, door_alarm, evac_done, night_mode, card_locked,
  output logic [7:0] people_inside,
  // status LEDs and test-only fault injection
  output logic quarantine, tpu_busy,
  input  logic inj_tpu_hang,
  // ESP32 failure takeover
  output logic esp32_en_n,                     // ESP32 EN (reset) pin
  output logic takeover,                       // FPGA is running the door
  output logic spi_owner_fpga,                 // drives the RC522 bus switch to the FPGA
  output logic spi_sck, spi_mosi, spi_cs_n,
  input  logic spi_miso,
  // security inputs
  input  logic case_open,                      // enclosure switch: 1 = box opened
  input  logic supply_glitch,                  // brown-out / glitch comparator
  input  logic service_jumper,                 // physical service jumper (technician present)
  input  logic ent_bit, ent_valid,             // raw noise from the ring-oscillator entropy source
  input  logic inj_rom_flip,                   // test only: corrupt the factory AI image
  input  logic [1:0] inj_core_hang,            // test only: freeze a CPU core
  // OLED (I2C, shared with the ESP32 through a bus switch; the FPGA drives it only during takeover)
  output logic oled_owner_fpga, oled_scl_lo, oled_sda_lo, input logic oled_sda_in,
  // CAN building bus (to a CAN transceiver chip)
  output logic can_tx, input logic can_rx,
  // Ethernet (byte-wide interface to an external PHY chip)
  output logic [7:0] eth_txd, output logic eth_tx_en, input logic [7:0] eth_rxd, input logic eth_rx_dv,
  // high-speed link to a host CPU (abstract 9-bit symbol lane)
  output logic [8:0] hss_tx, input logic [8:0] hss_rx
);
  // ---------------- packet buffer + engine ----------------
  logic alloc_ok, alloc, wr_en, free_a, free_b;
  logic [2:0] alloc_slot, wr_slot, free_a_slot, free_b_slot, rd_slot;
  logic [4:0] wr_idx, rd_idx; logic [7:0] wr_data, rd_data; logic [3:0] used_count;
  logic [2:0] g_rd_slot, g_free_slot; logic [4:0] g_rd_idx; logic [7:0] g_rd_data; logic g_free;
  packet_buffer #(.SLOTS(8), .SLOT_BYTES(32)) u_buf (.clk, .rst_n, .alloc_ok, .alloc_slot, .alloc, .wr_en, .wr_slot, .wr_idx,
    .wr_data, .rd_slot, .rd_idx, .rd_data, .rd2_slot(g_rd_slot), .rd2_idx(g_rd_idx), .rd2_data(g_rd_data),
    .free_c(g_free), .free_c_slot(g_free_slot), .free_a, .free_b, .free_a_slot, .free_b_slot, .used_count);

  logic [4:0] q_full; logic enq_valid; desc_t enq_desc;
  logic ev_ok, ev_crc, ev_timeout, ev_overflow, ev_invalid, ev_quar_drop;
  logic [7:0] arb_d; logic arb_v, pe_ready; logic [2:0] arb_ovf;
  logic [7:0] eth_rx_d, hss_rx_d; logic eth_rx_v, eth_rx_l, hss_rx_v, hss_rx_l;
  rx_arbiter #(.TMO(RX_TIMEOUT)) u_arb (.clk, .rst_n, .u_data(s_rx_tdata), .u_valid(s_rx_tvalid), .e_data(eth_rx_d), .e_valid(eth_rx_v),
    .e_last(eth_rx_l), .h_data(hss_rx_d), .h_valid(hss_rx_v), .h_last(hss_rx_l), .o_data(arb_d), .o_valid(arb_v), .overflow(arb_ovf));
  assign s_rx_tready = 1'b1;
  packet_engine #(.TIMEOUT(RX_TIMEOUT)) u_rx (.clk, .rst_n, .s_tdata(arb_d), .s_tvalid(arb_v), .s_tready(pe_ready),
    .quarantine, .alloc_ok, .used_count, .alloc_slot, .alloc, .wr_en, .wr_slot, .wr_idx, .wr_data, .free_a, .free_a_slot,
    .q_full, .enq_valid, .enq_desc, .ev_ok, .ev_crc, .ev_timeout, .ev_overflow, .ev_invalid, .ev_quar_drop);

  // ---------------- scheduler ----------------
  logic clear_stats; logic sch_valid, sch_ready; desc_t sch_desc; logic [63:0] max_lat; logic [15:0] queued;
  logic rows_full;
  priority_scheduler #(.QDEPTH(QDEPTH), .AGE_LIMIT(AGE_LIMIT)) u_sch (.clk, .rst_n, .clear_stats, .enq_valid, .enq_desc, .q_full,
    .out_valid(sch_valid), .out_desc(sch_desc), .out_ready(sch_ready),
    .sensor_block(tpu_busy || rows_full), .tpu_block(tpu_busy), .max_lat_flat(max_lat), .queued_total(queued));

  // ---------------- DMA ----------------
  logic dma_tpu_writing, a_we, w_we, b_we, row_done, row_stuck, row_emerg, cmd_valid, cmd_ready;
  logic [2:0] rows_used; logic [1:0] a_row; logic [4:0] didx; logic [7:0] ddata, row_seq, cmd_seq;
  logic [3:0] cmd_type; logic [39:0] cmd_bytes;
  // ---------------- security gate: scheduler -> gate -> DMA ----------------
  logic g_valid, g_ready, gate_in_ready; desc_t g_desc;
  logic nak_valid, nak_ready; logic [7:0] nak_seq; logic ev_auth_ok, ev_auth_fail, ev_replay; logic [31:0] last_ctr;
  logic boot_done, boot_ok, key_valid, tamper, ev_tamper, enforce, session_ready, rng_ready, rng_fail, model_ok;
  logic [255:0] key; logic [31:0] session, rng_word; logic [15:0] tamper_cnt;
  assign sch_ready = gate_in_ready && boot_done;                     // nothing runs before secure boot finished
  security_gate u_gate (.clk, .rst_n, .in_valid(sch_valid && boot_done), .in_desc(sch_desc), .in_ready(gate_in_ready),
    .out_valid(g_valid), .out_desc(g_desc), .out_ready(g_ready), .rd_slot(g_rd_slot), .rd_idx(g_rd_idx), .rd_data(g_rd_data),
    .free_c(g_free), .free_c_slot(g_free_slot), .enforce, .service_mode(service_jumper), .key_valid, .session_ready,
    .key, .session, .nak_valid, .nak_seq, .nak_ready, .ev_ok(ev_auth_ok), .ev_fail(ev_auth_fail), .ev_replay, .last_ctr);
  dma_engine u_dma (.clk, .rst_n, .in_valid(g_valid), .in_desc(g_desc), .in_ready(g_ready), .rd_slot, .rd_idx, .rd_data,
    .free_b, .free_b_slot, .tpu_busy, .rows_full, .rows_used, .tpu_writing(dma_tpu_writing), .a_we, .w_we, .b_we, .a_row,
    .idx(didx), .data(ddata), .row_done, .row_stuck, .row_emerg, .row_seq, .cmd_valid, .cmd_type, .cmd_seq, .cmd_bytes, .cmd_ready);

  // ---------------- Mini-TPU ----------------
  logic tpu_enable, wd_abort, res_valid, batch_done; logic [7:0] res_seq; logic [1:0] res_class; logic signed [31:0] res_score;
  logic sb_w_we, sb_b_we; logic [4:0] sb_idx; logic [7:0] sb_data;
  secure_boot u_boot (.clk, .rst_n, .inj_flip(inj_rom_flip), .boot_done, .boot_ok, .w_we(sb_w_we), .b_we(sb_b_we), .idx(sb_idx), .data(sb_data));
  mini_tpu #(.BATCH_TIMEOUT(BATCH_TIMEOUT)) u_tpu (.clk, .rst_n, .enable(tpu_enable && model_ok), .hang_inject(inj_tpu_hang), .wd_abort,
    .a_we, .w_we(w_we | sb_w_we), .b_we(b_we | sb_b_we), .a_row, .idx(boot_done ? didx : sb_idx), .data(boot_done ? ddata : sb_data), .dma_writing(dma_tpu_writing), .row_done, .row_emerg, .row_seq,
    .rows_used, .rows_full, .busy(tpu_busy), .res_valid, .res_seq, .res_class, .res_score, .batch_done);

  // results queue -> transmitter
  logic rq_full, rq_empty, rq_pop; logic [41:0] rq_dout; logic [3:0] rq_cnt;
  sync_fifo #(.W(42), .DEPTH(8)) u_rq (.clk, .rst_n, .flush(1'b0), .push(res_valid && !rq_full), .din({res_seq, res_class, res_score}),
    .pop(rq_pop), .dout(rq_dout), .full(rq_full), .empty(rq_empty), .count(rq_cnt));

  // ---------------- fault monitor + interrupts ----------------
  logic quar_enter, fault_pulse, fm_fault, cpu_fault;
  assign fault_pulse = fm_fault | cpu_fault;
  logic [31:0] crc_cnt, timeout_cnt, ovf_cnt, invalid_cnt, stuck_cnt, wd_cnt, dropq_cnt;
  fault_monitor #(.QUAR_TIME(QUAR_TIME), .STUCK_LIMIT(STUCK_LIMIT), .WD_LIMIT(WD_LIMIT)) u_fm (.clk, .rst_n, .clear_stats,
    .ev_ok, .ev_crc, .ev_timeout, .ev_overflow, .ev_invalid, .ev_quar_drop, .row_done, .row_stuck, .tpu_busy,
    .quarantine, .quar_enter, .wd_abort, .fault_pulse(fm_fault), .crc_cnt, .timeout_cnt, .ovf_cnt, .invalid_cnt, .stuck_cnt, .wd_cnt, .dropq_cnt);

  logic [6:0] irq_mask, irq_pending; logic w1c_en; logic [6:0] w1c; logic buzzer_q; logic sec_event;
  logic sv_warn, sv_take, sv_recov, sv_repair;
  irq_ctrl #(.N(7)) u_irq (.clk, .rst_n, .src({sec_event, sv_take | sv_recov | sv_repair, sv_warn, quar_enter, buzzer && !buzzer_q, fault_pulse, res_valid && res_class != C_NORMAL}),
    .mask(irq_mask), .w1c_en, .w1c, .pending(irq_pending), .irq);

  // ---------------- AI -> room: a FIRE_RISK decision opens the door like a fire sensor ----------------
  logic [31:0] ai_fire_t, bfire_t;
  logic [7:0] policy, room_ev_code;
  logic room_ev, r_card_ok, r_card_bad, r_face_ok, r_face_bad;
  logic upload_valid, upload_ready; logic [7:0] upload_data; logic [4:0] ev_wait; logic [15:0] ev_lost;
  smart_room_controller #(.OPEN_TIME(OPEN_TIME), .FACE_TIMEOUT(FACE_TIMEOUT), .LOCK_TIME(LOCK_TIME), .STABLE(STABLE),
    .PASS_TIMEOUT(PASS_TIMEOUT), .ALARM_TIME(ALARM_TIME), .FIFO_DEPTH(16), .CAPACITY(CAPACITY), .HELD_TIME(HELD_TIME)) u_room (
    .clk, .rst_n, .card_ok(r_card_ok), .card_bad(r_card_bad), .face_ok(r_face_ok), .face_bad(r_face_bad), .flame_raw, .gas_raw,
    .motion_raw, .temp_c, .door_contact, .hour, .minute, .ext_fire(ai_fire_t != 0 || bfire_t != 0), .card_only(takeover && policy == 8'd0), .beam_a_raw, .beam_b_raw, .cloud_ok(link_ok), .upload_ready, .door_open, .buzzer, .lights_on,
    .card_locked, .people_inside, .upload_valid, .upload_data, .events_waiting(ev_wait), .events_lost(ev_lost),
    .fan_on, .room_full, .door_alarm, .evac_done, .night_mode, .ev_now(room_ev), .ev_now_code(room_ev_code));

  // ---------------- transmitter ----------------
  logic rsp_pending, rsp_ready; logic [3:0] rsp_type; logic [7:0] rsp_seq; logic [31:0] rsp_data;
  logic [7:0] fr_d; logic fr_v, fr_l, fr_rdy, esp_en, eth_en, hss_en, rdy_esp, rdy_eth, rdy_hss, eth_tready, hss_tready, hss_up;
  tx_framer u_tx (.clk, .rst_n, .res_valid(!rq_empty), .res_seq(rq_dout[41:34]), .res_class(rq_dout[33:32]), .res_score(rq_dout[31:0]),
    .res_ready(rq_pop), .rsp_valid(rsp_pending), .rsp_type, .rsp_seq, .rsp_data, .rsp_ready, .evt_valid(upload_valid),
    .evt_code(upload_data), .evt_ready(upload_ready), .m_tdata(fr_d), .m_tvalid(fr_v), .m_tlast(fr_l), .m_tready(fr_rdy));
  // outgoing packets: ESP32 normally, Ethernet while the ESP32 is down (takeover), host CPU link when it is up.
  // A byte moves only when every enabled port is ready, so all of them get identical copies.
  assign esp_en = !takeover; assign eth_en = takeover; assign hss_en = hss_up;
  assign rdy_esp = !esp_en || m_tx_tready; assign rdy_eth = !eth_en || eth_tready; assign rdy_hss = !hss_en || hss_tready;
  assign fr_rdy = rdy_esp && rdy_eth && rdy_hss;
  assign m_tx_tdata = fr_d; assign m_tx_tlast = fr_l;
  assign m_tx_tvalid = fr_v && esp_en && (!m_tx_tready || (rdy_eth && rdy_hss));

  // ---------------- registers, commands, performance counters ----------------
  logic maint;
  logic [31:0] uid_tab [4];
  logic [2:0] sv_mode;
  logic [3:0] sv_cause, sv_retries;
  logic sv_lowmem;
  logic [7:0] sv_heap;
  logic inc_empty;
  logic [31:0] inc_dout;
  logic [2:0] inc_cnt;
  logic [15:0] to_reads, to_granted;
  logic [31:0] diary_seal, diary_count;
  logic [1:0] cpu_alive, cpu_ill;
  logic [15:0] eth_good, eth_bad, hss_rep, hss_crc;
  logic [11:0] can_txn, can_rxn;
  logic [7:0] can_fails;
  logic [31:0] rx_ok_cnt, batches, busy_cycles, lost_results, auth_fails, replays; logic boot_q; logic [7:0] last_seq; logic [1:0] last_class;
  logic [31:0] rd_val; logic [7:0] raddr; logic [31:0] wdata;
  assign cmd_ready = !rsp_pending && !nak_valid;
  assign nak_ready = !rsp_pending;
  assign raddr = cmd_bytes[39:32];
  assign wdata = cmd_bytes[31:0];
  always_comb begin
    case (raddr)
      8'h00: rd_val = 32'h45534F43;                        // "ESOC"
      8'h01: rd_val = 32'h0001_0000;
      8'h02: rd_val = {20'd0, 4'(queued), 1'b0, rows_used, 1'b0, tpu_enable, tpu_busy, quarantine};  // b0 quar b1 busy b2 on b6:4 rows b11:8 queued
      8'h03: rd_val = {25'd0, irq_pending};
      8'h04: rd_val = {25'd0, irq_mask};
      8'h05: rd_val = {29'd0, maint, 1'b0, tpu_enable};
      8'h06: rd_val = rx_ok_cnt;
      8'h07: rd_val = ovf_cnt + dropq_cnt;
      8'h08: rd_val = crc_cnt;      8'h09: rd_val = timeout_cnt;  8'h0A: rd_val = ovf_cnt;   8'h0B: rd_val = invalid_cnt;
      8'h0C: rd_val = stuck_cnt;    8'h0D: rd_val = wd_cnt;       8'h0E: rd_val = batches;   8'h0F: rd_val = busy_cycles;
      8'h10: rd_val = {16'd0, max_lat[63:48]};  8'h11: rd_val = {16'd0, max_lat[31:16]};   8'h12: rd_val = {16'd0, max_lat[15:0]};
      8'h13: rd_val = {22'd0, last_seq, last_class};
      8'h14: rd_val = {15'd0, card_locked, night_mode, evac_done, door_alarm, room_full, fan_on, lights_on, buzzer, door_open, people_inside};
      8'h15: rd_val = lost_results; 8'h16: rd_val = dropq_cnt;
      8'h17: rd_val = {8'd0, sv_heap, 4'(sv_retries), sv_cause, 1'b0, sv_mode, 2'd0, sv_lowmem, takeover};
      8'h18: rd_val = inc_empty ? 32'd0 : inc_dout;
      8'h19: rd_val = {29'd0, inc_cnt};
      8'h20: rd_val = uid_tab[0]; 8'h21: rd_val = uid_tab[1]; 8'h22: rd_val = uid_tab[2]; 8'h23: rd_val = uid_tab[3];
      8'h24: rd_val = {24'd0, policy};
      8'h25: rd_val = {to_granted, to_reads};
      8'h26: rd_val = {23'd0, model_ok, enforce, session_ready, rng_fail, rng_ready, boot_ok, boot_done, tamper, key_valid};
      8'h27: rd_val = session;      8'h28: rd_val = last_ctr;     8'h29: rd_val = auth_fails;
      8'h2A: rd_val = rng_word;     8'h2B: rd_val = replays;      8'h2C: rd_val = {16'd0, tamper_cnt};
      8'h2D: rd_val = diary_seal;   8'h2E: rd_val = diary_count;  8'h2F: rd_val = {28'd0, cpu_ill, cpu_alive};
      8'h3A: rd_val = {can_fails, can_txn, can_rxn};
      8'h3B: rd_val = {hss_up, eth_good[14:0], eth_bad};  8'h3C: rd_val = {hss_rep, hss_crc};
      default: rd_val = 32'hDEADBEEF;
    endcase
  end
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rsp_pending <= 1'b0; rsp_type <= '0; rsp_seq <= '0; rsp_data <= '0; irq_mask <= 7'h7F; enforce <= SECURE_ENFORCE; model_ok <= 1'b0; auth_fails <= '0; replays <= '0;
      session <= '0; session_ready <= 1'b0; boot_q <= 1'b0; tpu_enable <= 1'b1; maint <= 1'b0; policy <= 8'd0;
      for (int i = 0; i < 4; i++) uid_tab[i] <= 32'd0;
      clear_stats <= 1'b0; w1c_en <= 1'b0; w1c <= '0; buzzer_q <= 1'b0; ai_fire_t <= '0;
      rx_ok_cnt <= '0; batches <= '0; busy_cycles <= '0; lost_results <= '0; last_seq <= '0; last_class <= '0;
    end else begin
      clear_stats <= 1'b0; w1c_en <= 1'b0; buzzer_q <= buzzer;
      if (rsp_pending && rsp_ready) rsp_pending <= 1'b0;
      // security bookkeeping
      boot_q <= boot_done;
      if (boot_done && !boot_q) model_ok <= boot_ok;                  // factory AI accepted only if its fingerprint matched
      if (ev_auth_fail) auth_fails <= auth_fails + 1;
      if (ev_replay) replays <= replays + 1;
      if (rng_ready && !session_ready) begin session <= rng_word; session_ready <= 1'b1; end
      if (nak_valid && nak_ready) begin rsp_pending <= 1'b1; rsp_type <= T_NAK; rsp_seq <= nak_seq; rsp_data <= '0; end
      else if (cmd_valid && cmd_ready) begin
        rsp_pending <= 1'b1; rsp_seq <= cmd_seq; rsp_type <= T_ACK; rsp_data <= '0;
        if (cmd_type == T_WEIGHT) model_ok <= 1'b1;                    // a model that passed the gate (signed, or service mode)
        if (cmd_type == T_REG_RD) begin rsp_type <= T_REG_DATA; rsp_data <= rd_val; end
        else if (cmd_type == T_HEARTBEAT) rsp_type <= T_ACK;            // the ESP32 also learns the FPGA is alive
        else if (cmd_type == T_REG_WR) begin
          case (raddr)
            8'h03: begin w1c_en <= 1'b1; w1c <= wdata[6:0]; end
            8'h04: irq_mask <= wdata[6:0];
            8'h05: begin tpu_enable <= wdata[0]; clear_stats <= wdata[1]; maint <= wdata[2]; end
            8'h20, 8'h21, 8'h22, 8'h23: uid_tab[raddr[1:0]] <= wdata;
            8'h24: policy <= wdata[7:0];
            8'h30, 8'h31, 8'h32, 8'h33, 8'h34, 8'h35, 8'h36, 8'h37, 8'h38: if (!service_jumper) rsp_type <= T_NAK;
            8'h39: if (wdata[0]) enforce <= 1'b1;                     // can be switched on, never off
            default: rsp_type <= T_NAK;                     // not a writable register
          endcase
        end
      end
      if (clear_stats) begin rx_ok_cnt <= '0; batches <= '0; busy_cycles <= '0; lost_results <= '0; end
      else begin
        if (ev_ok) rx_ok_cnt <= rx_ok_cnt + 1;
        if (batch_done) batches <= batches + 1;
        if (tpu_busy) busy_cycles <= busy_cycles + 1;
        if (res_valid && rq_full) lost_results <= lost_results + 1;
      end
      if (res_valid) begin last_seq <= res_seq; last_class <= res_class; end
      if (res_valid && res_class == C_FIRE_RISK) ai_fire_t <= AI_FIRE_HOLD;
      else if (ai_fire_t != 0) ai_fire_t <= ai_fire_t - 1;
    end
  end
  // ================= ESP32 health supervisor + FPGA takeover =================
  logic hb_valid, inc_push, inc_full;
  logic [31:0] inc_data;
  assign hb_valid = cmd_valid && cmd_ready && (cmd_type == T_HEARTBEAT);
  esp32_supervisor #(.BOOT_GRACE(BOOT_GRACE), .SUSPECT_TIME(SUSPECT_TIME), .FAIL_TIME(FAIL_TIME), .RESET_PULSE(RESET_PULSE),
    .BOOT_TIME(BOOT_TIME), .VERIFY_N(VERIFY_N), .MAX_RETRIES(MAX_RETRIES), .STUCK_N(HB_STUCK_N), .HEAP_LOW_KB(HEAP_LOW_KB),
    .HEAP_LOW_N(HEAP_LOW_N), .REBOOT_N(REBOOT_N), .REBOOT_WINDOW(REBOOT_WINDOW), .DUR_SHIFT(DUR_SHIFT)) u_sup (
    .clk, .rst_n, .hb_valid, .hb_count(cmd_bytes[39:24]), .hb_heap_kb(cmd_bytes[23:16]), .link_quarantine(quarantine),
    .force_maint(maint), .takeover, .esp_en_n(esp32_en_n), .mode(sv_mode), .cause(sv_cause), .retries(sv_retries),
    .low_mem(sv_lowmem), .last_heap(sv_heap), .ev_warn(sv_warn), .ev_takeover(sv_take), .ev_recovered(sv_recov),
    .ev_repair(sv_repair), .inc_push, .inc_data);
  // incident log: what failed, why, how many restarts, recovered or needs repair, how long
  logic inc_pop;
  assign inc_pop = cmd_valid && cmd_ready && cmd_type == T_REG_RD && raddr == 8'h18 && !inc_empty;
  sync_fifo #(.W(32), .DEPTH(4)) u_inc (.clk, .rst_n, .flush(1'b0), .push(inc_push && !inc_full), .din(inc_data), .pop(inc_pop),
    .dout(inc_dout), .full(inc_full), .empty(inc_empty), .count(inc_cnt));

  // isolation: while the FPGA is in charge, everything the (possibly broken) ESP32 drives is ignored
  logic fpga_card_ok, fpga_card_bad;
  assign r_card_ok  = takeover ? fpga_card_ok  : card_ok;
  assign r_card_bad = takeover ? fpga_card_bad : card_bad;
  assign r_face_ok  = takeover ? 1'b0 : face_ok;
  assign r_face_bad = takeover ? 1'b0 : face_bad;

  // the FPGA reads the RC522 itself (bus switch handed to the FPGA only during takeover)
  logic rd_start, rd_busy, rd_valid, rd_none; logic [31:0] rd_uid, last_uid, poll_t, hold_t;
  logic sck_i, mosi_i, cs_i, uid_ok;
  rc522_reader #(.SPI_DIV(SPI_DIV)) u_rfid (.clk, .rst_n, .start(rd_start), .busy(rd_busy), .card_valid(rd_valid), .no_card(rd_none),
    .uid(rd_uid), .sck(sck_i), .mosi(mosi_i), .cs_n(cs_i), .miso(spi_miso));
  assign spi_owner_fpga = takeover;
  assign spi_sck  = takeover ? sck_i  : 1'b0;
  assign spi_mosi = takeover ? mosi_i : 1'b0;
  assign spi_cs_n = takeover ? cs_i   : 1'b1;
  assign uid_ok   = (rd_uid != 0) && (rd_uid == uid_tab[0] || rd_uid == uid_tab[1] || rd_uid == uid_tab[2] || rd_uid == uid_tab[3]);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin rd_start <= 1'b0; poll_t <= '0; hold_t <= '0; last_uid <= '0; fpga_card_ok <= 1'b0; fpga_card_bad <= 1'b0;
                      to_reads <= '0; to_granted <= '0; end
    else begin
      rd_start <= 1'b0; fpga_card_ok <= 1'b0; fpga_card_bad <= 1'b0;
      if (hold_t != 0) hold_t <= hold_t - 1; else last_uid <= '0;
      if (!takeover) poll_t <= '0;
      else if (!rd_busy && !rd_start) begin
        if (poll_t >= RFID_POLL) begin rd_start <= 1'b1; poll_t <= '0; end else poll_t <= poll_t + 1;
      end
      if (rd_valid && takeover && rd_uid != last_uid) begin           // new card (ignore a card left on the reader)
        last_uid <= rd_uid; hold_t <= RFID_HOLDOFF; to_reads <= to_reads + 1'b1;
        if (!uid_ok) fpga_card_bad <= 1'b1;
        else if (policy == 8'd0) begin fpga_card_ok <= 1'b1; to_granted <= to_granted + 1'b1; end
        // policy 1 (lockdown): known cards are refused too; fire exit still works through the room controller
      end
    end
  end
  // ================= security: random numbers, key store / tamper =================
  logic rng_take, key_wr, key_commit;
  assign rng_take   = (cmd_valid && cmd_ready && cmd_type == T_REG_RD && raddr == 8'h2A) || (rng_ready && !session_ready);
  assign key_wr     = cmd_valid && cmd_ready && cmd_type == T_REG_WR && raddr >= 8'h30 && raddr <= 8'h37;
  assign key_commit = cmd_valid && cmd_ready && cmd_type == T_REG_WR && raddr == 8'h38;
  trng u_rng (.clk, .rst_n, .ent_bit, .ent_valid, .take(rng_take), .word(rng_word), .ready(rng_ready), .fail(rng_fail));
  tamper_keys #(.FACTORY_KEY(FACTORY_KEY)) u_keys (.clk, .rst_n, .case_open, .supply_glitch, .service(service_jumper),
    .key_wr, .key_commit, .key_idx(raddr[2:0]), .key_word(wdata), .key_valid, .tamper, .key, .ev_tamper, .tamper_cnt);
  logic rng_fail_q, boot_bad;
  always_ff @(posedge clk or negedge rst_n) if (!rst_n) rng_fail_q <= 1'b0; else rng_fail_q <= rng_fail;
  assign boot_bad  = boot_done && !boot_q && !boot_ok;
  assign sec_event = ev_auth_fail | ev_replay | ev_tamper | (rng_fail && !rng_fail_q) | boot_bad;
  // ================= CPU cluster: tamper-evident event diary =================
  cpu_cluster #(.ROM0(ROM0), .ROM1(ROM1), .CORE_WD(CORE_WD)) u_cpu (.clk, .rst_n, .evt_valid(upload_valid && upload_ready),
    .evt_code(upload_data), .soc_status({15'd0, card_locked, night_mode, evac_done, door_alarm, room_full, fan_on, lights_on, buzzer,
    door_open, people_inside}), .hang_inject(inj_core_hang), .seal(diary_seal), .seal_count(diary_count), .core_alive(cpu_alive),
    .core_illegal(cpu_ill), .cluster_fault(cpu_fault));
  // ================= Ethernet: wired backup uplink =================
  eth_mac u_eth (.clk, .rst_n, .s_tdata(fr_d), .s_tvalid(fr_v && eth_en && (!eth_tready || (rdy_esp && rdy_hss))), .s_tlast(fr_l),
    .s_tready(eth_tready), .txd(eth_txd), .tx_en(eth_tx_en), .rxd(eth_rxd), .rx_dv(eth_rx_dv),
    .m_tdata(eth_rx_d), .m_tvalid(eth_rx_v), .m_tlast(eth_rx_l), .rx_good(eth_good), .rx_bad(eth_bad));

  // ================= high-speed link to a host CPU (CPU -> FPGA accelerators -> CPU) =================
  logic [15:0] hss_nak;
  hss_link u_hss (.clk, .rst_n, .s_tdata(fr_d), .s_tvalid(fr_v && hss_en && (!hss_tready || (rdy_esp && rdy_eth))), .s_tlast(fr_l),
    .s_tready(hss_tready), .m_tdata(hss_rx_d), .m_tvalid(hss_rx_v), .m_tlast(hss_rx_l), .lane_tx(hss_tx), .lane_rx(hss_rx),
    .link_up(hss_up), .replays(hss_rep), .naks_sent(hss_nak), .crc_errs(hss_crc));

  // ================= OLED status screen during takeover =================
  logic oled_done, oled_nack;
  assign oled_owner_fpga = takeover;
  oled_status #(.QDIV(I2C_QDIV), .REFRESH(OLED_REFRESH)) u_oled (.clk, .rst_n, .active(takeover), .cause(sv_cause), .maint(sv_mode == 3'd7),
    .lockdown(policy == 8'd1), .repair(sv_mode == 3'd6), .retries(sv_retries), .people(people_inside), .scl_lo(oled_scl_lo),
    .sda_lo(oled_sda_lo), .sda_in(oled_sda_in), .frame_done(oled_done), .nack(oled_nack));

  // ================= CAN building bus =================
  // send: our FIRE (0x010), EVACUATION COMPLETE (0x020), INTRUDER (0x030), TAKEOVER (0x100 + room); data = {room, code}
  // receive: FIRE from ANOTHER room -> our door opens + alarm (building-wide evacuation); never re-broadcast (no loops)
  logic take_q;
  logic cq_push, cq_pop, cq_full, cq_empty; logic [26:0] cq_din, cq_dout; logic [2:0] cq_cnt;
  logic can_busy, can_done, can_fail, can_rv, can_err, can_req; logic [10:0] can_rid; logic [3:0] can_rdlc; logic [63:0] can_rdat;
  always_comb begin
    cq_push = 1'b0; cq_din = '0;
    if (takeover && !take_q) begin cq_push = 1'b1; cq_din = {11'h100 | 11'(ROOM_ID), ROOM_ID, 4'd0, sv_cause}; end
    else if (room_ev && room_ev_code == 8'd5 && bfire_t == 0) begin cq_push = 1'b1; cq_din = {11'h010, ROOM_ID, 8'd5}; end
    else if (room_ev && room_ev_code == 8'd16) begin cq_push = 1'b1; cq_din = {11'h020, ROOM_ID, 8'd16}; end
    else if (room_ev && room_ev_code == 8'd15) begin cq_push = 1'b1; cq_din = {11'h030, ROOM_ID, 8'd15}; end
  end
  sync_fifo #(.W(27), .DEPTH(4)) u_cq (.clk, .rst_n, .flush(1'b0), .push(cq_push && !cq_full), .din(cq_din), .pop(cq_pop),
    .dout(cq_dout), .full(cq_full), .empty(cq_empty), .count(cq_cnt));
  assign cq_pop = !cq_empty && !can_busy && !can_req;
  can_node #(.BIT_T(CAN_BIT_T)) u_can (.clk, .rst_n, .can_rx, .can_tx, .tx_req(can_req), .tx_id(cq_q[26:16]), .tx_dlc(4'd2),
    .tx_data({cq_q[15:0], 48'd0}), .tx_busy(can_busy), .tx_done(can_done), .tx_fail(can_fail), .rx_valid(can_rv), .rx_id(can_rid),
    .rx_dlc(can_rdlc), .rx_data(can_rdat), .rx_err(can_err));
  logic [26:0] cq_q;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin bfire_t <= '0; take_q <= 1'b0; can_req <= 1'b0; cq_q <= '0; can_txn <= '0; can_rxn <= '0; can_fails <= '0; end
    else begin
      take_q <= takeover; can_req <= 1'b0;
      if (cq_pop) begin cq_q <= cq_dout; can_req <= 1'b1; end
      if (can_done) can_txn <= can_txn + 1'b1;
      if (can_fail) can_fails <= can_fails + 1'b1;
      if (can_rv) can_rxn <= can_rxn + 1'b1;
      if (can_rv && can_rid == 11'h010 && can_rdat[63:56] != ROOM_ID) bfire_t <= BFIRE_HOLD;
      else if (bfire_t != 0) bfire_t <= bfire_t - 1;
    end
  end
endmodule

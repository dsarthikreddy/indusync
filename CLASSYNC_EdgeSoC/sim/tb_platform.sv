// tb_platform.sv - the WHOLE platform working together: ESP32 + host CPU (high-speed link) + Ethernet gateway +
// 2 other rooms on the CAN bus + OLED + RC522 + the SoC (AI, security, takeover, CPU cluster diary).
`timescale 1ns/1ps
module tb_platform;
  import edgesoc_pkg::*;
  logic clk = 0, rst_n = 0; always #5 clk = ~clk;
  `include "sha256_ref.svh"
  // ---------- SoC ----------
  logic [7:0] u_d = 0; logic u_v = 0; logic [7:0] m_d; logic m_v, m_l;
  logic door_open, buzzer, takeover, sck, mosi, cs_n, miso, en_n, card_bad = 0;
  logic o_scl_lo, o_sda_lo, ack_lo, can_tx_s; logic [7:0] e_txd, e_rxd; logic e_txen, e_rxdv; logic [8:0] h2f, f2h;
  logic ent_bit = 0, ent_valid = 0; always @(posedge clk) begin ent_valid <= ~ent_valid; ent_bit <= $urandom_range(0, 1); end
  wire scl = !o_scl_lo; wire sda = !(o_sda_lo || ack_lo);
  logic [2:0] cantx; wire canbus = &cantx; assign cantx[0] = can_tx_s;
  iot_ai_edgesoc #(.OPEN_TIME(40), .FACE_TIMEOUT(60), .LOCK_TIME(120), .STABLE(8), .PASS_TIMEOUT(50), .ALARM_TIME(20), .HELD_TIME(30),
    .CAPACITY(3), .RX_TIMEOUT(60), .BATCH_TIMEOUT(200), .QUAR_TIME(1500), .WD_LIMIT(100), .AI_FIRE_HOLD(300),
    .BOOT_GRACE(3000), .SUSPECT_TIME(400), .FAIL_TIME(800), .RESET_PULSE(20), .BOOT_TIME(40000), .VERIFY_N(3), .MAX_RETRIES(3),
    .DUR_SHIFT(4), .RFID_POLL(100), .RFID_HOLDOFF(500), .SPI_DIV(2), .CORE_WD(5000), .ROOM_ID(8'd1), .CAN_BIT_T(20),
    .BFIRE_HOLD(400), .I2C_QDIV(2), .OLED_REFRESH(32'd10_000_000)) dut (
    .clk, .rst_n, .s_rx_tdata(u_d), .s_rx_tvalid(u_v), .s_rx_tready(), .m_tx_tdata(m_d), .m_tx_tvalid(m_v), .m_tx_tlast(m_l),
    .m_tx_tready(1'b1), .irq(), .link_ok(1'b1), .card_ok(1'b0), .card_bad, .face_ok(1'b0), .face_bad(1'b0), .flame_raw(1'b0),
    .gas_raw(1'b0), .motion_raw(1'b0), .beam_a_raw(1'b0), .beam_b_raw(1'b0), .door_contact(1'b0), .temp_c(8'd25), .hour(5'd8),
    .minute(6'd0), .door_open, .buzzer, .lights_on(), .fan_on(), .room_full(), .door_alarm(), .evac_done(), .night_mode(),
    .card_locked(), .people_inside(), .quarantine(), .tpu_busy(), .inj_tpu_hang(1'b0), .esp32_en_n(en_n), .takeover,
    .spi_owner_fpga(), .spi_sck(sck), .spi_mosi(mosi), .spi_cs_n(cs_n), .spi_miso(miso), .case_open(1'b0), .supply_glitch(1'b0),
    .service_jumper(1'b0), .ent_bit, .ent_valid, .inj_rom_flip(1'b0), .inj_core_hang(2'b00),
    .oled_owner_fpga(), .oled_scl_lo(o_scl_lo), .oled_sda_lo(o_sda_lo), .oled_sda_in(sda), .can_tx(can_tx_s), .can_rx(canbus),
    .eth_txd(e_txd), .eth_tx_en(e_txen), .eth_rxd(e_rxd), .eth_rx_dv(e_rxdv), .hss_tx(f2h), .hss_rx(h2f));
  rc522_model rc (.sck, .mosi, .cs_n, .miso);
  ssd1306_model oled (.scl, .sda, .ack_lo);
  // ---------- host CPU on the high-speed link ----------
  logic [7:0] hd = 0, ho_d; logic hv = 0, hl = 0, hr, ho_v, ho_l, hup;
  hss_link host (.clk, .rst_n, .s_tdata(hd), .s_tvalid(hv), .s_tlast(hl), .s_tready(hr), .m_tdata(ho_d), .m_tvalid(ho_v), .m_tlast(ho_l),
    .lane_tx(h2f), .lane_rx(f2h), .link_up(hup), .replays(), .naks_sent(), .crc_errs());
  // ---------- Ethernet gateway ----------
  logic [7:0] gs_d = 0, g_d; logic gs_v = 0, gs_l = 0, gs_r, g_v, g_l;
  eth_mac #(.MY_MAC(48'h02005E0000FE), .GW_MAC(48'h02005E000001)) gw (.clk, .rst_n, .s_tdata(gs_d), .s_tvalid(gs_v), .s_tlast(gs_l),
    .s_tready(gs_r), .txd(e_rxd), .tx_en(e_rxdv), .rxd(e_txd), .rx_dv(e_txen), .m_tdata(g_d), .m_tvalid(g_v), .m_tlast(g_l), .rx_good(), .rx_bad());
  // ---------- two other rooms on the CAN bus ----------
  logic r2_req = 0, r2_rv, r3_rv; logic [10:0] r2_id, r3_id; logic [63:0] r2_dat, r3_dat;
  can_node #(.BIT_T(20)) room2 (.clk, .rst_n, .can_rx(canbus), .can_tx(cantx[1]), .tx_req(r2_req), .tx_id(11'h010), .tx_dlc(4'd2),
    .tx_data(64'h0205_0000_0000_0000), .tx_busy(), .tx_done(), .tx_fail(), .rx_valid(r2_rv), .rx_id(r2_id), .rx_dlc(), .rx_data(r2_dat), .rx_err());
  can_node #(.BIT_T(20)) room3 (.clk, .rst_n, .can_rx(canbus), .can_tx(cantx[2]), .tx_req(1'b0), .tx_id(11'h0), .tx_dlc(4'd0),
    .tx_data(64'h0), .tx_busy(), .tx_done(), .tx_fail(), .rx_valid(r3_rv), .rx_id(r3_id), .rx_dlc(), .rx_data(r3_dat), .rx_err());
  logic [10:0] r3_log [0:31]; logic [15:0] r3_dlog [0:31]; int n3 = 0;
  always @(posedge clk) if (r3_rv) begin r3_log[n3] = r3_id; r3_dlog[n3] = r3_dat[63:48]; n3++; end

  // ---------- one frame log per port ----------
  logic [3:0] ft [0:2][0:511]; logic [7:0] fs [0:2][0:511]; logic [7:0] fp [0:2][0:511][0:4]; int fn [0:2];
  logic [7:0] pb [0:2][0:15]; int pn [0:2];
  task automatic eat(input int port, input logic [7:0] b);
    if (!(pn[port] == 0 && b != 8'hA5)) begin
      pb[port][pn[port]] = b; pn[port]++;
      if (pn[port] >= 4 && pn[port] == int'(pb[port][3]) + 5) begin
        ft[port][fn[port]] = pb[port][1][7:4]; fs[port][fn[port]] = pb[port][2];
        for (int k = 0; k < 5; k++) fp[port][fn[port]][k] = pb[port][4 + k]; fn[port]++; pn[port] = 0;
      end
    end
  endtask
  always @(posedge clk) begin if (m_v) eat(0, m_d); if (ho_v) eat(1, ho_d); if (g_v) eat(2, g_d); end
  function automatic int find(input int port, input logic [3:0] t, input logic [7:0] sq);
    for (int i = 0; i < fn[port]; i++) if (ft[port][i] == t && fs[port][i] == sq) return i;
    return -1;
  endfunction
  // ---------- senders ----------
  logic [7:0] pay [0:31];
  logic [7:0] b [0:40];
  task automatic build(input logic [3:0] t, input logic [1:0] pr, input logic [7:0] sq, input int n);
    logic [7:0] c; b[0] = SYNC; b[1] = {t, 2'b00, pr}; b[2] = sq; b[3] = 8'(n);
    for (int i = 0; i < n; i++) b[4 + i] = pay[i];
    c = 0; for (int i = 1; i < 4 + n; i++) c = crc8_upd(c, b[i]); b[4 + n] = c;
  endtask
  logic esp_busy = 0;
  task automatic esp_send(input logic [3:0] t, input logic [7:0] sq, input int n);
    logic [7:0] lb [0:40]; wait (!esp_busy); esp_busy = 1; build(t, P_NORMAL, sq, n); for (int i = 0; i < 41; i++) lb[i] = b[i];
    for (int i = 0; i < 5 + n; i++) begin @(negedge clk); u_d = lb[i]; u_v = 1; end
    @(negedge clk); u_v = 0; repeat (3) @(posedge clk); esp_busy = 0;
  endtask
  task automatic host_send(input logic [3:0] t, input logic [1:0] pr, input logic [7:0] sq, input int n);
    logic [7:0] lb [0:40]; build(t, pr, sq, n); for (int i = 0; i < 41; i++) lb[i] = b[i];
    @(negedge clk); hv = 1;
    for (int i = 0; i < 5 + n; i++) begin hd = lb[i]; hl = (i == 4 + n); @(posedge clk); while (!hr) @(posedge clk); @(negedge clk); end
    hv = 0; hl = 0;
  endtask
  task automatic gw_send(input logic [3:0] t, input logic [7:0] sq, input int n);
    logic [7:0] lb [0:40]; build(t, P_NORMAL, sq, n); for (int i = 0; i < 41; i++) lb[i] = b[i];
    for (int i = 0; i < 5 + n; i++) begin @(negedge clk); gs_d = lb[i]; gs_v = 1; gs_l = (i == 4 + n); @(posedge clk); while (!gs_r) @(posedge clk); end
    @(negedge clk); gs_v = 0; gs_l = 0;
  endtask
  task automatic wait_frame(input int port, input logic [3:0] t, input logic [7:0] sq, input int limit, output int idx);
    idx = find(port, t, sq); for (int w = 0; w < limit && idx < 0; w++) begin @(posedge clk); idx = find(port, t, sq); end
  endtask
  // ---------- ESP32 heartbeats ----------
  logic esp_alive = 0; int esp_cnt = 0;
  initial forever begin repeat (200) @(posedge clk);
    if (esp_alive) begin pay[0] = 8'(esp_cnt >> 8); pay[1] = 8'(esp_cnt); pay[2] = 8'd120; pay[3] = 8'h03; esp_send(T_HEARTBEAT, 8'hF0, 4); esp_cnt++; end end
  // ---------- reference diary from the events the SoC really emitted ----------
  logic [7:0] evs [0:255]; int nev = 0;
  always @(posedge clk) if (dut.upload_valid && dut.upload_ready) begin evs[nev] = dut.upload_data; nev++; end
  int pass_cnt = 0, fail_cnt = 0;
  task automatic check(input logic ok, input string what);
    if (ok) begin pass_cnt++; $display("PASS  %s", what); end else begin fail_cnt++; $display("FAIL  %s   (t=%0t)", what, $time); end
  endtask
  logic opened = 0; always @(posedge clk) if (door_open) opened = 1;

  initial begin
    int idx, cnt0; logic [31:0] v; logic [255:0] chain;
    fn[0] = 0; fn[1] = 0; fn[2] = 0; pn[0] = 0; pn[1] = 0; pn[2] = 0;
    $display("=========== WHOLE PLATFORM - self-checking testbench ===========");
    repeat (5) @(posedge clk); rst_n = 1; esp_alive = 1; repeat (3000) @(posedge clk);
    check(hup && dut.hss_up, "host CPU <-> FPGA high-speed link is UP (keep-alive)");
    pay[0] = 8'h00; host_send(T_REG_RD, P_NORMAL, 8'd11, 1); wait_frame(1, T_REG_DATA, 8'd11, 3000, idx);
    check(idx >= 0 && {fp[1][idx][0], fp[1][idx][1], fp[1][idx][2], fp[1][idx][3]} == 32'h45534F43, "host CPU reads the chip ID over the link");
    pay[0] = 8'd30; pay[1] = 8'd60; pay[2] = 8'd70; pay[3] = 0; pay[4] = 0; pay[5] = 8'd5; pay[6] = 0; pay[7] = 0;
    host_send(T_SENSOR, P_EMERGENCY, 8'd12, 8); wait_frame(1, T_RESULT, 8'd12, 3000, idx);
    check(idx >= 0 && fp[1][idx][0] == 8'd1, "CPU -> FPGA Mini-TPU -> CPU: host sends a room snapshot, gets FIRE_RISK back (factory model, secure boot)");
    for (int w = 0; w < 20000 && !(n3 > 0); w++) @(posedge clk);
    check(n3 >= 1 && r3_log[0] == 11'h010 && r3_dlog[0] == 16'h0105, "our AI fire decision is broadcast on CAN: room 3 receives FIRE from room 1");
    pay[0] = 8'h04; pay[1] = 0; pay[2] = 0; pay[3] = 0; pay[4] = 8'h01; host_send(T_REG_WR, P_NORMAL, 8'd13, 5); wait_frame(1, T_NAK, 8'd13, 3000, idx);
    check(idx >= 0, "security applies on every port: unsigned setting change from the host -> NAK");
    repeat (2000) @(posedge clk);

    cnt0 = n3; opened = 0;
    @(negedge clk); r2_req = 1; @(negedge clk); r2_req = 0;
    for (int w = 0; w < 20000 && !opened; w++) @(posedge clk);
    check(opened && buzzer, "room 2 reports FIRE on the building bus -> OUR door opens + alarm (building-wide evacuation)");
    repeat (3000) @(posedge clk);
    begin int echo, evac; echo = 0; evac = 0;
      for (int i = cnt0; i < n3; i++) begin
        if (r3_log[i] == 11'h010 && r3_dlog[i][15:8] == 8'd1) echo++;
        if (r3_log[i] == 11'h020 && r3_dlog[i] == 16'h0110) evac++;
      end
      check(echo == 0, "the FIRE alarm from room 2 is NOT re-broadcast by us (no alarm storm on the bus)");
      check(evac == 1, "room 1 reports EVACUATION COMPLETE (0x020) on the bus: nobody inside");
    end

    for (int i = 0; i < 8; i++) begin @(negedge clk); card_bad = 1; @(negedge clk); card_bad = 0; repeat (60) @(posedge clk); end
    repeat (3000) @(posedge clk);
    pay[0] = 8'h2E; host_send(T_REG_RD, P_NORMAL, 8'd14, 1); wait_frame(1, T_REG_DATA, 8'd14, 3000, idx);
    v = {fp[1][idx][0], fp[1][idx][1], fp[1][idx][2], fp[1][idx][3]};
    chain = 0; for (int b = 0; b < int'(v); b++) begin
      for (int i = 0; i < 32; i++) mb[i] = chain[255 - 8*i -: 8];
      for (int e = 0; e < 8; e++) begin mb[32 + 4*e] = 0; mb[33 + 4*e] = 0; mb[34 + 4*e] = 0; mb[35 + 4*e] = evs[8*b + e]; end
      ml = 64; sha_ref(); chain = dig; end
    pay[0] = 8'h2D; host_send(T_REG_RD, P_NORMAL, 8'd15, 1); wait_frame(1, T_REG_DATA, 8'd15, 3000, idx);
    check(v >= 1 && {fp[1][idx][0], fp[1][idx][1], fp[1][idx][2], fp[1][idx][3]} == chain[255:224],
          $sformatf("CPU cluster sealed %0d diary block(s) of the real room events; seal matches the independent SHA-256 chain", v));

    $display("--- ESP32 crashes ---");
    esp_alive = 0;
    for (int w = 0; w < 5000 && !takeover; w++) @(posedge clk);
    check(takeover, "ESP32 silent -> FPGA takeover");
    for (int w = 0; w < 300000 && oled.bytes_rx < 1024; w++) @(posedge clk);
    check(oled.bytes_rx >= 1024, "FPGA drew the full status screen on the OLED over I2C");
    begin int f; f = $fopen("platform_oled.hex", "w"); for (int i = 0; i < 1024; i++) $fdisplay(f, "%02x", oled.fb[i]); $fclose(f); end
    for (int w = 0; w < 20000 && !(n3 > cnt0 + 1 && r3_log[n3 - 1] == 11'h101); w++) @(posedge clk);
    check(r3_log[n3 - 1] == 11'h101 && r3_dlog[n3 - 1] == 16'h0101, "takeover announced on the CAN bus (ID 0x101: room 1, cause NO HEARTBEAT)");
    rc.card_uid = 32'h11223344; rc.card_present = 1; repeat (4000) @(posedge clk); rc.card_present = 0;
    for (int w = 0; w < 5000 && fn[2] == 0; w++) @(posedge clk);
    begin int found; found = 0; for (int i = 0; i < fn[2]; i++) if (ft[2][i] == T_EVENT && fp[2][i][0] == 8'd4) found = 1;
      check(found, "unknown-card EVENT reaches the gateway over ETHERNET while the ESP32 is dead (nothing lost)"); end
    gw_send(T_PING, 8'd21, 0); wait_frame(2, T_ACK, 8'd21, 5000, idx);
    check(idx >= 0, "gateway manages the room over Ethernet during takeover (PING -> ACK)");
    pay[0] = 8'h17; gw_send(T_REG_RD, 8'd22, 1); wait_frame(2, T_REG_DATA, 8'd22, 5000, idx);
    check(idx >= 0 && fp[2][idx][3][0] == 1'b1, "gateway reads the ESP32 health register remotely: takeover = 1");
    $display("------------------------------------------------------------------------");
    if (fail_cnt == 0) $display("ALL %0d TESTS PASSED", pass_cnt); else $display("%0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
    $finish;
  end
  initial begin #20_000_000; $display("TIMEOUT"); $finish; end
endmodule

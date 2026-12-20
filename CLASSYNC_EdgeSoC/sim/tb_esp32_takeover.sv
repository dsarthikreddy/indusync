// tb_esp32_takeover.sv - self-checking test of the ESP32 failure takeover (Stage 1 of the platform upgrade).
// Models: an ESP32 that sends heartbeats and can crash / freeze / run out of memory / reboot-loop / garble its link,
// and an RC522 card reader. Run in Vivado as simulation set "sim_takeover" (run all).
`timescale 1ns/1ps
module tb_esp32_takeover;
  import edgesoc_pkg::*;
  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;
  logic [7:0] s_tdata = 0; logic s_tvalid = 0, s_tready; logic [7:0] m_tdata; logic m_tvalid, m_tlast;
  logic irq, card_ok = 0, card_bad = 0, gas = 0;
  logic door_open, buzzer, takeover, spi_owner, sck, mosi, cs_n, miso, esp_en_n, quarantine;
  logic [7:0] people;
  logic [7:0] e_txd, g_d; logic e_txen, g_v, g_l;
  logic [3:0] f_type [0:4095]; logic [7:0] f_seq [0:4095]; logic [7:0] f_pay [0:4095][0:3]; int nf = 0;
  iot_ai_edgesoc #(.SECURE_ENFORCE(1'b0), .OPEN_TIME(40), .FACE_TIMEOUT(60), .LOCK_TIME(120), .STABLE(8), .PASS_TIMEOUT(50), .ALARM_TIME(20),
    .HELD_TIME(30), .CAPACITY(3), .RX_TIMEOUT(50), .BATCH_TIMEOUT(200), .QUAR_TIME(1500), .WD_LIMIT(100), .AI_FIRE_HOLD(300),
    .BOOT_GRACE(3000), .SUSPECT_TIME(400), .FAIL_TIME(800), .RESET_PULSE(20), .BOOT_TIME(4000), .REBOOT_WINDOW(5000),
    .VERIFY_N(3), .MAX_RETRIES(3), .HB_STUCK_N(3), .HEAP_LOW_N(3), .REBOOT_N(2), .DUR_SHIFT(4), .HEAP_LOW_KB(8'd20),
    .RFID_POLL(100), .RFID_HOLDOFF(500), .SPI_DIV(2)) dut (
    .clk, .rst_n, .s_rx_tdata(s_tdata), .s_rx_tvalid(s_tvalid), .s_rx_tready(s_tready), .m_tx_tdata(m_tdata), .m_tx_tvalid(m_tvalid),
    .m_tx_tlast(m_tlast), .m_tx_tready(1'b1), .irq, .link_ok(1'b1), .card_ok, .card_bad, .face_ok(1'b0), .face_bad(1'b0),
    .flame_raw(1'b0), .gas_raw(gas), .motion_raw(1'b0), .beam_a_raw(1'b0), .beam_b_raw(1'b0), .door_contact(1'b0),
    .temp_c(8'd25), .hour(5'd8), .minute(6'd0), .door_open, .buzzer, .lights_on(), .fan_on(), .room_full(), .door_alarm(),
    .evac_done(), .night_mode(), .card_locked(), .people_inside(people), .quarantine, .tpu_busy(), .inj_tpu_hang(1'b0),
    .esp32_en_n(esp_en_n), .takeover, .spi_owner_fpga(spi_owner), .spi_sck(sck), .spi_mosi(mosi), .spi_cs_n(cs_n), .spi_miso(miso),
    .case_open(1'b0), .supply_glitch(1'b0), .service_jumper(1'b0), .ent_bit(1'b0), .ent_valid(1'b0), .inj_rom_flip(1'b0), .inj_core_hang(2'b00), .oled_owner_fpga(), .oled_scl_lo(), .oled_sda_lo(), .oled_sda_in(1'b1), .can_tx(), .can_rx(1'b1),
    .eth_txd(e_txd), .eth_tx_en(e_txen), .eth_rxd(8'h00), .eth_rx_dv(1'b0), .hss_tx(), .hss_rx(9'h1BC));
  rc522_model rc (.sck, .mosi, .cs_n, .miso);
  // gateway on the Ethernet backup uplink: during takeover the chip answers over Ethernet
  eth_mac #(.MY_MAC(48'h02005E0000FE), .GW_MAC(48'h02005E000001)) gw (.clk, .rst_n, .s_tdata(8'h0), .s_tvalid(1'b0), .s_tlast(1'b0),
    .s_tready(), .txd(), .tx_en(), .rxd(e_txd), .rx_dv(e_txen), .m_tdata(g_d), .m_tvalid(g_v), .m_tlast(g_l), .rx_good(), .rx_bad());
  logic [7:0] gb [0:15]; int gn = 0, eth_frames = 0;
  always @(posedge clk) if (g_v) begin
    if (gn == 0 && g_d != 8'hA5) ;                                    // padding after the packet
    else begin gb[gn] = g_d; gn = gn + 1;
      if (gn >= 4 && gn == int'(gb[3]) + 5) begin
        f_type[nf] = gb[1][7:4]; f_seq[nf] = gb[2]; for (int k = 0; k < 4; k++) f_pay[nf][k] = gb[4 + k]; nf = nf + 1; gn = 0; eth_frames++;
      end
    end
    if (g_l) gn = 0;
  end

  // ---------- frames from the SoC ----------
  logic [7:0] rxb [0:15]; int rxn = 0;
  always @(posedge clk) if (m_tvalid) begin
    rxb[rxn] = m_tdata; rxn = rxn + 1;
    if (m_tlast) begin f_type[nf] = rxb[1][7:4]; f_seq[nf] = rxb[2];
      for (int k = 0; k < 4; k++) f_pay[nf][k] = rxb[4 + k]; nf = nf + 1; rxn = 0; end
  end
  // ---------- link (shared by the ESP32 model and the test) ----------
  logic link_busy = 1'b0; logic [7:0] pay [0:7];
  task automatic send_packet(input logic [3:0] t, input logic [7:0] sq, input int n, input logic corrupt);
    logic [7:0] b [0:12]; logic [7:0] c;
    wait (!link_busy); link_busy = 1'b1;
    b[0] = SYNC; b[1] = {t, 2'b00, P_NORMAL}; b[2] = sq; b[3] = 8'(n);
    for (int i = 0; i < n; i++) b[4 + i] = pay[i];
    c = 8'h00; for (int i = 1; i < 4 + n; i++) c = crc8_upd(c, b[i]);
    b[4 + n] = corrupt ? ~c : c;
    for (int i = 0; i < 5 + n; i++) begin @(negedge clk); s_tdata = b[i]; s_tvalid = 1'b1; end
    @(negedge clk); s_tvalid = 1'b0; repeat (2) @(posedge clk);
    link_busy = 1'b0;
  endtask
  logic [7:0] seqn = 8'd1;
  task automatic read_reg(input logic [7:0] a, output logic [31:0] v);
    int from, idx; logic [7:0] sq; sq = seqn; seqn++; from = nf;
    wait (!link_busy); link_busy = 1'b1; link_busy = 1'b0;           // keep order simple
    pay[0] = a; send_packet(T_REG_RD, sq, 1, 1'b0);
    idx = -1;
    for (int w = 0; w < 3000 && idx < 0; w++) begin
      for (int i = from; i < nf; i++) if (f_type[i] == T_REG_DATA && f_seq[i] == sq) idx = i;
      @(posedge clk);
    end
    v = (idx >= 0) ? {f_pay[idx][0], f_pay[idx][1], f_pay[idx][2], f_pay[idx][3]} : 32'hFFFF_FFFF;
  endtask
  task automatic write_reg(input logic [7:0] a, input logic [31:0] v);
    logic [7:0] sq; sq = seqn; seqn++;
    pay[0] = a; pay[1] = v[31:24]; pay[2] = v[23:16]; pay[3] = v[15:8]; pay[4] = v[7:0];
    send_packet(T_REG_WR, sq, 5, 1'b0); repeat (40) @(posedge clk);
  endtask

  // ---------- ESP32 model ----------
  localparam int HB_PERIOD = 200, BOOT_DELAY = 300;
  logic esp_alive = 1'b0, esp_bootable = 1'b1, esp_stuck = 1'b0, esp_garble = 1'b0;
  int esp_cnt = 0, esp_heap = 120, en_pulses = 0;
  initial forever begin
    repeat (HB_PERIOD) @(posedge clk);
    if (esp_alive) begin
      pay[0] = 8'(esp_cnt >> 8); pay[1] = 8'(esp_cnt); pay[2] = 8'(esp_heap); pay[3] = 8'h03;
      send_packet(T_HEARTBEAT, 8'hF0, 4, esp_garble);
      if (esp_garble) begin pay[0] = 8'(esp_cnt >> 8); pay[1] = 8'(esp_cnt); pay[2] = 8'(esp_heap); pay[3] = 8'h03;
                            send_packet(T_HEARTBEAT, 8'hF0, 4, 1'b1); end
      if (!esp_stuck) esp_cnt++;
    end
  end
  always @(negedge esp_en_n) begin en_pulses++; esp_alive = 1'b0; end              // EN low: ESP32 held in reset
  always @(posedge esp_en_n) if (rst_n && esp_bootable) begin                      // EN released: it boots
    repeat (BOOT_DELAY) @(posedge clk);
    esp_cnt = 0; esp_stuck = 1'b0; esp_heap = 120; esp_garble = 1'b0; esp_alive = 1'b1;
  end

  // ---------- helpers ----------
  int pass_cnt = 0, fail_cnt = 0;
  logic opened = 1'b0;                                   // did the door open at ANY moment since the last clear?
  always @(posedge clk) if (door_open) opened = 1'b1;
  task automatic check(input logic ok, input string what);
    if (ok) begin pass_cnt++; $display("PASS  %s", what); end
    else    begin fail_cnt++; $display("FAIL  %s   (t=%0t)", what, $time); end
  endtask
  task automatic wait_for(input int limit, output int got_it, input int which);   // which: 0 takeover=1, 1 takeover=0, 2 door open
    got_it = 0;
    for (int w = 0; w < limit && !got_it; w++) begin
      @(posedge clk);
      if ((which == 0 && takeover) || (which == 1 && !takeover) || (which == 2 && door_open)) got_it = 1;
    end
  endtask
  task automatic show_card(input logic [31:0] u); rc.card_uid = u; rc.card_present = 1'b1; endtask
  task automatic remove_card(); rc.card_present = 1'b0; endtask
  function automatic string cause_name(input int c);
    case (c) 1: return "NO HEARTBEAT"; 2: return "STUCK LOOP"; 3: return "LINK CORRUPTED"; 4: return "REBOOT LOOP";
             5: return "LOW MEMORY"; default: return "none"; endcase
  endfunction
  task automatic check_incident(input int exp_cause, input int exp_outcome, input string what);
    logic [31:0] v;
    read_reg(8'h18, v);
    $display("      incident: cause=%0d (%s) outcome=%s restarts=%0d duration=%0d units",
             v[31:28], cause_name(v[31:28]), v[27:24] == 1 ? "RECOVERED" : (v[27:24] == 2 ? "NEEDS REPAIR" : (v[27:24] == 3 ? "REPAIRED" : "?")), v[23:20], v[15:0]);
    check(int'(v[31:28]) == exp_cause && int'(v[27:24]) == exp_outcome, what);
  endtask

  initial begin
    logic [31:0] v; int ok, p0;
    $display("=========== ESP32 failure takeover - self-checking testbench ===========");
    repeat (5) @(posedge clk); rst_n = 1'b1; repeat (5) @(posedge clk);
    esp_alive = 1'b1; repeat (900) @(posedge clk);
    read_reg(8'h17, v); check(v[6:4] == 3'd1 && v[0] == 0, "ESP32 heartbeats seen -> supervisor NORMAL, ESP32 in control");
    write_reg(8'h20, 32'h4E095EF8); write_reg(8'h21, 32'h86E70102);
    read_reg(8'h20, v); check(v == 32'h4E095EF8, "allowed cards stored in the FPGA (provisioned by the ESP32 while healthy)");

    $display("--- A. ESP32 crashes (dead, will not restart at first) ---");
    esp_bootable = 1'b0; esp_alive = 1'b0; p0 = en_pulses;
    wait_for(2000, ok, 0);
    check(ok && spi_owner == 1, "no heartbeat -> FPGA TAKEOVER, card-reader bus switched to the FPGA");
    check(irq == 1, "interrupt line raised (status LED / external alarm)");
    repeat (40) @(posedge clk); check(en_pulses > p0, "FPGA pulsed the ESP32 EN pin to restart it");
    show_card(32'h4E095EF8); wait_for(4000, ok, 2); remove_card();
    check(ok, "registered card 4E 09 5E F8 read by the FPGA over SPI -> door opens (card-only mode)");
    repeat (60) @(posedge clk);
    repeat (10) @(posedge clk); opened = 1'b0;
    card_ok = 1; @(posedge clk); card_ok = 0; repeat (60) @(posedge clk);
    check(!opened, "fake 'card OK' signal from the broken ESP32 is ignored (isolation)");
    repeat (600) @(posedge clk);
    opened = 1'b0; show_card(32'h11223344); repeat (4000) @(posedge clk); remove_card();
    check(!opened, "unknown card 11 22 33 44 -> door never opened");
    repeat (600) @(posedge clk);
    opened = 1'b0; rc.bad_bcc = 1'b1; show_card(32'h86E70102); repeat (4000) @(posedge clk); remove_card(); rc.bad_bcc = 1'b0;
    check(!opened, "card read with a wrong checksum (BCC) is rejected, door never opened");
    esp_bootable = 1'b1;                                                        // ESP32 can start again
    wait_for(40000, ok, 1);
    check(ok && spi_owner == 0 && cs_n == 1, "ESP32 booted, 3 healthy heartbeats verified -> control HANDED BACK");
    read_reg(8'h19, v); check(v == 1, "1 incident recorded");
    check_incident(1, 1, "incident A: cause NO HEARTBEAT, outcome RECOVERED");

    $display("--- B. ESP32 software stuck in a loop (heartbeat counter frozen) ---");
    repeat (400) @(posedge clk); esp_stuck = 1'b1;
    wait_for(3000, ok, 0); check(ok, "frozen counter -> TAKEOVER");
    wait_for(40000, ok, 1); check(ok, "restart cleared the stuck software -> handed back");
    check_incident(2, 1, "incident B: cause STUCK LOOP, outcome RECOVERED");

    $display("--- C. ESP32 running out of memory (your real 'Failed to allocate' problem) ---");
    repeat (400) @(posedge clk); esp_heap = 10; repeat (900) @(posedge clk);
    read_reg(8'h17, v); read_reg(8'h03, p0);
    check(v[1] == 1 && v[0] == 0 && p0[4] == 1, "free memory below 20 KB for 3 beats -> EARLY WARNING before any crash");
    esp_alive = 1'b0;
    wait_for(2000, ok, 0); wait_for(40000, ok, 1);
    check(ok, "it then crashed -> takeover -> restarted -> handed back");
    check_incident(5, 1, "incident C: cause LOW MEMORY (diagnosed from the warning), outcome RECOVERED");

    $display("--- D. ESP32 rebooting by itself again and again ---");
    repeat (800) @(posedge clk); esp_cnt = 0; repeat (600) @(posedge clk); esp_cnt = 0;
    wait_for(1500, ok, 0); check(ok, "2 unexpected restarts in a short time -> REBOOT LOOP takeover");
    wait_for(40000, ok, 1);
    check_incident(4, 1, "incident D: cause REBOOT LOOP, outcome RECOVERED");

    $display("--- E. corrupted link (heartbeats arrive damaged) ---");
    repeat (400) @(posedge clk); esp_garble = 1'b1;
    wait_for(3000, ok, 0); check(ok && quarantine, "only damaged heartbeats -> link quarantined + TAKEOVER");
    wait_for(40000, ok, 1);
    check_incident(3, 1, "incident E: cause LINK CORRUPTED, outcome RECOVERED");

    $display("--- F. lockdown policy + ESP32 permanently dead ---");
    repeat (400) @(posedge clk); write_reg(8'h24, 32'd1);
    esp_bootable = 1'b0; esp_alive = 1'b0;
    wait_for(2000, ok, 0); check(ok, "ESP32 dead -> TAKEOVER (lockdown policy)");
    repeat (400) @(posedge clk); opened = 1'b0; show_card(32'h4E095EF8); repeat (4000) @(posedge clk); remove_card();
    check(!opened, "lockdown: even a registered card never opens the door");
    gas = 1'b1; repeat (40) @(posedge clk);
    check(door_open == 1, "fire still opens the door in lockdown (safety first)");
    gas = 1'b0;
    repeat (32000) @(posedge clk);
    read_reg(8'h17, v); check(v[6:4] == 3'd6 && takeover == 1, "3 restarts failed -> NEEDS REPAIR, FPGA keeps running the door");
    check_incident(1, 2, "incident F: outcome NEEDS REPAIR after 3 restarts");

    $display("--- G. technician replaces the ESP32 ---");
    write_reg(8'h24, 32'd0); esp_bootable = 1'b1; esp_cnt = 0; esp_alive = 1'b1;
    wait_for(5000, ok, 1); check(ok, "new ESP32 heartbeats verified -> control handed back");
    check_incident(1, 3, "incident G: recorded as REPAIRED (by a person), not as a self-recovery");

    $display("--- H. planned maintenance (ESP32 firmware update) ---");
    repeat (400) @(posedge clk); p0 = en_pulses;
    write_reg(8'h05, 32'h5); esp_alive = 1'b0;
    check(takeover == 1, "maintenance switch -> FPGA runs the door during the update");
    repeat (300) @(posedge clk); show_card(32'h86E70102); wait_for(4000, ok, 2); remove_card();
    check(ok, "card-only entry works during the update");
    repeat (1500) @(posedge clk);
    check(en_pulses == p0, "no restart pulses during planned maintenance");
    esp_cnt = 0; esp_alive = 1'b1; repeat (300) @(posedge clk); write_reg(8'h05, 32'h1);
    wait_for(3000, ok, 1); check(ok, "updated ESP32 back -> handed back");
    read_reg(8'h19, v); check(v == 0, "planned maintenance is not logged as a failure");

    $display("------------------------------------------------------------------------");
    if (fail_cnt == 0) $display("ALL %0d TESTS PASSED", pass_cnt); else $display("%0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
    $finish;
  end
  initial begin #3_000_000; $display("TIMEOUT"); $finish; end
endmodule

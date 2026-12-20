// tb_iot_ai_edgesoc.sv - self-checking testbench for the IoT-AI EdgeSoC. It plays the role of the ESP32:
// sends packets, reads every answer, compares every AI decision with a reference model, injects faults.
// Vivado: Run Behavioral Simulation, then type  run all  in the Tcl Console.
`timescale 1ns/1ps
module tb_iot_ai_edgesoc;
  import edgesoc_pkg::*;
  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;

  // ---------------- DUT ----------------
  logic [7:0] s_tdata = 0; logic s_tvalid = 0, s_tready;
  logic [7:0] m_tdata; logic m_tvalid, m_tlast, m_tready;
  logic irq, link_ok = 1, inj_hang = 0, tx_stall = 0;
  logic card_ok = 0, card_bad = 0, face_ok = 0, face_bad = 0, flame = 0, gas = 0, motion = 0, beam_a = 0, beam_b = 0, contact = 0;
  logic [7:0] temp = 8'd25; logic [4:0] hour = 5'd8; logic [5:0] minute = 6'd0;
  logic door_open, buzzer, lights_on, fan_on, room_full, door_alarm, evac_done, night_mode, card_locked, quarantine, tpu_busy;
  logic [7:0] people;
  logic [7:0] lfsr = 8'h5A;
  always @(posedge clk) lfsr <= {lfsr[6:0], lfsr[7] ^ lfsr[5] ^ lfsr[4] ^ lfsr[3]};
  assign m_tready = !(tx_stall && lfsr[0]);           // optional random back-pressure from the "ESP32"

  iot_ai_edgesoc #(.SECURE_ENFORCE(1'b0), .OPEN_TIME(40), .FACE_TIMEOUT(60), .LOCK_TIME(120), .STABLE(8), .PASS_TIMEOUT(50), .ALARM_TIME(20),
    .HELD_TIME(30), .CAPACITY(3), .RX_TIMEOUT(50), .BATCH_TIMEOUT(200), .QUAR_TIME(1500), .WD_LIMIT(100),
    .AI_FIRE_HOLD(300), .QDEPTH(8), .AGE_LIMIT(3), .STUCK_LIMIT(4)) dut (
    .clk, .rst_n, .s_rx_tdata(s_tdata), .s_rx_tvalid(s_tvalid), .s_rx_tready(s_tready),
    .m_tx_tdata(m_tdata), .m_tx_tvalid(m_tvalid), .m_tx_tlast(m_tlast), .m_tx_tready(m_tready), .irq, .link_ok,
    .card_ok, .card_bad, .face_ok, .face_bad, .flame_raw(flame), .gas_raw(gas), .motion_raw(motion), .beam_a_raw(beam_a),
    .beam_b_raw(beam_b), .door_contact(contact), .temp_c(temp), .hour, .minute, .door_open, .buzzer, .lights_on, .fan_on,
    .room_full, .door_alarm, .evac_done, .night_mode, .card_locked, .people_inside(people), .quarantine, .tpu_busy,
    .inj_tpu_hang(inj_hang), .esp32_en_n(), .takeover(), .spi_owner_fpga(), .spi_sck(), .spi_mosi(), .spi_cs_n(), .spi_miso(1'b0),
    .case_open(1'b0), .supply_glitch(1'b0), .service_jumper(1'b0), .ent_bit(1'b0), .ent_valid(1'b0), .inj_rom_flip(1'b0), .inj_core_hang(2'b00), .oled_owner_fpga(), .oled_scl_lo(), .oled_sda_lo(), .oled_sda_in(1'b1), .can_tx(), .can_rx(1'b1),
    .eth_txd(), .eth_tx_en(), .eth_rxd(8'h00), .eth_rx_dv(1'b0), .hss_tx(), .hss_rx(9'h1BC));

  // ---------------- receive every packet the SoC sends ----------------
  logic [7:0] rxb [0:15]; int rxn = 0;
  logic [3:0] f_type [0:1023]; logic [7:0] f_seq [0:1023]; logic [7:0] f_pay [0:1023][0:7]; int nf = 0, bad_frames = 0;
  logic [7:0] mc; int mk;
  always @(posedge clk) if (m_tvalid && m_tready) begin
    rxb[rxn] = m_tdata; rxn = rxn + 1;
    if (m_tlast) begin
      mc = 8'h00;
      for (mk = 1; mk < rxn - 1; mk++) mc = crc8_upd(mc, rxb[mk]);
      if (rxb[0] != SYNC || mc != rxb[rxn-1] || int'(rxb[3]) + 5 != rxn) bad_frames = bad_frames + 1;
      f_type[nf] = rxb[1][7:4]; f_seq[nf] = rxb[2];
      for (mk = 0; mk < 8; mk++) f_pay[nf][mk] = (4 + mk < rxn - 1) ? rxb[4 + mk] : 8'h00;
      nf = nf + 1; rxn = 0;
    end
  end

  // ---------------- helpers ----------------
  int pass_cnt = 0, fail_cnt = 0;
  task automatic check(input logic ok, input string what);
    if (ok) begin pass_cnt++; $display("PASS  %s", what); end
    else    begin fail_cnt++; $display("FAIL  %s   (t=%0t)", what, $time); end
  endtask
  task automatic tick(input int n); repeat (n) @(posedge clk); endtask

  logic [7:0] pay [0:31];
  logic [7:0] seqn = 8'd1;
  task automatic send_packet(input logic [3:0] t, input logic [1:0] pr, input logic [7:0] sq, input int n,
                             input int corrupt, input int cut);
    logic [7:0] b [0:40]; int nb; logic [7:0] c;
    b[0] = SYNC; b[1] = {t, 2'b00, pr}; b[2] = sq; b[3] = 8'(n);
    for (int i = 0; i < n; i++) b[4 + i] = pay[i];
    c = 8'h00;
    for (int i = 1; i < 4 + n; i++) c = crc8_upd(c, b[i]);
    b[4 + n] = corrupt ? (c ^ 8'h5A) : c;
    nb = (cut > 0) ? cut : 5 + n;
    for (int i = 0; i < nb; i++) begin @(negedge clk); s_tdata = b[i]; s_tvalid = 1'b1; end
    @(negedge clk); s_tvalid = 1'b0;
    tick(2);
  endtask

  // find a frame of a given type and sequence number (searching from 'from')
  function automatic int find_frame(input logic [3:0] t, input logic [7:0] sq, input int from);
    for (int i = from; i < nf; i++) if (f_type[i] == t && f_seq[i] == sq) return i;
    return -1;
  endfunction
  task automatic wait_frame(input logic [3:0] t, input logic [7:0] sq, input int from, input int limit, output int idx);
    idx = find_frame(t, sq, from);
    for (int w = 0; w < limit && idx < 0; w++) begin tick(1); idx = find_frame(t, sq, from); end
  endtask

  task automatic read_reg(input logic [7:0] addr, output logic [31:0] val);
    int idx, from; from = nf;
    pay[0] = addr; send_packet(T_REG_RD, P_NORMAL, seqn, 1, 0, 0);
    wait_frame(T_REG_DATA, seqn, from, 2000, idx);
    val = (idx >= 0) ? {f_pay[idx][0], f_pay[idx][1], f_pay[idx][2], f_pay[idx][3]} : 32'hFFFF_FFFF;
    seqn = seqn + 1;
  endtask
  task automatic write_reg(input logic [7:0] addr, input logic [31:0] val, output logic acked);
    int idx, from; from = nf;
    pay[0] = addr; pay[1] = val[31:24]; pay[2] = val[23:16]; pay[3] = val[15:8]; pay[4] = val[7:0];
    send_packet(T_REG_WR, P_NORMAL, seqn, 5, 0, 0);
    wait_frame(T_ACK, seqn, from, 2000, idx);
    acked = (idx >= 0); seqn = seqn + 1;
  endtask

  // ---------------- reference model of the AI layer ----------------
  int W [0:7][0:3];
  int Bv [0:3];
  int feat [0:7];
  int exp_class, exp_score;
  task automatic golden();
    int s [0:3];
    for (int c = 0; c < 4; c++) begin
      s[c] = Bv[c];
      for (int k = 0; k < 8; k++) s[c] = s[c] + feat[k] * W[k][c];
    end
    exp_class = 0; exp_score = s[0];
    for (int c = 1; c < 4; c++) if (s[c] > exp_score) begin exp_class = c; exp_score = s[c]; end
  endtask
  task automatic set_feat(input int f0, f1, f2, f3, f4, f5, f6, f7);
    feat[0] = f0; feat[1] = f1; feat[2] = f2; feat[3] = f3; feat[4] = f4; feat[5] = f5; feat[6] = f6; feat[7] = f7;
  endtask
  task automatic send_sensor(input logic [1:0] pr, input logic [7:0] sq);
    for (int i = 0; i < 8; i++) pay[i] = 8'(feat[i]);
    send_packet(T_SENSOR, pr, sq, 8, 0, 0);
  endtask
  // remembers the expected answer for every sensor sequence number
  int e_class [0:255]; int e_score [0:255];
  task automatic sensor_expect(input logic [1:0] pr, input logic [7:0] sq);
    golden(); e_class[sq] = exp_class; e_score[sq] = exp_score; send_sensor(pr, sq);
  endtask
  function automatic logic result_ok(input int idx, input logic [7:0] sq);
    logic [31:0] sc;
    if (idx < 0) return 1'b0;
    sc = {f_pay[idx][1], f_pay[idx][2], f_pay[idx][3], f_pay[idx][4]};
    return (int'(f_pay[idx][0]) == e_class[sq]) && ($signed(sc) == e_score[sq]);
  endfunction

  // features: 0 temp-25C, 1 gas, 2 smoke, 3 motion, 4 sound, 5 people, 6 door-open s, 7 night(0/50)
  // classes:  0 NORMAL, 1 FIRE_RISK, 2 INTRUSION, 3 OVERCROWD
  initial begin
    int idx, i0, i1, i2, i3, from, t0, ack_i; logic [31:0] v; logic ok;
    for (int k = 0; k < 8; k++) for (int c = 0; c < 4; c++) W[k][c] = 0;
    W[0][1] = 2; W[1][1] = 2; W[2][1] = 3;                                  // fire: hot + gas + smoke
    W[3][2] = 2; W[4][2] = 1; W[5][2] = -5; W[6][2] = 1; W[7][2] = 2;      // intrusion: motion at night in an empty room
    W[0][3] = 1; W[4][3] = 1; W[5][3] = 4;                                  // overcrowd: many people, noise, heat
    Bv[0] = 40; Bv[1] = -60; Bv[2] = -80; Bv[3] = -100;

    $display("================ IoT-AI EdgeSoC self-checking testbench ================");
    tick(5); rst_n = 1'b1; tick(5);

    $display("--- 1. link check ---");
    from = nf; send_packet(T_PING, P_NORMAL, 8'd200, 0, 0, 0); wait_frame(T_ACK, 8'd200, from, 500, idx);
    check(idx >= 0, "PING -> ACK (link works)");
    read_reg(8'h00, v); check(v == 32'h45534F43, "register 00 reads the chip ID 'ESOC'");
    read_reg(8'h01, v); check(v == 32'h0001_0000, "register 01 reads version 1.0");

    $display("--- 2. load the AI weights and biases ---");
    for (int k = 0; k < 8; k++) for (int c = 0; c < 4; c++) pay[k * 4 + c] = 8'(W[k][c]);
    from = nf; send_packet(T_WEIGHT, P_NORMAL, 8'd201, 32, 0, 0); wait_frame(T_ACK, 8'd201, from, 500, idx);
    check(idx >= 0, "32 weights loaded by DMA (ACK)");
    for (int c = 0; c < 4; c++) pay[c] = 8'(Bv[c]);
    from = nf; send_packet(T_BIAS, P_NORMAL, 8'd202, 4, 0, 0); wait_frame(T_ACK, 8'd202, from, 500, idx);
    check(idx >= 0, "4 biases loaded (ACK)");

    $display("--- 3. one batch of 4 room snapshots (TX with random back-pressure) ---");
    tx_stall = 1;
    from = nf;
    set_feat(2, 5, 0, 20, 20, 10, 0, 0);  sensor_expect(P_NORMAL, 8'd10);   // normal class
    set_feat(30, 60, 70, 10, 10, 5, 0, 0); sensor_expect(P_NORMAL, 8'd11);  // fire risk
    set_feat(0, 0, 0, 60, 10, 0, 5, 50);  sensor_expect(P_NORMAL, 8'd12);   // intrusion
    set_feat(6, 5, 0, 30, 60, 40, 0, 0);  sensor_expect(P_NORMAL, 8'd13);   // overcrowd
    wait_frame(T_RESULT, 8'd13, from, 3000, i3);
    i0 = find_frame(T_RESULT, 8'd10, from); i1 = find_frame(T_RESULT, 8'd11, from); i2 = find_frame(T_RESULT, 8'd12, from);
    check(result_ok(i0, 8'd10) && f_pay[i0][0] == 0, "snapshot 1 -> NORMAL, score matches the reference model exactly");
    check(result_ok(i1, 8'd11) && f_pay[i1][0] == 1, "snapshot 2 -> FIRE_RISK, score matches");
    check(result_ok(i2, 8'd12) && f_pay[i2][0] == 2, "snapshot 3 -> INTRUSION, score matches");
    check(result_ok(i3, 8'd13) && f_pay[i3][0] == 3, "snapshot 4 -> OVERCROWD, score matches");
    tx_stall = 0;
    tick(5);
    check(door_open == 1 && buzzer == 1, "AI said FIRE_RISK -> door opens for evacuation + alarm (AI linked to the door)");
    check(irq == 1, "interrupt raised to wake the ESP32");
    wait_frame(T_EVENT, 8'd0, 0, 500, idx);
    check(idx >= 0 && f_pay[idx][0] == 8'd5, "room event FIRE_ALARM (code 5) sent to the ESP32 over the link");
    tick(400);
    check(door_open == 0, "AI fire hold expired -> door closes again");

    $display("--- 4. low delay: emergency snapshot does not wait for a full batch ---");
    from = nf; set_feat(1, 2, 3, 4, 5, 6, 0, 0); sensor_expect(P_EMERGENCY, 8'd20); t0 = $time;
    wait_frame(T_RESULT, 8'd20, from, 3000, idx);
    check(result_ok(idx, 8'd20) && ($time - t0) < 600, $sformatf("EMERGENCY snapshot answered in %0d ns (no batch wait)", $time - t0));
    from = nf; set_feat(3, 1, 0, 9, 2, 7, 1, 0); sensor_expect(P_NORMAL, 8'd21); t0 = $time;
    wait_frame(T_RESULT, 8'd21, from, 3000, idx);
    check(result_ok(idx, 8'd21) && ($time - t0) >= 1500, $sformatf("single NORMAL snapshot waits for the batch timeout (%0d ns) to save energy", $time - t0));

    $display("--- 5. priority + no starvation (AI engine asleep while traffic builds up) ---");
    write_reg(8'h05, 32'h0, ok); check(ok, "CONTROL: AI engine put to sleep");
    from = nf;
    for (int k = 0; k < 5; k++) begin set_feat(k, 10, 0, 5, 5, 3, 0, 0); sensor_expect(P_NORMAL, 8'(100 + k)); end
    set_feat(9, 9, 1, 1, 1, 1, 1, 0); sensor_expect(P_BACKGROUND, 8'd110);
    for (int k = 0; k < 5; k++) begin set_feat(k, 0, 2, 40, 3, 2, 0, 0); sensor_expect(P_REALTIME, 8'(120 + k)); end
    read_reg(8'h02, v);
    check(v[0] == 0 && v[1] == 0 && v[6:4] == 3'd4, "while asleep: 4 snapshots wait in the AI buffer, nothing computed");
    write_reg(8'h05, 32'h1, ok); check(ok, "commands still work while sensors wait (no head-of-line blocking)");
    wait_frame(T_RESULT, 8'd124, from, 6000, idx);
    begin int all_ok, i104, i110, i120, i124; all_ok = 1;
      for (int k = 0; k < 5; k++) if (!result_ok(find_frame(T_RESULT, 8'(100 + k), from), 8'(100 + k))) all_ok = 0;
      for (int k = 0; k < 5; k++) if (!result_ok(find_frame(T_RESULT, 8'(120 + k), from), 8'(120 + k))) all_ok = 0;
      if (!result_ok(find_frame(T_RESULT, 8'd110, from), 8'd110)) all_ok = 0;
      check(all_ok == 1, "all 11 snapshots answered correctly after waking up");
      i104 = find_frame(T_RESULT, 8'd104, from); i110 = find_frame(T_RESULT, 8'd110, from);
      i120 = find_frame(T_RESULT, 8'd120, from); i124 = find_frame(T_RESULT, 8'd124, from);
      check(i120 < i104, "REALTIME traffic served before older NORMAL traffic (priority)");
      check(i110 < i124, "BACKGROUND snapshot served before the REALTIME queue emptied (no starvation)");
    end

    $display("--- 6. faults: detect, isolate, recover ---");
    from = nf; send_packet(T_PING, P_NORMAL, 8'd210, 0, 1, 0); tick(50);
    read_reg(8'h08, v); check(v == 1 && find_frame(T_ACK, 8'd210, from) < 0, "corrupted packet (bad CRC) detected and dropped");
    send_packet(T_PING, P_NORMAL, 8'd211, 0, 0, 3); tick(80);
    read_reg(8'h09, v); check(v == 1, "packet cut in the middle -> timeout, receiver recovered by itself");
    from = nf; send_packet(T_PING, P_NORMAL, 8'd212, 0, 0, 0); wait_frame(T_ACK, 8'd212, from, 500, idx);
    check(idx >= 0, "next good packet accepted after the timeout");
    send_packet(4'hE, P_NORMAL, 8'd213, 0, 0, 0); tick(20);
    read_reg(8'h0B, v); check(v == 1, "unknown packet type -> INVALID fault counted");
    from = nf; send_packet(T_PING, P_NORMAL, 8'd214, 0, 0, 0); wait_frame(T_ACK, 8'd214, from, 500, idx);
    for (int k = 0; k < 4; k++) send_packet(T_PING, P_NORMAL, 8'(215 + k), 0, 1, 0);
    tick(10);
    check(quarantine == 1, "4 bad packets in a row -> link QUARANTINED");
    read_reg(8'h03, v); check(v[3] == 1 && v[1] == 1, "interrupt flags: fault + quarantine pending");
    from = nf; set_feat(5, 5, 5, 5, 5, 5, 5, 0); sensor_expect(P_NORMAL, 8'd30); tick(400);
    check(find_frame(T_RESULT, 8'd30, from) < 0, "during quarantine a NORMAL snapshot is blocked");
    from = nf; set_feat(25, 50, 60, 0, 0, 2, 0, 0); sensor_expect(P_EMERGENCY, 8'd31); wait_frame(T_RESULT, 8'd31, from, 1000, idx);
    check(result_ok(idx, 8'd31), "during quarantine an EMERGENCY snapshot still gets through");
    read_reg(8'h16, v); check(v >= 1, "quarantine drops are counted (register 16)");
    tick(1600);
    check(quarantine == 0, "quarantine ends by itself after QUAR_TIME (automatic recovery)");
    from = nf; set_feat(5, 4, 3, 2, 1, 0, 0, 0); sensor_expect(P_NORMAL, 8'd32); wait_frame(T_RESULT, 8'd32, from, 2000, idx);
    check(result_ok(idx, 8'd32), "normal traffic accepted again after quarantine");

    write_reg(8'h05, 32'h0, ok);                                 // overflow: AI asleep, flood the buffer
    from = nf;
    for (int k = 0; k < 13; k++) begin set_feat(k, k, 1, 2, 3, 4, 0, 0); sensor_expect(P_NORMAL, 8'(40 + k)); end
    read_reg(8'h0A, v); check(v == 2, "flood of 13 snapshots while asleep -> 2 OVERFLOWS (buffer full), counted not crashed");
    write_reg(8'h05, 32'h1, ok); check(ok, "reserved slot lets the wake-up command in even with a full buffer");
    wait_frame(T_RESULT, 8'd50, from, 6000, idx); tick(400);
    begin int got; got = 0;
      for (int k = 0; k < 11; k++) if (result_ok(find_frame(T_RESULT, 8'(40 + k), from), 8'(40 + k))) got++;
      check(got == 11, "the 11 stored snapshots are all answered correctly after waking up");
    end

    set_feat(1, 1, 1, 1, 1, 1, 1, 0); sensor_expect(P_REALTIME, 8'd60); tick(300);    // stuck sensor: same snapshot 4 times
    for (int k = 1; k < 4; k++) begin sensor_expect(P_REALTIME, 8'(60 + k)); tick(300); end
    read_reg(8'h0C, v); check(v == 1, "same snapshot 4 times in a row -> STUCK SENSOR fault");

    inj_hang = 1;                                                // watchdog: AI engine frozen on purpose
    from = nf; set_feat(7, 7, 7, 0, 0, 0, 0, 0); sensor_expect(P_EMERGENCY, 8'd70); tick(300);
    read_reg(8'h0D, v); check(v == 1 && find_frame(T_RESULT, 8'd70, from) < 0, "frozen AI engine -> WATCHDOG aborts it (no lock-up)");
    inj_hang = 0;
    from = nf; set_feat(8, 1, 1, 0, 0, 0, 0, 0); sensor_expect(P_EMERGENCY, 8'd71); wait_frame(T_RESULT, 8'd71, from, 1000, idx);
    check(result_ok(idx, 8'd71), "AI engine works again after the watchdog recovery");

    $display("--- 7. interrupts ---");
    write_reg(8'h03, 32'hF, ok); tick(5);
    read_reg(8'h03, v); check(v[3:0] == 4'h0 && irq == 0, "write-1-to-clear empties the interrupt flags, IRQ line low");
    write_reg(8'h04, 32'h0, ok); card_bad = 1; tick(1); card_bad = 0; tick(10);
    check(irq == 0, "masked: a new room alarm does not raise IRQ");
    write_reg(8'h04, 32'hF, ok); tick(2); check(irq == 1, "unmasked: the waiting room alarm raises IRQ");

    $display("--- 8. room events + room status through the link ---");
    wait_frame(T_EVENT, 8'd1, 0, 2000, idx);
    begin int found; found = 0; for (int i = 0; i < nf; i++) if (f_type[i] == T_EVENT && f_pay[i][0] == 8'd4) found = 1;
      check(found == 1, "unknown card at the door -> EVENT code 4 reaches the ESP32");
    end
    card_ok = 1; tick(1); card_ok = 0; tick(2); face_ok = 1; tick(1); face_ok = 0; tick(4);
    read_reg(8'h14, v); check(v[8] == 1, "ROOM_STATUS register shows the door open after card + face");
    tick(60);

    $display("--- 9. performance report ---");
    begin logic [31:0] rxok, bat, busy, le, ln, lb;
      read_reg(8'h06, rxok); read_reg(8'h0E, bat); read_reg(8'h0F, busy);
      read_reg(8'h10, le); read_reg(8'h11, ln); read_reg(8'h12, lb);
      $display("      packets received OK : %0d", rxok);
      $display("      AI batches          : %0d   (AI busy %0d clocks = %0d ns)", bat, busy, busy * 10);
      $display("      worst queue wait    : emergency %0d, normal %0d, background %0d clocks", le, ln, lb);
      check(le < lb, "emergency traffic waits less than background traffic");
    end
    check(bad_frames == 0, $sformatf("all %0d packets sent by the SoC had a correct format and CRC", nf));

    $display("------------------------------------------------------------------------");
    if (fail_cnt == 0) $display("ALL %0d TESTS PASSED", pass_cnt);
    else $display("%0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
    $finish;
  end
  initial begin #5_000_000; $display("TIMEOUT"); $finish; end
endmodule

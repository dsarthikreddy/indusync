// tb_security.sv - self-checking test of Stage 2 security. Contains an independent SHA-256 / HMAC reference model
// (simulation only) used to sign commands exactly like the ESP32 firmware would.
`timescale 1ns/1ps
module tb_security;
  import edgesoc_pkg::*;
  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;
  logic [7:0] s_tdata = 0; logic s_tvalid = 0, s_tready; logic [7:0] m_tdata; logic m_tvalid, m_tlast;
  logic irq, gas = 0, case_open = 0, glitch = 0, jumper = 0, rom_flip = 0, ent_bit = 0, ent_valid = 0, ent_stuck = 0;
  logic door_open, buzzer;
  localparam logic [255:0] KEY = 256'h5341525448494b2d524f4f4d2d4b45592d3230323600000000000000000000ff;
  iot_ai_edgesoc #(.OPEN_TIME(40), .FACE_TIMEOUT(60), .LOCK_TIME(120), .STABLE(8), .PASS_TIMEOUT(50), .ALARM_TIME(20),
    .HELD_TIME(30), .CAPACITY(3), .RX_TIMEOUT(50), .BATCH_TIMEOUT(200), .QUAR_TIME(1500), .WD_LIMIT(100), .AI_FIRE_HOLD(300),
    .FACTORY_KEY(KEY)) dut (
    .clk, .rst_n, .s_rx_tdata(s_tdata), .s_rx_tvalid(s_tvalid), .s_rx_tready(s_tready), .m_tx_tdata(m_tdata), .m_tx_tvalid(m_tvalid),
    .m_tx_tlast(m_tlast), .m_tx_tready(1'b1), .irq, .link_ok(1'b1), .card_ok(1'b0), .card_bad(1'b0), .face_ok(1'b0), .face_bad(1'b0),
    .flame_raw(1'b0), .gas_raw(gas), .motion_raw(1'b0), .beam_a_raw(1'b0), .beam_b_raw(1'b0), .door_contact(1'b0),
    .temp_c(8'd25), .hour(5'd8), .minute(6'd0), .door_open, .buzzer, .lights_on(), .fan_on(), .room_full(), .door_alarm(),
    .evac_done(), .night_mode(), .card_locked(), .people_inside(), .quarantine(), .tpu_busy(), .inj_tpu_hang(1'b0),
    .esp32_en_n(), .takeover(), .spi_owner_fpga(), .spi_sck(), .spi_mosi(), .spi_cs_n(), .spi_miso(1'b0),
    .case_open, .supply_glitch(glitch), .service_jumper(jumper), .ent_bit, .ent_valid, .inj_rom_flip(rom_flip), .inj_core_hang(2'b00), .oled_owner_fpga(), .oled_scl_lo(), .oled_sda_lo(), .oled_sda_in(1'b1), .can_tx(), .can_rx(1'b1),
    .eth_txd(), .eth_tx_en(), .eth_rxd(8'h00), .eth_rx_dv(1'b0), .hss_tx(), .hss_rx(9'h1BC));
  // noise source model (stands in for the ring oscillators)
  always @(posedge clk) begin ent_valid <= ~ent_valid; ent_bit <= ent_stuck ? 1'b1 : $urandom_range(0, 1); end

  `include "sha256_ref.svh"

  // ---------------- link helpers ----------------
  logic [7:0] rxb [0:15]; int rxn = 0; logic [3:0] f_type [0:4095]; logic [7:0] f_seq [0:4095]; logic [7:0] f_pay [0:4095][0:4]; int nf = 0;
  always @(posedge clk) if (m_tvalid) begin
    rxb[rxn] = m_tdata; rxn = rxn + 1;
    if (m_tlast) begin f_type[nf] = rxb[1][7:4]; f_seq[nf] = rxb[2]; for (int k = 0; k < 5; k++) f_pay[nf][k] = rxb[4 + k]; nf = nf + 1; rxn = 0; end
  end
  logic [7:0] pay [0:31]; logic [7:0] seqn = 8'd1;
  task automatic send_packet(input logic [3:0] t, input logic [1:0] pr, input logic [7:0] sq, input int n);
    logic [7:0] b [0:40]; logic [7:0] c;
    b[0] = SYNC; b[1] = {t, 2'b00, pr}; b[2] = sq; b[3] = 8'(n);
    for (int i = 0; i < n; i++) b[4 + i] = pay[i];
    c = 8'h00; for (int i = 1; i < 4 + n; i++) c = crc8_upd(c, b[i]); b[4 + n] = c;
    for (int i = 0; i < 5 + n; i++) begin @(negedge clk); s_tdata = b[i]; s_tvalid = 1'b1; end
    @(negedge clk); s_tvalid = 1'b0; repeat (2) @(posedge clk);
  endtask
  task automatic wait_reply(input logic [7:0] sq, output logic [3:0] typ, output logic [31:0] v);
    int from; from = 0; typ = 4'h0; v = 32'hFFFF_FFFF;
    for (int w = 0; w < 4000 && typ == 0; w++) begin
      for (int i = 0; i < nf; i++) if (f_seq[i] == sq && (f_type[i] == T_ACK || f_type[i] == T_NAK || f_type[i] == T_REG_DATA)) begin
        typ = f_type[i]; v = {f_pay[i][0], f_pay[i][1], f_pay[i][2], f_pay[i][3]}; f_seq[i] = 8'hFF; f_type[i] = 4'h0; end
      @(posedge clk);
    end
  endtask
  task automatic read_reg(input logic [7:0] a, output logic [31:0] v);
    logic [3:0] typ; logic [7:0] sq; sq = seqn; seqn = (seqn == 8'hFE) ? 8'd1 : seqn + 1;
    pay[0] = a; send_packet(T_REG_RD, P_NORMAL, sq, 1); wait_reply(sq, typ, v);
  endtask
  // signed command: AUTH ticket (counter + 8-byte tag) followed by the command itself
  logic [31:0] session, ctr = 0;
  task automatic signed_cmd(input logic [3:0] t, input int n, input logic [255:0] k, input int tamper_payload,
                            input int reuse_ctr, output logic [3:0] typ);
    logic [7:0] sq; logic [31:0] v; logic [7:0] save [0:31];
    sq = seqn; seqn = (seqn == 8'hFE) ? 8'd1 : seqn + 1;
    if (!reuse_ctr) ctr = ctr + 1;
    msgx[0] = session[31:24]; msgx[1] = session[23:16]; msgx[2] = session[15:8]; msgx[3] = session[7:0];
    msgx[4] = ctr[31:24]; msgx[5] = ctr[23:16]; msgx[6] = ctr[15:8]; msgx[7] = ctr[7:0]; msgx[8] = {4'd0, t}; msgx[9] = sq;
    for (int i = 0; i < n; i++) begin msgx[10 + i] = pay[i]; save[i] = pay[i]; end
    msgxl = 10 + n; hmac_ref(k);
    pay[0] = ctr[31:24]; pay[1] = ctr[23:16]; pay[2] = ctr[15:8]; pay[3] = ctr[7:0];
    for (int i = 0; i < 8; i++) pay[4 + i] = dig[255 - 8*i -: 8];
    if (tamper_payload == 2) pay[11] = pay[11] ^ 8'h80;           // forged: only the LAST tag byte is wrong
    send_packet(T_AUTH, P_NORMAL, 8'h00, 12);
    for (int i = 0; i < n; i++) pay[i] = save[i];
    if (tamper_payload == 1) pay[n - 1] = pay[n - 1] ^ 8'h01;              // attacker changes the command after signing
    send_packet(t, P_NORMAL, sq, n); wait_reply(sq, typ, v);
  endtask
  task automatic reg_write_signed(input logic [7:0] a, input logic [31:0] val, input int tamper, input int reuse, output logic [3:0] typ);
    pay[0] = a; pay[1] = val[31:24]; pay[2] = val[23:16]; pay[3] = val[15:8]; pay[4] = val[7:0];
    signed_cmd(T_REG_WR, 5, KEY, tamper, reuse, typ);
  endtask
  task automatic ai_class(input logic [7:0] f0, f1, f2, input logic [7:0] sq, output int cls);
    pay[0] = f0; pay[1] = f1; pay[2] = f2; for (int i = 3; i < 8; i++) pay[i] = 8'd0; pay[5] = 8'd5;
    send_packet(T_SENSOR, P_EMERGENCY, sq, 8); cls = -1;
    for (int w = 0; w < 1500 && cls < 0; w++) begin
      for (int i = 0; i < nf; i++) if (f_type[i] == T_RESULT && f_seq[i] == sq) begin cls = f_pay[i][0]; f_seq[i] = 8'hFF; end
      @(posedge clk);
    end
  endtask

  int pass_cnt = 0, fail_cnt = 0;
  task automatic check(input logic ok, input string what);
    if (ok) begin pass_cnt++; $display("PASS  %s", what); end else begin fail_cnt++; $display("FAIL  %s   (t=%0t)", what, $time); end
  endtask
  task automatic boot();
    logic [31:0] v;
    rst_n = 1'b0; repeat (5) @(posedge clk); rst_n = 1'b1; nf = 0;
    repeat (1500) @(posedge clk);
    read_reg(8'h27, session); ctr = 0;
  endtask

  initial begin
    logic [31:0] v, v2, s1; logic [3:0] typ; int cls;
    $display("=========== Stage 2: hardware security - self-checking testbench ===========");
    boot();
    read_reg(8'h26, v);
    check(v[2] && v[3] && v[8], "secure boot: factory AI model fingerprint matched -> model loaded");
    check(v[4] && v[6] && session != 0, $sformatf("random generator healthy, session ID %h created at power-up", session));
    ai_class(8'd30, 8'd60, 8'd70, 8'd50, cls);
    check(cls == 1, "factory AI works with NO ESP32 upload: fire snapshot -> FIRE_RISK");
    read_reg(8'h2A, v); read_reg(8'h2A, v2); check(v != v2 && v != 0, "two random-number reads give different values");

    $display("--- signed commands ---");
    pay[0] = 8'h04; pay[1] = 0; pay[2] = 0; pay[3] = 0; pay[4] = 8'h0F; send_packet(T_REG_WR, P_NORMAL, 8'd200, 5);
    wait_reply(8'd200, typ, v); check(typ == T_NAK, "UNSIGNED setting change -> refused (NAK)");
    reg_write_signed(8'h04, 32'h0000_000F, 0, 0, typ); read_reg(8'h04, v);
    check(typ == T_ACK && v == 32'h0F, "correctly SIGNED setting change -> accepted and applied");
    reg_write_signed(8'h04, 32'h0000_003F, 0, 1, typ); read_reg(8'h04, v);
    check(typ == T_NAK && v == 32'h0F, "same ticket replayed (old counter) -> refused as REPLAY");
    reg_write_signed(8'h04, 32'h0000_007F, 1, 0, typ); read_reg(8'h04, v);
    check(typ == T_NAK && v == 32'h0F, "command altered after signing -> signature fails -> refused");
    reg_write_signed(8'h04, 32'h0000_007F, 2, 0, typ); read_reg(8'h04, v);
    check(typ == T_NAK && v == 32'h0F, "tag correct except its LAST byte -> refused (all 64 bits checked)");
    read_reg(8'h29, v); read_reg(8'h2B, v2); check(v == 3 && v2 == 1, "security counters: 3 bad signatures (incl. unsigned), 1 replay");
    pay[0] = 8'h39; pay[1] = 0; pay[2] = 0; pay[3] = 0; pay[4] = 0; signed_cmd(T_REG_WR, 5, KEY, 0, 0, typ);
    read_reg(8'h26, v); check(v[7] == 1, "ENFORCE cannot be switched off, even by a signed command");

    $display("--- secure AI model loading ---");
    for (int i = 0; i < 32; i++) pay[i] = 8'd0; pay[1] = 8'd0;                // fake model: fire weights all zero
    pay[2*4+0] = 8'd50;                                                        // smoke pushes towards NORMAL
    send_packet(T_WEIGHT, P_NORMAL, 8'd201, 32); wait_reply(8'd201, typ, v);
    check(typ == T_NAK, "FAKE unsigned AI model (ignores fire) -> refused");
    ai_class(8'd30, 8'd60, 8'd70, 8'd51, cls); check(cls == 1, "old trusted model still detects fire");
    for (int i = 0; i < 32; i++) pay[i] = 8'd0;
    pay[0*4+1] = 8'd3; pay[1*4+1] = 8'd3; pay[2*4+1] = 8'd3; pay[5*4+3] = 8'd4;   // new model, properly signed
    signed_cmd(T_WEIGHT, 32, KEY, 0, 0, typ);
    check(typ == T_ACK, "properly SIGNED new AI model -> accepted");
    signed_cmd(T_WEIGHT, 32, 256'hBAD, 0, 0, typ);
    check(typ == T_NAK, "model signed with the WRONG key -> refused");

    $display("--- reboot: old tickets die with the old session ---");
    s1 = session; boot();
    check(session != s1, $sformatf("new random session after reboot (%h -> %h)", s1, session));
    session = s1; ctr = 100; reg_write_signed(8'h04, 32'h0000_0003, 0, 0, typ);
    check(typ == T_NAK, "ticket made for the PREVIOUS session -> refused");
    read_reg(8'h27, session); reg_write_signed(8'h04, 32'h0000_0003, 0, 0, typ);
    check(typ == T_ACK, "ticket for the current session -> accepted");

    $display("--- tamper ---");
    case_open = 1'b1; repeat (10) @(posedge clk); case_open = 1'b0;
    read_reg(8'h26, v); check(v[0] == 0 && v[1] == 1 && dut.u_keys.key == 256'd0, "box opened -> signing key bits physically ERASED (all zero), tamper flag set");
    reg_write_signed(8'h04, 32'h0000_0007, 0, 0, typ); check(typ == T_NAK, "with the key erased, even correctly signed commands are refused");
    gas = 1'b1; repeat (40) @(posedge clk); check(door_open == 1, "fire safety still works after tamper (door opens)"); gas = 1'b0;
    pay[0] = 8'h30; pay[1] = 8'h11; pay[2] = 0; pay[3] = 0; pay[4] = 0; send_packet(T_REG_WR, P_NORMAL, 8'd202, 5); wait_reply(8'd202, typ, v);
    check(typ == T_NAK, "new key cannot be written without the physical service jumper");
    jumper = 1'b1;
    for (int i = 0; i < 8; i++) begin pay[0] = 8'h30 + 8'(i); {pay[1], pay[2], pay[3], pay[4]} = KEY[255 - 32*i -: 32];
      send_packet(T_REG_WR, P_NORMAL, 8'(210 + i), 5); wait_reply(8'(210 + i), typ, v); end
    pay[0] = 8'h38; {pay[1], pay[2], pay[3], pay[4]} = 32'h1; send_packet(T_REG_WR, P_NORMAL, 8'd220, 5); wait_reply(8'd220, typ, v);
    jumper = 1'b0; read_reg(8'h26, v);
    check(v[0] == 1 && v[1] == 0, "technician with the jumper re-provisions the key -> key valid again");
    reg_write_signed(8'h04, 32'h0000_0007, 0, 0, typ); check(typ == T_ACK, "signed commands work again");
    glitch = 1'b1; repeat (10) @(posedge clk); glitch = 1'b0; read_reg(8'h26, v);
    check(v[0] == 0 && v[1] == 1, "supply glitch attack -> key erased too");
    read_reg(8'h2C, v); check(v == 2, "2 tamper events counted");

    $display("--- random generator failure ---");
    ent_stuck = 1'b1; repeat (200) @(posedge clk);
    read_reg(8'h26, v); read_reg(8'h2A, v2);
    check(v[5] == 1 && v2 == 0, "noise source stuck -> health test FAILS, no weak random numbers given out");
    read_reg(8'h03, v); check(v[6] == 1, "security interrupt raised");
    ent_stuck = 1'b0;

    $display("--- corrupted factory AI image ---");
    rom_flip = 1'b1; boot(); rom_flip = 1'b0;
    read_reg(8'h26, v); check(v[2] == 1 && v[3] == 0 && v[8] == 0, "1 flipped bit in the factory AI image -> fingerprint mismatch -> NOT loaded");
    ai_class(8'd30, 8'd60, 8'd70, 8'd52, cls); check(cls == -1, "AI refuses to run without a trusted model");
    for (int i = 0; i < 32; i++) pay[i] = 8'd0; pay[0*4+1] = 8'd2; pay[1*4+1] = 8'd2; pay[2*4+1] = 8'd3;
    signed_cmd(T_WEIGHT, 32, KEY, 0, 0, typ);
    pay[0] = 8'd40; pay[1] = 8'hC4; pay[2] = 8'hB0; pay[3] = 8'h9C; signed_cmd(T_BIAS, 4, KEY, 0, 0, typ);
    ai_class(8'd30, 8'd60, 8'd70, 8'd53, cls); check(cls == 1, "after a SIGNED model upload the AI works again (recovery)");

    $display("------------------------------------------------------------------------");
    if (fail_cnt == 0) $display("ALL %0d TESTS PASSED", pass_cnt); else $display("%0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
    $finish;
  end
  initial begin #6_000_000; $display("TIMEOUT"); $finish; end
endmodule

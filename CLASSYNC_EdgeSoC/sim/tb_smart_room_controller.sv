// tb_smart_room_controller.sv - self-checking testbench: "one day at the SARTHIK Room door".
// Vivado: Run Simulation > Run Behavioral Simulation, then type  run all  in the Tcl Console. Read the PASS/FAIL lines.
`timescale 1ns/1ps
module tb_smart_room_controller;
  // short times so the simulation is fast (the real chip uses seconds)
  localparam logic [31:0] OPEN_T = 40, FACE_T = 60, LOCK_T = 120, STABLE_T = 8, PASS_T = 50, ALARM_T = 20;
  localparam int DEPTH = 8;
  localparam logic [31:0] HELD_T = 30;

  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;                                   // 100 MHz clock

  logic card_ok = 0, card_bad = 0, face_ok = 0, face_bad = 0, flame = 0, gas = 0, beam_a = 0, beam_b = 0;
  logic cloud_ok = 1, upload_ready = 1;
  logic motion = 0, contact = 0, ext_fire = 0;
  logic [7:0] temp = 8'd25; logic [4:0] hour = 5'd8; logic [5:0] minute = 6'd0;
  logic fan_on, room_full, door_alarm, evac_done, night_mode;
  logic door_open, buzzer, lights_on, card_locked, upload_valid;
  logic [7:0] people, upload_data;
  logic [3:0] waiting;
  logic [15:0] lost;

  smart_room_controller #(.OPEN_TIME(OPEN_T), .FACE_TIMEOUT(FACE_T), .LOCK_TIME(LOCK_T), .STABLE(STABLE_T),
                          .PASS_TIMEOUT(PASS_T), .ALARM_TIME(ALARM_T), .FIFO_DEPTH(DEPTH),
                          .CAPACITY(8'd5), .HELD_TIME(HELD_T)) dut (
    .clk, .rst_n, .card_ok, .card_bad, .face_ok, .face_bad, .flame_raw(flame), .gas_raw(gas),
    .beam_a_raw(beam_a), .beam_b_raw(beam_b), .cloud_ok, .upload_ready, .door_open, .buzzer, .lights_on,
    .card_locked, .people_inside(people), .upload_valid, .upload_data, .events_waiting(waiting), .events_lost(lost),
    .motion_raw(motion), .temp_c(temp), .door_contact(contact), .hour, .minute, .ext_fire, .card_only(1'b0),
    .fan_on, .room_full, .door_alarm, .evac_done, .night_mode);

  // ---------- the "cloud": records every event the chip uploads ----------
  logic [7:0] got [0:63]; int ngot = 0;
  logic [7:0] exp_ev [0:63]; int nexp = 0;
  always @(posedge clk) if (upload_valid && upload_ready) begin got[ngot] = upload_data; ngot = ngot + 1; end

  int pass_cnt = 0, fail_cnt = 0;
  task automatic check(input logic ok, input string what);
    if (ok) begin pass_cnt++; $display("PASS  %s", what); end
    else    begin fail_cnt++; $display("FAIL  %s   (time %0t)", what, $time); end
  endtask
  task automatic expect_event(input logic [7:0] code); exp_ev[nexp] = code; nexp++; endtask
  task automatic tick(input int n); repeat (n) @(posedge clk); endtask
  task automatic tap_card();   card_ok  = 1; tick(1); card_ok  = 0; tick(2); endtask
  task automatic tap_unknown();card_bad = 1; tick(1); card_bad = 0; tick(2); endtask
  task automatic face_match(); face_ok  = 1; tick(1); face_ok  = 0; tick(2); endtask
  task automatic face_wrong(); face_bad = 1; tick(1); face_bad = 0; tick(2); endtask
  task automatic walk_in();  beam_a = 1; tick(3); beam_b = 1; tick(3); beam_a = 0; tick(3); beam_b = 0; tick(4); endtask
  task automatic walk_out(); beam_b = 1; tick(3); beam_a = 1; tick(3); beam_b = 0; tick(3); beam_a = 0; tick(4); endtask

  initial begin
    $display("=== CLASSYNC Smart Room Controller - one day at the door ===");
    tick(5); rst_n = 1; tick(5);

    $display("--- Stage 1 + 4: normal entry ---");
    tap_card(); face_match(); expect_event(8'd1);
    check(door_open == 1, "card + face OK -> door opens");
    walk_in(); expect_event(8'd6);
    check(people == 1 && lights_on == 1, "1 person walked in -> count 1, lights ON");
    tick(int'(OPEN_T) + 5);
    check(door_open == 0, "door closes by itself after the open time");

    $display("--- Stage 4: tailgating ---");
    tap_card(); face_match(); expect_event(8'd1);
    walk_in(); expect_event(8'd6);
    walk_in(); expect_event(8'd8);
    check(buzzer == 1, "2nd person walked in on the same card -> TAILGATING alarm");
    check(people == 3, "people inside = 3");
    tick(int'(OPEN_T) + 5);

    $display("--- Stage 1: wrong face 3 times ---");
    tap_card(); face_wrong(); expect_event(8'd2);
    tap_card(); face_wrong(); expect_event(8'd2);
    check(card_locked == 0 && door_open == 0, "2 wrong faces -> door stays closed, not locked yet");
    tap_card(); face_wrong(); expect_event(8'd3);
    check(card_locked == 1, "3rd wrong face -> card LOCKED");
    tap_card(); expect_event(8'd9); face_match();
    check(door_open == 0, "while locked, even the right face cannot open the door");
    tick(int'(LOCK_T) + 5);
    check(card_locked == 0, "lock time over -> card unlocked");
    tap_card(); face_match(); expect_event(8'd1);
    check(door_open == 1, "after the lock, card + face works again");
    tick(int'(OPEN_T) + 5);

    $display("--- Stage 1: unknown card ---");
    tick(int'(ALARM_T) + 2);
    tap_unknown(); expect_event(8'd4);
    check(buzzer == 1 && door_open == 0, "unknown card -> alarm, door closed");
    tick(int'(ALARM_T) + 2);

    $display("--- Stage 2: sensor glitch vs real smoke ---");
    gas = 1; tick(3); gas = 0; tick(20);
    check(buzzer == 0 && door_open == 0, "3-cycle gas glitch ignored (no false alarm)");
    gas = 1; tick(int'(STABLE_T) + 6); expect_event(8'd5);
    check(buzzer == 1 && door_open == 1, "real smoke -> FIRE alarm + door opens for evacuation");
    tick(10);
    gas = 0; tick(int'(STABLE_T) + 8);
    check(buzzer == 0 && door_open == 0, "smoke gone -> alarm off, door closes");

    $display("--- Stage 3: Wi-Fi down, nothing lost ---");
    cloud_ok = 0; tick(2);
    begin int n_before; n_before = ngot;
      walk_out(); expect_event(8'd7); walk_out(); expect_event(8'd7); walk_out(); expect_event(8'd7);
      check(waiting == 3 && ngot == n_before, "Wi-Fi down: 3 events kept in the buffer, none sent");
      check(people == 0 && lights_on == 0, "everyone left -> count 0, lights OFF (energy saver)");
    end
    cloud_ok = 1; tick(10);
    check(waiting == 0, "Wi-Fi back: all waiting events sent");

    $display("--- Stage 3: buffer full ---");
    cloud_ok = 0; tick(2);
    for (int i = 0; i < 10; i++) begin tap_unknown(); if (i < DEPTH) expect_event(8'd4); end
    check(waiting == DEPTH && lost == 2, "10 events while offline, buffer holds 8 -> 2 counted as LOST");
    cloud_ok = 1; tick(20);
    check(waiting == 0, "Wi-Fi back: buffer emptied");


    $display("--- New: late arrival + fan ---");
    tick(int'(ALARM_T) + 2);
    hour = 5'd9; minute = 6'd30;
    tap_card(); face_match(); expect_event(8'd10);
    check(door_open == 1, "09:30 (class starts 09:00) -> door opens, entry marked LATE");
    walk_in(); expect_event(8'd6);
    temp = 8'd31; tick(3); check(fan_on == 1, "31 C with 1 person inside -> fan ON");
    temp = 8'd29; tick(3); check(fan_on == 1, "29 C -> fan stays ON (no on/off flicker)");
    temp = 8'd27; tick(3); check(fan_on == 0, "27 C -> fan OFF");
    temp = 8'd31; tick(3); walk_out(); expect_event(8'd7); tick(3);
    check(fan_on == 0 && people == 0, "hot but the room is empty -> fan OFF (saves power)");
    temp = 8'd25; hour = 5'd8; minute = 6'd0; tick(int'(OPEN_T) + 5);

    $display("--- New: room full ---");
    tap_card(); face_match(); expect_event(8'd1);
    walk_in(); expect_event(8'd6);
    for (int k = 0; k < 4; k++) begin walk_in(); expect_event(8'd8); end
    check(room_full == 1 && people == 5, "5 people inside (capacity 5) -> ROOM FULL");
    tick(int'(OPEN_T) + 5); tick(int'(ALARM_T) + 2);
    tap_card(); expect_event(8'd11);
    check(door_open == 0, "room full -> door does not open for one more person");
    for (int k = 0; k < 5; k++) begin walk_out(); expect_event(8'd7); end
    check(room_full == 0 && people == 0, "everyone left -> room no longer full");
    tick(int'(ALARM_T) + 2);

    $display("--- New: door forced / held open ---");
    contact = 1; tick(4); expect_event(8'd12);
    check(door_alarm == 1 && buzzer == 1, "door pushed open while LOCKED -> FORCED alarm");
    contact = 0; tick(4);
    check(door_alarm == 0, "door shut again -> door alarm stops");
    tick(int'(ALARM_T) + 2);
    tap_card(); face_match(); expect_event(8'd1);
    contact = 1; tick(int'(HELD_T) + 4); expect_event(8'd13);
    check(door_alarm == 1, "door held open too long -> 'please close the door' alarm");
    contact = 0; tick(int'(OPEN_T) + 5); tick(int'(ALARM_T) + 2);

    $display("--- New: night ---");
    hour = 5'd23; tick(2);
    check(night_mode == 1, "23:00 -> NIGHT mode");
    tap_card(); expect_event(8'd14);
    check(door_open == 0, "at night a card does not open the door");
    tick(int'(ALARM_T) + 2);
    motion = 1; tick(int'(STABLE_T) + 6); expect_event(8'd15);
    check(buzzer == 1, "movement in the EMPTY room at night -> INTRUDER alarm");
    motion = 0; tick(int'(STABLE_T) + 4); hour = 5'd10; tick(int'(ALARM_T) + 2);

    $display("--- New: fire evacuation ---");
    tap_card(); face_match(); expect_event(8'd10);                // 10:00 is after class start -> LATE
    walk_in(); expect_event(8'd6); walk_in(); expect_event(8'd8);
    tick(int'(OPEN_T) + 5);
    gas = 1; tick(int'(STABLE_T) + 6); expect_event(8'd5);
    check(door_open == 1 && evac_done == 0, "fire with 2 people inside -> door open, evacuation NOT complete");
    walk_out(); expect_event(8'd7); walk_out(); expect_event(8'd7); expect_event(8'd16); tick(3);
    check(evac_done == 1, "last person out -> EVACUATION COMPLETE");
    gas = 0; tick(int'(STABLE_T) + 8);
    ext_fire = 1; tick(4); expect_event(8'd5); expect_event(8'd16);   // room already empty -> evacuation complete at once
    check(door_open == 1, "fire decided by the AI engine (ext_fire) also opens the door");
    ext_fire = 0; tick(6);
    $display("--- Stage 3: what the cloud received ---");
    begin int same; same = (ngot == nexp);
      for (int i = 0; i < nexp && i < ngot; i++) if (got[i] !== exp_ev[i]) same = 0;
      check(same, $sformatf("cloud received all %0d events in the right order", nexp));
    end

    $display("------------------------------------------------------------");
    if (fail_cnt == 0) $display("ALL %0d TESTS PASSED", pass_cnt);
    else $display("%0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
    $finish;
  end
  initial begin #2_000_000; $display("TIMEOUT"); $finish; end
endmodule

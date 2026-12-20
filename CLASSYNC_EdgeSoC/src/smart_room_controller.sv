// smart_room_controller.sv - TOP of the CLASSYNC "Smart Room Controller" chip (simulation project).
// Stage 1 door rules + Stage 2 sensor guard + Stage 3 offline event buffer + Stage 4 occupancy & tailgating.
// Event codes stored in the buffer (sent to the cloud when it is reachable):
//   1 ENTRY_GRANTED  2 FACE_WRONG  3 CARD_LOCKED  4 UNKNOWN_CARD  5 FIRE_ALARM
//   6 PERSON_IN      7 PERSON_OUT  8 TAILGATING   9 LOCKED_CARD_TAPPED
//  10 LATE_ENTRY    11 ROOM_FULL_DENIED  12 DOOR_FORCED  13 DOOR_HELD_OPEN
//  14 NIGHT_DENIED  15 INTRUDER          16 EVACUATION_COMPLETE
`timescale 1ns/1ps
module smart_room_controller #(
  parameter logic [31:0] OPEN_TIME    = 32'd300_000_000,   // all times in clock cycles (100 MHz)
  parameter logic [31:0] FACE_TIMEOUT = 32'd600_000_000,
  parameter logic [31:0] LOCK_TIME    = 32'd3_000_000_000,
  parameter logic [31:0] STABLE       = 32'd5_000_000,
  parameter logic [31:0] PASS_TIMEOUT = 32'd200_000_000,
  parameter logic [31:0] ALARM_TIME   = 32'd200_000_000,
  parameter int          FIFO_DEPTH   = 16,
  parameter logic [7:0]  CAPACITY     = 8'd40,              // most people allowed in the room
  parameter int          CLASS_H      = 9,                  // class starts 09:00
  parameter int          CLASS_M      = 0,
  parameter int          GRACE_MIN    = 5,                  // up to 09:05 is still on time
  parameter int          NIGHT_START  = 22,                 // 22:00 ...
  parameter int          NIGHT_END    = 6,                  // ... to 06:00 = night
  parameter logic [7:0]  FAN_ON_C     = 8'd30,
  parameter logic [7:0]  FAN_OFF_C    = 8'd28,
  parameter logic [31:0] HELD_TIME    = 32'd2_000_000_000
)(
  input  logic clk, rst_n,
  // Stage 1 inputs (from the RFID reader and the face-recognition result)
  input  logic card_ok, card_bad, face_ok, face_bad,
  // Stage 2 sensors (raw, noisy) + comfort / safety inputs
  input  logic flame_raw, gas_raw, motion_raw,
  input  logic [7:0] temp_c,        // room temperature (C)
  input  logic door_contact,        // 1 = door physically open
  input  logic [4:0] hour,          // time of day from the board's internet clock
  input  logic [5:0] minute,
  input  logic ext_fire,          // fire decided by the AI engine (Mini-TPU)
  input  logic card_only,         // FPGA takeover: card alone opens (no face check available)
  // Stage 4 doorway beams (1 = blocked)
  input  logic beam_a_raw, beam_b_raw,
  // Stage 3 cloud link
  input  logic cloud_ok, upload_ready,
  // outputs
  output logic       door_open,     // servo
  output logic       buzzer,        // alarm sound
  output logic       lights_on,     // energy saver: off when the room is empty
  output logic       card_locked,
  output logic [7:0] people_inside,
  output logic       upload_valid,
  output logic [7:0] upload_data,
  output logic [$clog2(FIFO_DEPTH):0] events_waiting,
  output logic [15:0] events_lost,
  output logic       fan_on,        // comfort: fan
  output logic       room_full,     // "ROOM FULL" sign
  output logic       door_alarm,    // door forced / left open
  output logic       evac_done,     // fire: everyone is out
  output logic       night_mode,
  output logic       ev_now,        // pulse: an event happened this clock (before any buffering)
  output logic [7:0] ev_now_code
);
  localparam logic [7:0] E_GRANTED = 8'd1, E_FACE_WRONG = 8'd2, E_LOCKOUT = 8'd3, E_UNKNOWN = 8'd4, E_FIRE = 8'd5,
                         E_IN = 8'd6, E_OUT = 8'd7, E_TAILGATE = 8'd8, E_LOCKED_TAP = 8'd9,
                         E_LATE = 8'd10, E_FULL = 8'd11, E_FORCED = 8'd12, E_HELD = 8'd13,
                         E_NIGHT = 8'd14, E_INTRUDER = 8'd15, E_EVAC = 8'd16;

  // ---- Stage 2: clean sensors ----
  logic [2:0] clean;
  sensor_guard #(.N(3), .STABLE(STABLE)) u_guard (.clk, .rst_n, .raw({motion_raw, gas_raw, flame_raw}), .clean(clean));
  logic fire, fire_q;
  assign fire = clean[0] | clean[1] | ext_fire;

  // doorway beams: 2-flop synchronizers only (they must react fast)
  logic [1:0] ba, bb;
  always_ff @(posedge clk or negedge rst_n)
    if (!rst_n) begin ba <= '0; bb <= '0; end else begin ba <= {ba[0], beam_a_raw}; bb <= {bb[0], beam_b_raw}; end

  // ---- time of day: night and late ----
  int now_min;
  always_comb begin
    now_min    = int'(hour) * 60 + int'(minute);
    night_mode = (int'(hour) >= NIGHT_START) || (int'(hour) < NIGHT_END);
  end
  logic late;
  assign late = !night_mode && (now_min > CLASS_H * 60 + CLASS_M + GRACE_MIN);
  assign room_full = (people_inside >= CAPACITY);

  // ---- Stage 1: door ----
  logic ev_granted, ev_face_wrong, ev_lockout, ev_unknown, ev_locked_tap, ev_full_denied, ev_night_denied;
  door_access_fsm #(.OPEN_TIME(OPEN_TIME), .FACE_TIMEOUT(FACE_TIMEOUT), .LOCK_TIME(LOCK_TIME)) u_door (
    .clk, .rst_n, .card_ok, .card_bad, .face_ok, .face_bad, .fire(fire), .deny_full(room_full), .deny_night(night_mode), .card_only(card_only),
    .door_open(door_open), .ev_granted, .ev_face_wrong, .ev_lockout, .ev_unknown, .ev_locked_tap,
    .ev_full_denied, .ev_night_denied, .locked(card_locked));

  // ---- Stage 4: occupancy + tailgating ----
  logic ev_in, ev_out, ev_tailgate, room_empty;
  occupancy_counter #(.PASS_TIMEOUT(PASS_TIMEOUT)) u_occ (
    .clk, .rst_n, .beam_a(ba[1]), .beam_b(bb[1]), .granted(ev_granted), .door_open(door_open),
    .ev_in, .ev_out, .ev_tailgate, .people_in(people_inside), .room_empty(room_empty));
  assign lights_on = !room_empty;

  // ---- comfort + safety (fan, door watch, night intruder, evacuation) ----
  logic ev_forced, ev_held, ev_intruder, ev_evac;
  comfort_safety #(.FAN_ON_C(FAN_ON_C), .FAN_OFF_C(FAN_OFF_C), .HELD_TIME(HELD_TIME)) u_cs (
    .clk, .rst_n, .temp_c, .people(people_inside), .door_cmd_open(door_open), .door_contact, .night(night_mode),
    .motion(clean[2]), .fire, .fan_on, .ev_forced, .ev_held, .ev_intruder, .ev_evac_done(ev_evac),
    .door_alarm, .evac_done);

  // ---- events -> code (priority if two happen in the same clock) ----
  logic       wr_en;
  logic [7:0] code;
  always_comb begin
    wr_en = 1'b1;
    if (fire && !fire_q)     code = E_FIRE;
    else if (ev_evac)        code = E_EVAC;
    else if (ev_forced)      code = E_FORCED;
    else if (ev_intruder)    code = E_INTRUDER;
    else if (ev_tailgate)    code = E_TAILGATE;
    else if (ev_unknown)     code = E_UNKNOWN;
    else if (ev_lockout)     code = E_LOCKOUT;
    else if (ev_locked_tap)  code = E_LOCKED_TAP;
    else if (ev_face_wrong)  code = E_FACE_WRONG;
    else if (ev_held)        code = E_HELD;
    else if (ev_night_denied) code = E_NIGHT;
    else if (ev_full_denied) code = E_FULL;
    else if (ev_granted)     code = late ? E_LATE : E_GRANTED;   // late arrivals are marked
    else if (ev_in)          code = E_IN;
    else if (ev_out)         code = E_OUT;
    else begin code = 8'd0; wr_en = 1'b0; end
  end

  assign ev_now = wr_en; assign ev_now_code = code;

  // ---- Stage 3: offline buffer ----
  event_fifo #(.DEPTH(FIFO_DEPTH), .W(8)) u_fifo (
    .clk, .rst_n, .wr_en, .wr_data(code), .cloud_ok, .upload_ready, .upload_valid, .upload_data,
    .count(events_waiting), .lost(events_lost));

  // ---- buzzer: fire, or a short alarm after any security event ----
  logic [31:0] alarm_t;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin alarm_t <= '0; fire_q <= 1'b0; end
    else begin
      fire_q <= fire;
      if (ev_unknown || ev_lockout || ev_locked_tap || ev_face_wrong || ev_tailgate ||
          ev_intruder || ev_forced || ev_full_denied || ev_night_denied) alarm_t <= ALARM_TIME;
      else if (alarm_t != '0) alarm_t <= alarm_t - 1'b1;
    end
  end
  assign buzzer = fire || door_alarm || (alarm_t != '0);
endmodule

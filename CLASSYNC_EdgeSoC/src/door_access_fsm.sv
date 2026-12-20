// door_access_fsm.sv - STAGE 1: the door rules of the CLASSYNC board, as a hardware state machine.
// Rules: card OK -> look for face; face OK -> door opens for OPEN_TIME then closes by itself;
// 3 wrong faces in a row -> card locked for LOCK_TIME; unknown card -> alarm; FIRE -> door opens (emergency exit).
`timescale 1ns/1ps
module door_access_fsm #(
  parameter logic [31:0] OPEN_TIME    = 32'd300_000_000,    // 3 s at 100 MHz (times are in clock cycles)
  parameter logic [31:0] FACE_TIMEOUT = 32'd600_000_000,    // 6 s to show the face
  parameter logic [31:0] LOCK_TIME    = 32'd3_000_000_000,  // 30 s card lock
  parameter int          MAX_WRONG    = 3
)(
  input  logic clk, rst_n,
  input  logic card_ok,      // 1-clock pulse: a registered card was tapped
  input  logic card_bad,     // 1-clock pulse: unknown card
  input  logic face_ok,      // 1-clock pulse: face matches the card
  input  logic face_bad,     // 1-clock pulse: face does not match
  input  logic fire,         // level: fire / gas emergency (from the sensor guard)
  input  logic deny_full,    // level: room is full
  input  logic deny_night,   // level: night hours, no entry
  input  logic card_only,    // level: FPGA takeover mode, ESP32 (face check) unavailable -> card alone opens
  output logic door_open,    // level: servo open
  output logic ev_granted,   // pulses (events)
  output logic ev_face_wrong,
  output logic ev_lockout,
  output logic ev_unknown,
  output logic ev_locked_tap,
  output logic ev_full_denied,
  output logic ev_night_denied,
  output logic locked        // level: card is locked
);
  typedef enum logic [2:0] {IDLE, WAIT_FACE, OPEN, LOCKED, EMERGENCY} state_t;
  state_t st;
  logic [31:0] timer;
  logic [1:0]  wrong;

  assign door_open = (st == OPEN) || (st == EMERGENCY);
  assign locked    = (st == LOCKED);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st <= IDLE; timer <= '0; wrong <= '0;
      {ev_granted, ev_face_wrong, ev_lockout, ev_unknown, ev_locked_tap, ev_full_denied, ev_night_denied} <= '0;
    end else begin
      {ev_granted, ev_face_wrong, ev_lockout, ev_unknown, ev_locked_tap, ev_full_denied, ev_night_denied} <= '0;
      timer <= timer + 1'b1;
      if (fire) begin
        st <= EMERGENCY;                                   // safety first: open for evacuation
      end else case (st)
        IDLE: begin
          if (card_bad) ev_unknown <= 1'b1;
          else if (card_ok && deny_night) ev_night_denied <= 1'b1;      // night: closed
          else if (card_ok && deny_full)  ev_full_denied  <= 1'b1;      // room full
          else if (card_ok && card_only) begin st <= OPEN; timer <= '0; wrong <= '0; ev_granted <= 1'b1; end
          else if (card_ok) begin st <= WAIT_FACE; timer <= '0; end
        end
        WAIT_FACE: begin
          if (face_ok) begin
            st <= OPEN; timer <= '0; wrong <= '0; ev_granted <= 1'b1;
          end else if (face_bad) begin
            if (int'(wrong) + 1 >= MAX_WRONG) begin st <= LOCKED; timer <= '0; wrong <= '0; ev_lockout <= 1'b1; end   // 3rd wrong face
            else begin st <= IDLE; wrong <= wrong + 1'b1; ev_face_wrong <= 1'b1; end
          end else if (timer >= FACE_TIMEOUT - 1) st <= IDLE;
        end
        OPEN:   if (timer >= OPEN_TIME - 1) st <= IDLE;
        LOCKED: begin
          if (card_ok || card_bad) ev_locked_tap <= 1'b1;
          if (timer >= LOCK_TIME - 1) st <= IDLE;
        end
        EMERGENCY: st <= IDLE;                             // fire is over
        default:   st <= IDLE;
      endcase
    end
  end
endmodule

// occupancy_counter.sv - STAGE 4: two infra-red beams across the doorway. Beam A (outside) then beam B (inside)
// = one person IN; B then A = one person OUT. Counts people inside (lights on/off) and detects TAILGATING:
// a person walking in while the door was opened for somebody else (more people in than allowed entries).
`timescale 1ns/1ps
module occupancy_counter #(
  parameter logic [31:0] PASS_TIMEOUT = 32'd200_000_000   // 2 s to cross both beams
)(
  input  logic       clk, rst_n,
  input  logic       beam_a, beam_b,           // 1 = beam blocked (clean signals from the sensor guard)
  input  logic       granted,                  // 1-clock pulse: door opened for one person
  input  logic       door_open,                // level
  output logic       ev_in, ev_out, ev_tailgate,   // 1-clock pulses (ev_tailgate replaces ev_in)
  output logic [7:0] people_in,                   // people in the room now
  output logic       room_empty                // energy saver: switch lights/fans off
);
  typedef enum logic [1:0] {IDLE, A_FIRST, B_FIRST, WAIT_CLEAR} st_t;
  st_t st;
  logic [31:0] timer;
  logic a_q, b_q, door_q;
  logic [3:0] credits;                         // entries allowed by the door right now
  logic [3:0] avail;                           // credits including a permission arriving this clock
  assign avail = (granted && credits != 4'hF) ? credits + 1'b1 : credits;
  assign room_empty = (people_in == 8'd0);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st <= IDLE; timer <= '0; a_q <= 1'b0; b_q <= 1'b0; door_q <= 1'b0; credits <= '0; people_in <= '0;
      {ev_in, ev_out, ev_tailgate} <= '0;
    end else begin
      {ev_in, ev_out, ev_tailgate} <= '0;
      a_q <= beam_a; b_q <= beam_b; door_q <= door_open;
      timer <= timer + 1'b1;
      credits <= (door_q && !door_open) ? 4'd0 : avail;      // door closed: unused permissions expire
      case (st)
        IDLE: begin
          timer <= '0;
          if (beam_a && !a_q && !beam_b) st <= A_FIRST;
          else if (beam_b && !b_q && !beam_a) st <= B_FIRST;
        end
        A_FIRST: if (beam_b) begin                            // outside -> people_in
                   st <= WAIT_CLEAR;
                   if (people_in != 8'hFF) people_in <= people_in + 1'b1;
                   if (avail != 4'd0) begin credits <= avail - 1'b1; ev_in <= 1'b1; end
                   else ev_tailgate <= 1'b1;                     // nobody was allowed in: tailgating
                 end else if (timer >= PASS_TIMEOUT - 1) st <= IDLE;
        B_FIRST: if (beam_a) begin                            // people_in -> outside
                   st <= WAIT_CLEAR; ev_out <= 1'b1;
                   if (people_in != 8'd0) people_in <= people_in - 1'b1;
                 end else if (timer >= PASS_TIMEOUT - 1) st <= IDLE;
        WAIT_CLEAR: if (!beam_a && !beam_b) st <= IDLE;
        default: st <= IDLE;
      endcase
    end
  end
endmodule

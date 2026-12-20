// comfort_safety.sv - things people FEEL every day in the room:
//  * fan turns on when the room is hot AND someone is inside, off when it cools down or everyone leaves
//    (two different temperatures so the fan does not keep clicking on/off around one value)
//  * door held open too long -> "please close the door" alarm; door pushed open while locked -> FORCED alarm
//  * night: any movement in an EMPTY room -> INTRUDER alarm
//  * during a fire: when the last person has left -> EVACUATION COMPLETE
`timescale 1ns/1ps
module comfort_safety #(
  parameter logic [7:0]  FAN_ON_C   = 8'd30,               // fan on at 30 C or more
  parameter logic [7:0]  FAN_OFF_C  = 8'd28,               // fan off at 28 C or less
  parameter logic [31:0] HELD_TIME  = 32'd2_000_000_000    // 20 s door open = "please close"
)(
  input  logic       clk, rst_n,
  input  logic [7:0] temp_c,          // room temperature in C (from the temperature sensor)
  input  logic [7:0] people,          // people inside (from the occupancy counter)
  input  logic       door_cmd_open,   // the lock is told to open
  input  logic       door_contact,    // the door is physically open (magnetic door sensor)
  input  logic       night,           // night hours
  input  logic       motion,          // clean motion sensor
  input  logic       fire,
  output logic       fan_on,
  output logic       ev_forced, ev_held, ev_intruder, ev_evac_done,   // 1-clock pulses
  output logic       door_alarm,      // level: door forced or held open too long
  output logic       evac_done        // level: fire AND nobody inside
);
  logic contact_q, motion_q, evac_q, held_flag, forced_flag;
  logic [31:0] open_t;
  assign evac_done  = fire && (people == 8'd0);
  assign door_alarm = (held_flag || forced_flag) && door_contact;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      fan_on <= 1'b0; contact_q <= 1'b0; motion_q <= 1'b0; evac_q <= 1'b0; held_flag <= 1'b0; forced_flag <= 1'b0;
      open_t <= '0; {ev_forced, ev_held, ev_intruder, ev_evac_done} <= '0;
    end else begin
      {ev_forced, ev_held, ev_intruder, ev_evac_done} <= '0;
      contact_q <= door_contact; motion_q <= motion; evac_q <= evac_done;
      // fan with two temperatures (hysteresis)
      if (people == 8'd0)          fan_on <= 1'b0;
      else if (temp_c >= FAN_ON_C)  fan_on <= 1'b1;
      else if (temp_c <= FAN_OFF_C) fan_on <= 1'b0;
      // door watch
      if (door_contact && !contact_q && !door_cmd_open && !fire) begin ev_forced <= 1'b1; forced_flag <= 1'b1; end
      if (!door_contact) begin open_t <= '0; held_flag <= 1'b0; forced_flag <= 1'b0; end
      else begin
        if (open_t != 32'hFFFF_FFFF) open_t <= open_t + 1'b1;
        if (open_t == HELD_TIME - 1 && !fire) begin ev_held <= 1'b1; held_flag <= 1'b1; end
      end
      // night intruder: movement while nobody is checked in
      if (night && motion && !motion_q && people == 8'd0) ev_intruder <= 1'b1;
      // everyone out during a fire
      if (evac_done && !evac_q) ev_evac_done <= 1'b1;
    end
  end
endmodule

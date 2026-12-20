`timescale 1ns/1ps
// edgesoc_pkg.sv - shared definitions for the IoT-AI EdgeSoC.
// Packet on the ESP32 link:  0xA5 | HDR = type<<4 | prio | SEQ | LEN | payload (LEN bytes) | CRC-8 (poly 0x07, over HDR..payload)
package edgesoc_pkg;
  localparam logic [7:0] SYNC = 8'hA5;
  // packet types: ESP32 -> SoC
  localparam logic [3:0] T_SENSOR = 4'h1, T_WEIGHT = 4'h2, T_BIAS = 4'h3, T_REG_RD = 4'h4, T_REG_WR = 4'h5, T_PING = 4'h6,
                         T_HEARTBEAT = 4'h7,   // ESP32 health: counter[15:0], free heap KB, flags
                         T_AUTH = 4'hD;        // signature ticket: counter[31:0] + tag[63:0] for the NEXT protected command
  // packet types: SoC -> ESP32
  localparam logic [3:0] T_REG_DATA = 4'h8, T_ACK = 4'h9, T_RESULT = 4'hA, T_EVENT = 4'hB, T_NAK = 4'hC;
  // priorities
  localparam logic [1:0] P_BACKGROUND = 2'd0, P_NORMAL = 2'd1, P_REALTIME = 2'd2, P_EMERGENCY = 2'd3;
  // AI classes (what the Mini-TPU decides about the room)
  localparam logic [1:0] C_NORMAL = 2'd0, C_FIRE_RISK = 2'd1, C_INTRUSION = 2'd2, C_OVERCROWD = 2'd3;
  localparam int NFEAT = 8;      // features per room snapshot
  localparam int NCLASS = 4;     // classes
  localparam int NROWS = 4;      // snapshots per AI batch

  typedef struct packed {
    logic [3:0]  ptype;
    logic [1:0]  prio;
    logic [2:0]  slot;
    logic [5:0]  len;
    logic [15:0] tstamp;
    logic [7:0]  seq;
  } desc_t;

  function automatic logic [7:0] crc8_upd(input logic [7:0] crc, input logic [7:0] d);
    logic [7:0] c;
    c = crc ^ d;
    for (int i = 0; i < 8; i++) c = c[7] ? ((c << 1) ^ 8'h07) : (c << 1);
    return c;
  endfunction

  function automatic logic [5:0] expected_len(input logic [3:0] t);
    case (t)
      T_SENSOR: return 6'd8;
      T_WEIGHT: return 6'd32;
      T_BIAS:   return 6'd4;
      T_REG_RD: return 6'd1;
      T_REG_WR: return 6'd5;
      T_HEARTBEAT: return 6'd4;
      T_AUTH:   return 6'd12;
      default:  return 6'd0;    // T_PING
    endcase
  endfunction

  function automatic logic valid_type(input logic [3:0] t);
    return ((t >= T_SENSOR) && (t <= T_HEARTBEAT)) || (t == T_AUTH);
  endfunction
endpackage

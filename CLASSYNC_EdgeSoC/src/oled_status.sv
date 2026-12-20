// oled_status.sv - while the FPGA is in control (ESP32 failed), it drives the SSD1306 OLED itself over I2C and shows
// people at the door what is happening: who is in control, why, the door policy, people inside, restarts, repair need.
`timescale 1ns/1ps
module oled_status #(parameter int QDIV = 63, parameter logic [31:0] REFRESH = 32'd50_000_000) (   // refresh 0.5 s
  input  logic       clk, rst_n,
  input  logic       active,                       // FPGA owns the display (takeover)
  input  logic [3:0] cause,
  input  logic       maint, lockdown, repair,
  input  logic [3:0] retries,
  input  logic [7:0] people,
  output logic       scl_lo, sda_lo,
  input  logic       sda_in,
  output logic       frame_done,                   // pulse: a full screen was sent
  output logic       nack
);
  `include "font5x7.svh"
  localparam int NINIT = 26;
  function automatic logic [7:0] init_byte(input int i);
    case (i)
      0: return 8'h00; 1: return 8'hAE; 2: return 8'hD5; 3: return 8'h80; 4: return 8'hA8; 5: return 8'h3F; 6: return 8'hD3;
      7: return 8'h00; 8: return 8'h40; 9: return 8'h8D; 10: return 8'h14; 11: return 8'h20; 12: return 8'h00; 13: return 8'hA1;
      14: return 8'hC8; 15: return 8'hDA; 16: return 8'h12; 17: return 8'h81; 18: return 8'hCF; 19: return 8'hD9; 20: return 8'hF1;
      21: return 8'hDB; 22: return 8'h40; 23: return 8'hA4; 24: return 8'hA6; default: return 8'hAF;
    endcase
  endfunction
  function automatic logic [7:0] addr_byte(input int i);
    case (i) 0: return 8'h00; 1: return 8'h21; 2: return 8'h00; 3: return 8'h7F; 4: return 8'h22; 5: return 8'h00; default: return 8'h07; endcase
  endfunction
  function automatic logic [7:0] pick(input logic [167:0] s, input int pos); return s[167 - 8*pos -: 8]; endfunction
  function automatic logic [7:0] dig(input int v); return 8'(48 + v); endfunction
  // character at text line l (0..7), position p (0..20)
  function automatic logic [7:0] ch_at(input int l, input int p);
    logic [167:0] s;
    case (l)
      0: s = "FPGA IN CONTROL      ";
      1: s = maint ? "PLANNED UPDATE       " : "ESP32 PROBLEM:       ";
      2: case (cause) 4'd1: s = "  NO HEARTBEAT       "; 4'd2: s = "  STUCK LOOP         "; 4'd3: s = "  LINK ERROR         ";
                      4'd4: s = "  REBOOT LOOP        "; 4'd5: s = "  LOW MEMORY         "; default: s = "                     "; endcase
      4: s = lockdown ? "DOOR: LOCKDOWN       " : "DOOR: CARD ONLY      ";
      5: begin s = "PEOPLE INSIDE:       ";
               if (p == 15) return dig(int'(people) / 100); if (p == 16) return dig((int'(people) / 10) % 10); if (p == 17) return dig(int'(people) % 10); end
      6: begin s = "RESTARTS:            "; if (p == 10) return dig(int'(retries)); end
      7: s = repair ? "NEEDS REPAIR!        " : (maint ? "ESP32 UPDATING...    " : "RECOVERING...        ");
      default: s = "                     ";
    endcase
    return pick(s, p);
  endfunction

  typedef enum logic [2:0] {IDLE, T_INIT, T_ADDR, T_DATA, GAP} st_t;
  st_t st, nxt;
  logic [10:0] idx; logic inited; logic [31:0] rt; logic act_q;
  logic tx_valid, tx_last, tx_ready, busy, busy_q; logic [7:0] tx_data, fb;
  int page, col, cpos, cc; logic [39:0] g;
  always_comb begin
    page = (int'(idx) - 1) / 128; col = (int'(idx) - 1) % 128; cpos = col / 6; cc = col % 6;
    g  = (cpos < 21) ? font5x7(ch_at(page, cpos)) : 40'd0;
    fb = (cc < 5 && cpos < 21) ? g[39 - 8*cc -: 8] : 8'h00;
    case (st)
      T_INIT: begin tx_data = init_byte(int'(idx)); tx_last = (idx == 11'(NINIT - 1)); end
      T_ADDR: begin tx_data = addr_byte(int'(idx)); tx_last = (idx == 11'd6); end
      default: begin tx_data = (idx == 0) ? 8'h40 : fb; tx_last = (idx == 11'd1024); end
    endcase
    tx_valid = (st == T_INIT || st == T_ADDR || st == T_DATA) && !busy_q;
  end
  i2c_master #(.QDIV(QDIV)) u_i2c (.clk, .rst_n, .addr(7'h3C), .tx_valid(tx_valid && !busy), .tx_data, .tx_last, .tx_ready,
    .busy, .nack, .scl_lo, .sda_lo, .sda_in);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin st <= IDLE; nxt <= IDLE; idx <= '0; inited <= 1'b0; rt <= '0; act_q <= 1'b0; busy_q <= 1'b0; frame_done <= 1'b0; end
    else begin
      act_q <= active; frame_done <= 1'b0;
      if (busy) busy_q <= 1'b1;
      if (tx_ready) idx <= idx + 1'b1;                                 // byte accepted by the I2C master
      case (st)
        IDLE: begin
          rt <= rt + 1;
          if (active && (!act_q || rt >= REFRESH)) begin rt <= '0; idx <= '0; busy_q <= 1'b0; st <= inited ? T_ADDR : T_INIT; end
        end
        T_INIT, T_ADDR, T_DATA: if (busy_q && !busy) begin           // transaction finished (STOP sent)
          busy_q <= 1'b0; idx <= '0;
          if (st == T_INIT) begin inited <= 1'b1; st <= T_ADDR; end
          else if (st == T_ADDR) st <= T_DATA;
          else begin st <= IDLE; frame_done <= 1'b1; end
        end
        default: st <= IDLE;
      endcase
      if (!active) inited <= inited;                                   // keep: display stays initialised
    end
  end
endmodule

// rx_arbiter.sv - lets three links feed the one packet engine without mixing their bytes:
//   0 = ESP32 UART stream (packet ends found by reading the length byte), 1 = Ethernet, 2 = host CPU high-speed link.
// Each source has a small buffer; whole packets are forwarded in turn (round robin). A source that stops in the middle
// of a packet loses its turn after TMO clocks, so it cannot block the others.
`timescale 1ns/1ps
module rx_arbiter #(parameter logic [31:0] TMO = 32'd100_000) (
  input  logic       clk, rst_n,
  input  logic [7:0] u_data, input logic u_valid,                     // ESP32 bytes (no packet marker)
  input  logic [7:0] e_data, input logic e_valid, e_last,             // Ethernet payload
  input  logic [7:0] h_data, input logic h_valid, h_last,             // host CPU link payload
  output logic [7:0] o_data, output logic o_valid,
  output logic [2:0] overflow                                         // a buffer had to drop a byte
);
  // ---- packet ends in the ESP32 stream: 0xA5, HDR, SEQ, LEN, LEN bytes, CRC ----
  logic [6:0] need; logic midp; logic [31:0] ut; logic u_last;
  assign u_last = u_valid && ((!midp && u_data != 8'hA5) || (midp && need == 7'd1));
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin need <= '0; midp <= 1'b0; ut <= '0; end
    else begin
      ut <= u_valid ? 32'd0 : ut + 1;
      if (u_valid) begin
        if (!midp) begin if (u_data == 8'hA5) begin midp <= 1'b1; need <= 7'd127; end end      // length not known yet
        else begin
          if (need == 7'd124) need <= 7'(u_data) + 7'd1; else need <= need - 1'b1;          // 124 = after HDR, SEQ: this is LEN
          if (need == 7'd1) midp <= 1'b0;
        end
      end else if (midp && ut >= TMO) midp <= 1'b0;                                           // sender stopped: forget it
    end
  end
  // ---- three buffers ----
  logic [8:0] din [3]; logic [2:0] push, pop, full, empty; logic [8:0] dout [3]; logic [6:0] cnt [3];
  assign din[0] = {u_last, u_data}; assign din[1] = {e_last, e_data}; assign din[2] = {h_last, h_data};
  assign push = {h_valid, e_valid, u_valid};
  genvar g;
  generate for (g = 0; g < 3; g++) begin : g_f
    sync_fifo #(.W(9), .DEPTH(64)) u_f (.clk, .rst_n, .flush(1'b0), .push(push[g] && !full[g]), .din(din[g]), .pop(pop[g]),
      .dout(dout[g]), .full(full[g]), .empty(empty[g]), .count(cnt[g]));
  end endgenerate
  assign overflow = push & full;
  // ---- whole-packet round robin ----
  logic locked; logic [1:0] cur, nxt; logic [31:0] st_t;
  always_comb begin
    nxt = cur;
    for (int i = 1; i <= 3; i++) begin
      int j; j = (int'(cur) + i) % 3;
      if (!empty[j] && nxt == cur) nxt = 2'(j);
    end
    if (!empty[cur] && nxt == cur) nxt = cur;
    pop = 3'b000;
    if (locked && !empty[cur]) pop[cur] = 1'b1;
    o_valid = locked && !empty[cur];
    o_data  = dout[cur][7:0];
  end
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin locked <= 1'b0; cur <= '0; st_t <= '0; end
    else if (!locked) begin
      if (!empty[nxt]) begin locked <= 1'b1; cur <= nxt; st_t <= '0; end
    end else begin
      if (!empty[cur]) begin st_t <= '0; if (dout[cur][8]) locked <= 1'b0; end
      else begin st_t <= st_t + 1; if (st_t >= TMO) locked <= 1'b0; end
    end
  end
endmodule

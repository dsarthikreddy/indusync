// irq_ctrl.sv - interrupt controller: remembers which things happened (pending), lets the ESP32 choose
// which ones may wake it (mask), and clears them when the ESP32 writes 1 to them (write-1-to-clear).
// Sources: bit0 AI alarm, bit1 fault, bit2 room alarm, bit3 quarantine, bit4 ESP32 warning, bit5 takeover change.
`timescale 1ns/1ps
module irq_ctrl #(parameter int N = 6) (
  input  logic       clk, rst_n,
  input  logic [N-1:0] src,
  input  logic [N-1:0] mask,
  input  logic         w1c_en,
  input  logic [N-1:0] w1c,
  output logic [N-1:0] pending,
  output logic       irq
);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) pending <= '0;
    else pending <= (pending & ~(w1c_en ? w1c : '0)) | src;
  end
  assign irq = |(pending & mask);
endmodule

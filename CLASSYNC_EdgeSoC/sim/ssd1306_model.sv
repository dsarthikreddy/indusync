// ssd1306_model.sv - SIMULATION-ONLY model of the 128x64 SSD1306 OLED on I2C address 0x3C.
// Decodes START/STOP, acknowledges bytes, handles control byte 0x00 (commands) / 0x40 (pixel data),
// column (0x21) and page (0x22) windows, horizontal addressing. fb[page*128+col] = 8 vertical pixels.
`timescale 1ns/1ps
module ssd1306_model (input logic scl, input logic sda, output logic ack_lo);
  logic [7:0] fb [0:1023];
  logic [7:0] sh; int nb = 0, bitc = 0; logic in_txn = 0, addr_ok = 0, is_data = 0;
  int col = 0, page = 0, c0 = 0, c1 = 127, p0 = 0, p1 = 7, cmd_wait = 0; logic [7:0] cmd; int bytes_rx = 0;
  initial begin ack_lo = 1'b0; for (int i = 0; i < 1024; i++) fb[i] = 8'h00; end
  always @(negedge sda) if (scl) begin in_txn = 1; nb = 0; bitc = 0; end                       // START
  always @(posedge sda) if (scl) begin in_txn = 0; end                                         // STOP
  always @(posedge scl) if (in_txn) begin
    if (bitc < 8) begin sh = {sh[6:0], sda}; bitc++; end
  end
  always @(negedge scl) if (in_txn) begin
    if (bitc == 8 && !ack_lo) begin
      ack_lo = 1'b1;                                                                            // ACK during 9th clock
      if (nb == 0) addr_ok = (sh == 8'h78);
      else if (nb == 1) is_data = (sh == 8'h40);
      else if (is_data) begin
        fb[page * 128 + col] = sh; bytes_rx++;
        if (col == c1) begin col = c0; page = (page == p1) ? p0 : page + 1; end else col = col + 1;
      end else begin
        if (cmd_wait == 0) begin cmd = sh; if (sh == 8'h21 || sh == 8'h22) cmd_wait = 2; end
        else begin
          if (cmd == 8'h21) begin if (cmd_wait == 2) c0 = sh; else begin c1 = sh; col = c0; end end
          if (cmd == 8'h22) begin if (cmd_wait == 2) p0 = sh; else begin p1 = sh; page = p0; end end
          cmd_wait--;
        end
      end
      nb++;
    end else if (ack_lo) begin ack_lo = 1'b0; bitc = 0; end
  end
endmodule

// rc522_model.sv - SIMULATION-ONLY model of the RC522 card reader (SPI mode 0, register interface subset).
// Supports: FIFO data/level, CommandReg, ComIrqReg, BitFramingReg with Transceive of REQA and ANTICOLLISION.
`timescale 1ns/1ps
module rc522_model (input logic sck, mosi, cs_n, output logic miso);
  logic [7:0] regs [0:63];
  logic [7:0] fifo [0:15];
  int fl = 0;
  logic card_present = 1'b0, bad_bcc = 1'b0;
  logic [31:0] card_uid = 32'h0;
  logic [7:0] sh, outb; int bitn = 0, byten = 0; logic rdmode; logic [5:0] addr;
  initial begin miso = 1'b0; for (int i = 0; i < 64; i++) regs[i] = 8'h00; end
  task automatic do_write(input logic [5:0] a, input logic [7:0] v);
    case (a)
      6'h09: if (fl < 16) begin fifo[fl] = v; fl++; end
      6'h0A: if (v[7]) fl = 0;
      6'h04: if (!v[7]) regs[4] = regs[4] & ~v;
      6'h0D: begin
        regs[6'h0D] = v;
        if (v[7] && regs[6'h01] == 8'h0C) begin                          // StartSend while Transceive
          if (card_present && fl == 1 && fifo[0] == 8'h26) begin fifo[0] = 8'h04; fifo[1] = 8'h00; fl = 2; regs[4] = regs[4] | 8'h30; end
          else if (card_present && fl == 2 && fifo[0] == 8'h93 && fifo[1] == 8'h20) begin
            fifo[0] = card_uid[31:24]; fifo[1] = card_uid[23:16]; fifo[2] = card_uid[15:8]; fifo[3] = card_uid[7:0];
            fifo[4] = card_uid[31:24] ^ card_uid[23:16] ^ card_uid[15:8] ^ card_uid[7:0] ^ (bad_bcc ? 8'h01 : 8'h00);
            fl = 5; regs[4] = regs[4] | 8'h30;
          end else begin fl = 0; regs[4] = regs[4] | 8'h01; end           // nobody answered: timer IRQ
        end
      end
      default: regs[a] = v;
    endcase
  endtask
  function automatic logic [7:0] do_read(input logic [5:0] a);
    logic [7:0] r;
    case (a)
      6'h09: begin r = (fl > 0) ? fifo[0] : 8'h00; for (int i = 0; i < 15; i++) fifo[i] = fifo[i + 1]; if (fl > 0) fl--; end
      6'h0A: r = 8'(fl);
      default: r = regs[a];
    endcase
    return r;
  endfunction
  always @(negedge cs_n) begin bitn = 0; byten = 0; end
  always @(posedge sck) if (!cs_n) begin
    sh = {sh[6:0], mosi}; bitn++;
    if (bitn == 8) begin
      bitn = 0;
      if (byten == 0) begin rdmode = sh[7]; addr = sh[6:1]; if (rdmode) begin outb = do_read(addr); miso = outb[7]; end end
      else if (!rdmode) do_write(addr, sh);
      byten++;
    end
  end
  always @(negedge sck) if (!cs_n && byten == 1 && rdmode && bitn > 0) miso = outb[7 - bitn];
endmodule

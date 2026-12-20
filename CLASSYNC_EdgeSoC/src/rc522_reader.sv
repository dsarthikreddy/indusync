// rc522_reader.sv - reads an RFID card's 4-byte UID from an RC522 reader over SPI, entirely in hardware.
// It runs a small fixed program (micro-sequence) of RC522 register operations:
//   REQA (is a card there?)  ->  ANTICOLLISION (send me your UID)  ->  read 5 bytes  ->  check the BCC checksum.
`timescale 1ns/1ps
module rc522_reader #(parameter int SPI_DIV = 25, parameter int POLL_MAX = 200) (
  input  logic        clk, rst_n, start,
  output logic        busy,
  output logic        card_valid,              // pulse: UID read and checksum correct
  output logic        no_card,                 // pulse: nothing (or a broken read) this time
  output logic [31:0] uid,
  output logic        sck, mosi, cs_n,
  input  logic        miso
);
  // op = {type[2:0], reg[5:0], val[7:0]}   type: 0 write, 1 poll(mask), 2 expect FIFO level, 3 read FIFO(n), 4 end
  function automatic logic [16:0] op(input logic [4:0] i);
    case (i)
      5'd0:  op = {3'd0, 6'h01, 8'h00};   // CommandReg = Idle
      5'd1:  op = {3'd0, 6'h04, 8'h7F};   // clear interrupt flags
      5'd2:  op = {3'd0, 6'h0A, 8'h80};   // flush FIFO
      5'd3:  op = {3'd0, 6'h09, 8'h26};   // FIFO <- REQA
      5'd4:  op = {3'd0, 6'h0D, 8'h07};   // 7-bit frame
      5'd5:  op = {3'd0, 6'h01, 8'h0C};   // Transceive
      5'd6:  op = {3'd0, 6'h0D, 8'h87};   // StartSend
      5'd7:  op = {3'd1, 6'h04, 8'h31};   // wait: RxIRq / IdleIRq / TimerIRq
      5'd8:  op = {3'd2, 6'h0A, 8'h02};   // 2 bytes (ATQA) = a card answered
      5'd9:  op = {3'd0, 6'h01, 8'h00};
      5'd10: op = {3'd0, 6'h04, 8'h7F};
      5'd11: op = {3'd0, 6'h0A, 8'h80};
      5'd12: op = {3'd0, 6'h09, 8'h93};   // ANTICOLLISION cascade level 1
      5'd13: op = {3'd0, 6'h09, 8'h20};
      5'd14: op = {3'd0, 6'h0D, 8'h00};
      5'd15: op = {3'd0, 6'h01, 8'h0C};
      5'd16: op = {3'd0, 6'h0D, 8'h80};
      5'd17: op = {3'd1, 6'h04, 8'h31};
      5'd18: op = {3'd2, 6'h0A, 8'h05};   // UID (4) + BCC (1)
      5'd19: op = {3'd3, 6'h09, 8'h05};   // read them
      default: op = {3'd4, 6'h00, 8'h00};
    endcase
  endfunction

  typedef enum logic [3:0] {IDLE, FETCH, CS, B1, W1, B2, W2, CSUP, RESULT} st_t;
  st_t st;
  logic [4:0]  idx;
  logic [16:0] o, cur;
  assign cur = op(idx);
  logic        rd;
  logic [7:0]  rval, polls;
  logic [2:0]  nrd;
  logic [7:0]  buf_b [5];
  logic        sp_start, sp_busy, sp_done;
  logic [7:0]  sp_tx, sp_rx;
  spi_master #(.DIV(SPI_DIV)) u_spi (.clk, .rst_n, .start(sp_start), .tx(sp_tx), .rx(sp_rx), .busy(sp_busy), .done(sp_done),
                                     .sck, .mosi, .miso);
  assign busy = (st != IDLE);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st <= IDLE; idx <= '0; o <= '0; rd <= 1'b0; rval <= '0; polls <= '0; nrd <= '0; cs_n <= 1'b1;
      sp_start <= 1'b0; sp_tx <= '0; card_valid <= 1'b0; no_card <= 1'b0; uid <= '0;
      for (int i = 0; i < 5; i++) buf_b[i] <= '0;
    end else begin
      sp_start <= 1'b0; card_valid <= 1'b0; no_card <= 1'b0;
      case (st)
        IDLE:  if (start) begin idx <= '0; polls <= '0; nrd <= '0; st <= FETCH; end
        FETCH: begin
          o <= cur;
          if (cur[16:14] == 3'd4) begin                                    // end: check BCC
            if ((buf_b[0] ^ buf_b[1] ^ buf_b[2] ^ buf_b[3]) == buf_b[4]) begin
              card_valid <= 1'b1; uid <= {buf_b[0], buf_b[1], buf_b[2], buf_b[3]};
            end else no_card <= 1'b1;
            st <= IDLE;
          end else begin rd <= (cur[16:14] != 3'd0); st <= CS; end
        end
        CS:   begin cs_n <= 1'b0; st <= B1; end
        B1:   begin sp_tx <= {rd, o[13:8], 1'b0}; sp_start <= 1'b1; st <= W1; end   // address byte
        W1:   if (sp_done) st <= B2;
        B2:   begin sp_tx <= rd ? 8'h00 : o[7:0]; sp_start <= 1'b1; st <= W2; end
        W2:   if (sp_done) begin rval <= sp_rx; st <= CSUP; end
        CSUP: begin cs_n <= 1'b1; st <= RESULT; end
        RESULT: case (o[16:14])
          3'd1: if ((rval & o[7:0] & 8'h30) != 0) begin idx <= idx + 1'b1; polls <= '0; st <= FETCH; end
                else if ((rval & 8'h01) != 0 || polls == 8'(POLL_MAX)) begin no_card <= 1'b1; st <= IDLE; end
                else begin polls <= polls + 1'b1; st <= CS; end
          3'd2: if (rval == o[7:0]) begin idx <= idx + 1'b1; st <= FETCH; end
                else begin no_card <= 1'b1; st <= IDLE; end
          3'd3: begin
                  buf_b[nrd] <= rval;
                  if (nrd == 3'd4) begin idx <= idx + 1'b1; st <= FETCH; end
                  else begin nrd <= nrd + 1'b1; st <= CS; end
                end
          default: begin idx <= idx + 1'b1; st <= FETCH; end
        endcase
        default: st <= IDLE;
      endcase
    end
  end
endmodule

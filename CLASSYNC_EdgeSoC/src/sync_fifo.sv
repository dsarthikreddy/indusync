// sync_fifo.sv - generic first-in-first-out queue (used for the 4 priority queues and the result queue).
`timescale 1ns/1ps
module sync_fifo #(parameter int W = 8, parameter int DEPTH = 8) (
  input  logic                   clk, rst_n, flush,
  input  logic                   push,
  input  logic [W-1:0]           din,
  input  logic                   pop,
  output logic [W-1:0]           dout,
  output logic                   full, empty,
  output logic [$clog2(DEPTH):0] count
);
  localparam int AW = $clog2(DEPTH);
  logic [W-1:0]  mem [DEPTH];
  logic [AW-1:0] wp, rp;
  logic do_push, do_pop;
  assign full    = (count == (AW+1)'(DEPTH));
  assign empty   = (count == '0);
  assign dout    = mem[rp];
  assign do_push = push && !full;
  assign do_pop  = pop && !empty;
  always_ff @(posedge clk) if (do_push) mem[wp] <= din;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin wp <= '0; rp <= '0; count <= '0; end
    else if (flush) begin wp <= '0; rp <= '0; count <= '0; end
    else begin
      if (do_push) wp <= wp + 1'b1;
      if (do_pop)  rp <= rp + 1'b1;
      if (do_push && !do_pop) count <= count + 1'b1;
      else if (do_pop && !do_push) count <= count - 1'b1;
    end
  end
`ifndef SYNTHESIS
  always @(posedge clk) if (rst_n && push && full) $error("ASSERTION FAILED: push into a full FIFO (%m)");
`endif
endmodule

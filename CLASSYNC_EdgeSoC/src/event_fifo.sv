// event_fifo.sv - STAGE 3: keeps every event in order while the internet / cloud is down and sends them
// when it is back ("events waiting for Firebase"). If it ever gets full, it counts how many were lost.
`timescale 1ns/1ps
module event_fifo #(
  parameter int DEPTH = 16,               // power of 2
  parameter int W     = 8
)(
  input  logic         clk, rst_n,
  input  logic         wr_en,             // 1-clock pulse: new event
  input  logic [W-1:0] wr_data,
  input  logic         cloud_ok,          // level: Wi-Fi + cloud reachable
  input  logic         upload_ready,      // uploader accepted the current event
  output logic         upload_valid,      // an event is waiting AND the cloud is reachable
  output logic [W-1:0] upload_data,       // oldest waiting event
  output logic [$clog2(DEPTH):0] count,   // events waiting
  output logic [15:0]  lost               // events dropped because the buffer was full
);
  localparam int AW = $clog2(DEPTH);
  logic [W-1:0]  mem [DEPTH];
  logic [AW-1:0] wp, rp;
  logic full, empty, do_wr, do_rd;
  assign full  = (count == (AW+1)'(DEPTH));
  assign empty = (count == '0);
  assign upload_valid = !empty && cloud_ok;
  assign upload_data  = mem[rp];
  assign do_rd = upload_valid && upload_ready;
  assign do_wr = wr_en && (!full || do_rd);
  always_ff @(posedge clk) if (do_wr) mem[wp] <= wr_data;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin wp <= '0; rp <= '0; count <= '0; lost <= '0; end
    else begin
      if (do_wr) wp <= wp + 1'b1;
      if (do_rd) rp <= rp + 1'b1;
      case ({do_wr, do_rd})
        2'b10: count <= count + 1'b1;
        2'b01: count <= count - 1'b1;
        default: ;
      endcase
      if (wr_en && !do_wr && lost != 16'hFFFF) lost <= lost + 1'b1;
    end
  end
endmodule

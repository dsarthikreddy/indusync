// packet_buffer.sv - storage for incoming packet payloads: SLOTS slots of 32 bytes + a free-slot list.
`timescale 1ns/1ps
module packet_buffer #(parameter int SLOTS = 8, parameter int SLOT_BYTES = 32) (
  input  logic clk, rst_n,
  output logic                     alloc_ok,      // a free slot exists
  output logic [$clog2(SLOTS)-1:0] alloc_slot,    // lowest free slot
  input  logic                     alloc,         // take it this clock
  input  logic                     wr_en,
  input  logic [$clog2(SLOTS)-1:0] wr_slot,
  input  logic [$clog2(SLOT_BYTES)-1:0] wr_idx,
  input  logic [7:0]               wr_data,
  input  logic [$clog2(SLOTS)-1:0] rd_slot,
  input  logic [$clog2(SLOT_BYTES)-1:0] rd_idx,
  output logic [7:0]               rd_data,
  input  logic [$clog2(SLOTS)-1:0] rd2_slot,      // second read port (security gate)
  input  logic [$clog2(SLOT_BYTES)-1:0] rd2_idx,
  output logic [7:0]               rd2_data,
  input  logic                     free_c,
  input  logic [$clog2(SLOTS)-1:0] free_c_slot,
  input  logic                     free_a, free_b, // two release ports (packet engine, DMA)
  input  logic [$clog2(SLOTS)-1:0] free_a_slot, free_b_slot,
  output logic [$clog2(SLOTS):0]   used_count
);
  localparam int SW = $clog2(SLOTS), IW = $clog2(SLOT_BYTES);
  logic [7:0] mem [SLOTS * SLOT_BYTES];
  logic [SLOTS-1:0] used;
  always_comb begin
    alloc_ok = 1'b0; alloc_slot = '0;
    for (int i = SLOTS - 1; i >= 0; i--) if (!used[i]) begin alloc_ok = 1'b1; alloc_slot = SW'(i); end
    used_count = '0;
    for (int i = 0; i < SLOTS; i++) used_count = used_count + (SW+1)'(used[i]);
  end
  assign rd_data  = mem[{rd_slot, rd_idx}];
  assign rd2_data = mem[{rd2_slot, rd2_idx}];
  always_ff @(posedge clk) if (wr_en) mem[{wr_slot, wr_idx}] <= wr_data;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) used <= '0;
    else begin
      if (alloc && alloc_ok) used[alloc_slot] <= 1'b1;
      if (free_a) used[free_a_slot] <= 1'b0;
      if (free_b) used[free_b_slot] <= 1'b0;
      if (free_c) used[free_c_slot] <= 1'b0;
    end
  end
endmodule

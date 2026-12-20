// dma_engine.sv - moves payload bytes from the packet buffer to where they belong, with no processor:
//   SENSOR -> next free row of the Mini-TPU input buffer      WEIGHT -> TPU weight memory    BIAS -> TPU bias
//   REG_RD / REG_WR / PING -> command bytes for the register block
// Also spots a STUCK sensor: a snapshot that is byte-for-byte identical to the previous one.
`timescale 1ns/1ps
module dma_engine import edgesoc_pkg::*; (
  input  logic        clk, rst_n,
  input  logic        in_valid,
  input  desc_t       in_desc,
  output logic        in_ready,
  output logic [2:0]  rd_slot,
  output logic [4:0]  rd_idx,
  input  logic [7:0]  rd_data,
  output logic        free_b,
  output logic [2:0]  free_b_slot,
  // Mini-TPU side
  input  logic        tpu_busy, rows_full,
  input  logic [2:0]  rows_used,
  output logic        tpu_writing,                 // DMA is writing TPU memories: TPU must not start
  output logic        a_we, w_we, b_we,
  output logic [1:0]  a_row,
  output logic [4:0]  idx,
  output logic [7:0]  data,
  output logic        row_done, row_stuck, row_emerg,
  output logic [7:0]  row_seq,
  // command side
  output logic        cmd_valid,
  output logic [3:0]  cmd_type,
  output logic [7:0]  cmd_seq,
  output logic [39:0] cmd_bytes,
  input  logic        cmd_ready
);
  typedef enum logic [1:0] {IDLE, WAIT, COPY, FIN} st_t;
  st_t st;
  desc_t d;
  logic [5:0] cnt;
  logic [1:0] row;
  logic [7:0] prev [NFEAT];
  logic       have_prev, same;
  logic       to_tpu, needs_rsp;

  assign to_tpu    = (d.ptype == T_SENSOR) || (d.ptype == T_WEIGHT) || (d.ptype == T_BIAS);
  assign needs_rsp = (d.ptype != T_SENSOR);
  assign in_ready  = (st == IDLE);
  assign rd_slot   = d.slot;
  assign rd_idx    = cnt[4:0];
  logic blocked;
  assign blocked     = tpu_busy || (d.ptype == T_SENSOR && rows_full);
  assign tpu_writing = to_tpu && (st == COPY || st == FIN || (st == WAIT && !blocked));   // also the clock before copying
  assign a_we  = (st == COPY) && (d.ptype == T_SENSOR);
  assign w_we  = (st == COPY) && (d.ptype == T_WEIGHT);
  assign b_we  = (st == COPY) && (d.ptype == T_BIAS);
  assign a_row = row;
  assign idx   = cnt[4:0];
  assign data  = rd_data;
  assign cmd_valid = (st == FIN) && needs_rsp;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st <= IDLE; d <= '0; cnt <= '0; row <= '0; have_prev <= 1'b0; same <= 1'b0;
      free_b <= 1'b0; free_b_slot <= '0; {row_done, row_stuck, row_emerg} <= '0; row_seq <= '0;
      cmd_type <= '0; cmd_seq <= '0; cmd_bytes <= '0;
      for (int i = 0; i < NFEAT; i++) prev[i] <= '0;
    end else begin
      free_b <= 1'b0; {row_done, row_stuck, row_emerg} <= '0;
      case (st)
        IDLE: if (in_valid) begin d <= in_desc; cnt <= '0; same <= 1'b1; st <= WAIT; end
        WAIT: begin
          if (!(to_tpu && blocked)) begin                                 // wait until the TPU can take it
            row <= rows_used[1:0];
            if (d.len == 0) begin st <= FIN; free_b <= 1'b1; free_b_slot <= d.slot; cmd_type <= d.ptype; cmd_seq <= d.seq; end
            else st <= COPY;
          end
        end
        COPY: begin
          if (d.ptype == T_SENSOR) begin
            if (rd_data != prev[cnt[2:0]]) same <= 1'b0;
            prev[cnt[2:0]] <= rd_data;
          end
          if (needs_rsp && cnt < 6'd5) cmd_bytes[39 - 8*cnt[2:0] -: 8] <= rd_data;
          cnt <= cnt + 1'b1;
          if (cnt == d.len - 1'b1) begin
            st <= FIN; free_b <= 1'b1; free_b_slot <= d.slot;
            if (d.ptype == T_SENSOR) begin
              row_done <= 1'b1; row_seq <= d.seq; row_emerg <= (d.prio == P_EMERGENCY);
              row_stuck <= have_prev && same && (rd_data == prev[cnt[2:0]]);
              have_prev <= 1'b1;
            end
            cmd_type <= d.ptype; cmd_seq <= d.seq;
          end
        end
        FIN: begin
          if (!needs_rsp || cmd_ready) st <= IDLE;
        end
        default: st <= IDLE;
      endcase
    end
  end
endmodule

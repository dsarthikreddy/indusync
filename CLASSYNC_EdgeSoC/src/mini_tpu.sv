// mini_tpu.sv - the hardware AI engine. A tiny neural-network layer:
//   score[class] = sum over 8 features ( feature * weight[feature][class] ) + bias[class]
//   decision     = the class with the highest score  (0 NORMAL, 1 FIRE_RISK, 2 INTRUSION, 3 OVERCROWD)
// Batching: waits for 4 snapshots to use the whole 4x4 grid, but starts at once for an EMERGENCY snapshot
// or when BATCH_TIMEOUT expires (low delay). enable = 0 puts it to sleep (no new batches).
`timescale 1ns/1ps
module mini_tpu import edgesoc_pkg::*; #(
  parameter logic [31:0] BATCH_TIMEOUT = 32'd1_000_000
)(
  input  logic        clk, rst_n, enable,
  input  logic        hang_inject,                // test only: freezes the grid (to prove the watchdog works)
  input  logic        wd_abort,                   // watchdog recovery
  input  logic        a_we, w_we, b_we,
  input  logic [1:0]  a_row,
  input  logic [4:0]  idx,
  input  logic [7:0]  data,
  input  logic        dma_writing,
  input  logic        row_done, row_emerg,
  input  logic [7:0]  row_seq,
  output logic [2:0]  rows_used,
  output logic        rows_full, busy,
  output logic        res_valid,
  output logic [7:0]  res_seq,
  output logic [1:0]  res_class,
  output logic signed [31:0] res_score,
  output logic        batch_done
);
  logic [NROWS*NFEAT*8-1:0]   a_flat;
  logic [NFEAT*NCLASS*8-1:0]  w_flat;
  logic [NCLASS*8-1:0]        bias_flat;
  logic [NROWS*NCLASS*32-1:0] c_flat;
  logic [7:0]  seqs [NROWS];
  logic        emerg_pending, core_start, core_busy, core_done;
  logic [31:0] bt;
  logic [2:0]  m_used, er;
  typedef enum logic [1:0] {T_IDLE, T_RUN, T_EMIT} tst_t;
  tst_t ts;

  assign rows_full = (rows_used == 3'(NROWS));
  assign busy      = (ts != T_IDLE);

  // memories written by the DMA
  always_ff @(posedge clk) begin
    if (a_we) a_flat[((int'(a_row) * NFEAT) + int'(idx[2:0])) * 8 +: 8] <= data;
    if (w_we) w_flat[int'(idx) * 8 +: 8] <= data;                       // weight[k][c] = byte k*4+c
    if (b_we) bias_flat[int'(idx[1:0]) * 8 +: 8] <= data;
  end

  systolic_array #(.M(NROWS), .N(NCLASS), .K(NFEAT)) u_array (
    .clk, .rst_n, .start(core_start), .hold(hang_inject), .abort(wd_abort),
    .a_flat, .b_flat(w_flat), .c_flat, .busy(core_busy), .done(core_done));

  // bias + decision for the row being sent out
  logic signed [31:0] score [NCLASS];
  logic [1:0] best;
  always_comb begin
    for (int c = 0; c < NCLASS; c++)
      score[c] = $signed(c_flat[((int'(er) * NCLASS) + c) * 32 +: 32]) + 32'($signed(bias_flat[c * 8 +: 8]));
    best = 2'd0;
    for (int c = 1; c < NCLASS; c++) if (score[c] > score[best]) best = 2'(c);
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rows_used <= '0; emerg_pending <= 1'b0; bt <= '0; m_used <= '0; er <= '0; ts <= T_IDLE; core_start <= 1'b0;
      res_valid <= 1'b0; res_seq <= '0; res_class <= '0; res_score <= '0; batch_done <= 1'b0;
      for (int i = 0; i < NROWS; i++) seqs[i] <= '0;
    end else begin
      core_start <= 1'b0; res_valid <= 1'b0; batch_done <= 1'b0;
      if (row_done) begin
        seqs[rows_used[1:0]] <= row_seq;
        rows_used <= rows_used + 1'b1;
        if (row_emerg) emerg_pending <= 1'b1;
      end
      if (rows_used != 0 && ts == T_IDLE) bt <= bt + 1'b1; else if (ts == T_IDLE) bt <= '0;
      case (ts)
        T_IDLE: if (enable && rows_used != 0 && !dma_writing && !row_done &&
                    (rows_full || emerg_pending || bt >= BATCH_TIMEOUT - 1)) begin
                  m_used <= rows_used; core_start <= 1'b1; ts <= T_RUN;
                end
        T_RUN: begin
          if (wd_abort) begin ts <= T_IDLE; rows_used <= '0; emerg_pending <= 1'b0; end   // drop the stuck batch
          else if (core_done) begin er <= '0; ts <= T_EMIT; end
        end
        T_EMIT: begin
          res_valid <= 1'b1; res_seq <= seqs[er[1:0]]; res_class <= best; res_score <= score[best];
          if (er == m_used - 1'b1) begin
            ts <= T_IDLE; rows_used <= '0; emerg_pending <= 1'b0; batch_done <= 1'b1;
          end
          er <= er + 1'b1;
        end
        default: ts <= T_IDLE;
      endcase
    end
  end
endmodule

// systolic_array.sv - M x N grid of PEs computing C = A (M x K) * B (K x N), int8 in, int32 out.
// Row i of A enters from the left delayed by i clocks, column j of B enters from the top delayed by j clocks,
// so A[i][k] and B[k][j] meet in PE(i,j) at clock i+j+k. Total M+N+K-2 clocks (14 for 4x4x8).
`timescale 1ns/1ps
module systolic_array #(parameter int M = 4, parameter int N = 4, parameter int K = 8) (
  input  logic              clk, rst_n,
  input  logic              start,
  input  logic              hold,                 // freeze (power saving / fault injection)
  input  logic              abort,                // watchdog recovery
  input  logic [M*K*8-1:0]  a_flat,               // A[i][k] at bits ((i*K+k)*8) +: 8
  input  logic [K*N*8-1:0]  b_flat,               // B[k][j] at bits ((k*N+j)*8) +: 8
  output logic [M*N*32-1:0] c_flat,               // C[i][j] at bits ((i*N+j)*32) +: 32
  output logic              busy, done
);
  localparam int STEPS = M + N + K - 2;
  logic [7:0] t;
  logic       clear, en;
  logic signed [7:0]  a_sig [M][N+1];
  logic signed [7:0]  b_sig [M+1][N];
  logic signed [31:0] acc   [M][N];

  assign en = busy && !hold;
  // skewed feeding at the edges: row i starts i clocks later, column j starts j clocks later
  genvar gi, gj;
  generate for (gi = 0; gi < M; gi++) begin : g_aedge
    assign a_sig[gi][0] = (int'(t) >= gi && int'(t) - gi < K) ? a_flat[((gi * K) + (int'(t) - gi)) * 8 +: 8] : 8'sd0;
  end endgenerate
  generate for (gj = 0; gj < N; gj++) begin : g_bedge
    assign b_sig[0][gj] = (int'(t) >= gj && int'(t) - gj < K) ? b_flat[(((int'(t) - gj) * N) + gj) * 8 +: 8] : 8'sd0;
  end endgenerate
  generate for (gi = 0; gi < M; gi++) begin : g_row
    for (gj = 0; gj < N; gj++) begin : g_col
      (* use_dsp = "yes" *)
      pe u_pe (.clk, .rst_n, .clear(clear), .en(en), .a_in(a_sig[gi][gj]), .b_in(b_sig[gi][gj]),
               .a_out(a_sig[gi][gj+1]), .b_out(b_sig[gi+1][gj]), .acc(acc[gi][gj]));
      assign c_flat[(gi * N + gj) * 32 +: 32] = acc[gi][gj];
    end
  end endgenerate

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin t <= '0; busy <= 1'b0; done <= 1'b0; clear <= 1'b0; end
    else begin
      done <= 1'b0; clear <= 1'b0;
      if (abort) begin busy <= 1'b0; t <= '0; clear <= 1'b1; end
      else if (start && !busy) begin busy <= 1'b1; t <= '0; clear <= 1'b1; end
      else if (busy && !clear && !hold) begin
        t <= t + 1'b1;
        if (int'(t) == STEPS - 1) begin busy <= 1'b0; done <= 1'b1; end
      end
    end
  end
endmodule

// priority_scheduler.sv - 4 sensor queues (EMERGENCY, REALTIME, NORMAL, BACKGROUND) + 1 CONTROL lane for commands
// (register reads/writes, ping, weight/bias loads), so data traffic can never block a command.
// Emergency always goes first. Among the others, a queue that has been skipped AGE_LIMIT times gets a turn
// (starvation prevention). It also measures the worst waiting time (latency) of every priority.
`timescale 1ns/1ps
module priority_scheduler import edgesoc_pkg::*; #(
  parameter int QDEPTH = 8,
  parameter int AGE_LIMIT = 4
)(
  input  logic        clk, rst_n, clear_stats,
  input  logic        enq_valid,
  input  desc_t       enq_desc,
  output logic [4:0]  q_full,                     // [4] = control lane
  output logic        out_valid,
  output desc_t       out_desc,
  input  logic        out_ready,
  input  logic        sensor_block,               // AI engine cannot take a snapshot now
  input  logic        tpu_block,                  // AI engine busy: no weight/bias changes
  output logic [63:0] max_lat_flat,               // 4 x 16-bit worst latency in clocks: [15:0]=background ... [63:48]=emergency
  output logic [15:0] queued_total
);
  localparam int DW = $bits(desc_t);
  logic [15:0] now;
  logic [4:0]  empty, push, pop;
  desc_t       dout [5];
  logic [$clog2(QDEPTH):0] cnt [5];
  logic [7:0]  age [3];
  logic [15:0] max_lat [4];
  desc_t       stamped;
  logic [3:0]  ptype_q [5];
  logic        is_ctrl;
  assign is_ctrl = (enq_desc.ptype != T_SENSOR);

  always_comb begin stamped = enq_desc; stamped.tstamp = now; end
  genvar q;
  generate for (q = 0; q < 5; q++) begin : g_q
    logic [DW-1:0] d;
    if (q < 4) begin : g_sensor
      assign push[q] = enq_valid && !is_ctrl && (enq_desc.prio == 2'(q));
    end else begin : g_ctrl
      assign push[q] = enq_valid && is_ctrl;
    end
    sync_fifo #(.W(DW), .DEPTH(QDEPTH)) u_fifo (.clk, .rst_n, .flush(1'b0), .push(push[q]), .din(stamped),
      .pop(pop[q]), .dout(d), .full(q_full[q]), .empty(empty[q]), .count(cnt[q]));
    assign dout[q] = desc_t'(d);
    assign ptype_q[q] = d[DW-1 -: 4];                // packet type of this queue's head
  end endgenerate

  logic [2:0] sel;
  logic [4:0] elig;                                  // queue head that can actually be served now
  always_comb begin
    for (int qi = 0; qi < 5; qi++)
      elig[qi] = !empty[qi] && !((ptype_q[qi] == T_SENSOR && sensor_block) ||
                                 ((ptype_q[qi] == T_WEIGHT || ptype_q[qi] == T_BIAS) && tpu_block));
    if (elig[3])                                    sel = 3'd3;    // emergency: always first
    else if (elig[4])                               sel = 3'd4;    // then commands (control lane)
    else if (elig[2] && int'(age[2]) >= AGE_LIMIT)  sel = 3'd2;
    else if (elig[1] && int'(age[1]) >= AGE_LIMIT)  sel = 3'd1;
    else if (elig[0] && int'(age[0]) >= AGE_LIMIT)  sel = 3'd0;    // waited too long: its turn now
    else if (elig[2])                               sel = 3'd2;
    else if (elig[1])                               sel = 3'd1;
    else                                            sel = 3'd0;
    out_valid = |elig;
    out_desc  = dout[sel];
    pop       = (out_valid && out_ready) ? (5'b00001 << sel) : 5'b00000;
    queued_total = 16'(cnt[0]) + 16'(cnt[1]) + 16'(cnt[2]) + 16'(cnt[3]) + 16'(cnt[4]);
    max_lat_flat = {max_lat[3], max_lat[2], max_lat[1], max_lat[0]};
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      now <= '0;
      for (int i = 0; i < 3; i++) age[i] <= '0;
      for (int i = 0; i < 4; i++) max_lat[i] <= '0;
    end else begin
      now <= now + 1'b1;
      if (clear_stats) for (int i = 0; i < 4; i++) max_lat[i] <= '0;
      if (out_valid && out_ready) begin
        for (int i = 0; i < 3; i++) begin
          if (3'(i) == sel) age[i] <= '0;
          else if (elig[i] && age[i] != 8'hFF) age[i] <= age[i] + 1'b1;
        end
        if (!clear_stats && sel < 3'd4 && (now - out_desc.tstamp) > max_lat[sel[1:0]]) max_lat[sel[1:0]] <= now - out_desc.tstamp;
      end
    end
  end
endmodule

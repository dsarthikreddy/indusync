// tb_can.sv - 3 room nodes on one wired-AND CAN bus: delivery, arbitration, corruption -> no ACK -> retry, lone node.
`timescale 1ns/1ps
module tb_can;
  logic clk = 0, rst_n = 0; always #5 clk = ~clk;
  localparam int BT = 40;
  logic [2:0] tx, req = 0, busy, done, fail, rv, rerr; logic [10:0] id [3]; logic [3:0] dlc [3]; logic [63:0] dat [3];
  logic [10:0] rid [3]; logic [3:0] rdlc [3]; logic [63:0] rdat [3];
  logic flip = 0, cut = 0; logic bus;
  assign bus = cut ? tx[0] : ((&tx) ^ flip);                       // wired-AND (+ test corruption / unplugged node)
  genvar g;
  generate for (g = 0; g < 3; g++) begin : n
    can_node #(.BIT_T(BT)) u (.clk, .rst_n, .can_rx(cut && g != 0 ? 1'b1 : bus), .can_tx(tx[g]), .tx_req(req[g]), .tx_id(id[g]),
      .tx_dlc(dlc[g]), .tx_data(dat[g]), .tx_busy(busy[g]), .tx_done(done[g]), .tx_fail(fail[g]), .rx_valid(rv[g]),
      .rx_id(rid[g]), .rx_dlc(rdlc[g]), .rx_data(rdat[g]), .rx_err(rerr[g]));
  end endgenerate
  int got [3]; logic [10:0] order [0:15]; int nord = 0; int errs = 0; int fails = 0;
  logic [10:0] last_id [3]; logic [63:0] last_dat [3];
  always @(posedge clk) for (int i = 0; i < 3; i++) begin
    if (rv[i]) begin got[i]++; last_id[i] = rid[i]; last_dat[i] = rdat[i]; if (i == 0) begin order[nord] = rid[i]; nord++; end end
    if (rerr[i]) errs++; if (fail[i]) fails++;
  end
  int pass_cnt = 0, fail_cnt = 0;
  task automatic check(input logic ok, input string what);
    if (ok) begin pass_cnt++; $display("PASS  %s", what); end else begin fail_cnt++; $display("FAIL  %s   (t=%0t)", what, $time); end
  endtask
  task automatic send(input int node, input logic [10:0] i, input logic [3:0] d, input logic [63:0] v);
    id[node] = i; dlc[node] = d; dat[node] = v; @(negedge clk); req[node] = 1; @(negedge clk); req[node] = 0;
  endtask
  task automatic idle_wait(); for (int w = 0; w < 400000 && (|busy); w++) @(posedge clk); repeat (20 * BT) @(posedge clk); endtask
  initial begin
    for (int i = 0; i < 3; i++) got[i] = 0;
    $display("=========== CAN building bus - self-checking testbench ===========");
    repeat (5) @(posedge clk); rst_n = 1; repeat (15 * BT) @(posedge clk);
    send(0, 11'h010, 4'd2, 64'h0105_0000_0000_0000);               // room 1: FIRE (code 5)
    idle_wait();
    check(got[1] == 1 && got[2] == 1 && got[0] == 0, "room 1 FIRE message received by rooms 2 and 3 (not echoed to itself)");
    check(last_id[1] == 11'h010 && last_dat[1][63:48] == 16'h0105 && last_dat[2][63:48] == 16'h0105, "ID 0x010 and data 01 05 arrive intact (CRC-15 checked)");
    send(1, 11'h200, 4'd8, 64'h1122_3344_5566_7788); send(2, 11'h010, 4'd1, 64'h0300_0000_0000_0000);  // same moment
    idle_wait();
    check(nord == 2 && order[0] == 11'h010 && order[1] == 11'h200, "two rooms talk at once: lower ID 0x010 (emergency) delivered FIRST, 0x200 retried and delivered after");
    check(last_dat[0] == 64'h1122_3344_5566_7788, "full 8-byte frame delivered correctly after losing arbitration");
    fork begin
      send(0, 11'h123, 4'd4, 64'hDEAD_BEEF_0000_0000);
    end begin
      repeat (BT * 30) @(posedge clk); @(negedge clk); flip = 1; repeat (BT) @(posedge clk); flip = 0;   // corrupt one data bit
    end join
    idle_wait();
    check(errs >= 1, "corrupted bit detected by receivers (CRC/stuff error), frame not acknowledged");
    check(last_id[1] == 11'h123 && last_dat[1][63:32] == 32'hDEADBEEF, "sender retried automatically -> correct frame delivered");
    cut = 1; send(0, 11'h050, 4'd1, 64'hAA00_0000_0000_0000);
    for (int w = 0; w < 600000 && busy[0]; w++) @(posedge clk);
    repeat (5) @(posedge clk);
    check(fails == 1, "node alone on the bus (no ACK) -> retries, then reports FAIL (wiring fault detected)");
    $display("------------------------------------------------------------------------");
    if (fail_cnt == 0) $display("ALL %0d TESTS PASSED", pass_cnt); else $display("%0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
    $finish;
  end
  initial begin #60_000_000; $display("TIMEOUT"); $finish; end
endmodule

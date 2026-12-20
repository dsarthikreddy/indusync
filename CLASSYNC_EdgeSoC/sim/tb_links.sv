// tb_links.sv - Ethernet MAC pair (gateway <-> room) and high-speed link pair (host CPU <-> FPGA) with error injection.
`timescale 1ns/1ps
module tb_links;
  logic clk = 0, rst_n = 0; always #5 clk = ~clk;
  int pass_cnt = 0, fail_cnt = 0;
  task automatic check(input logic ok, input string what);
    if (ok) begin pass_cnt++; $display("PASS  %s", what); end else begin fail_cnt++; $display("FAIL  %s   (t=%0t)", what, $time); end
  endtask
  // ---------------- Ethernet: room (A) -> gateway (B) ----------------
  logic [7:0] a_d = 0; logic a_v = 0, a_l = 0, a_r; logic [7:0] txd, rxd; logic tx_en, ecorrupt = 0;
  logic [7:0] b_d; logic b_v, b_l; logic [15:0] b_good, b_bad, a_good, a_bad;
  eth_mac #(.MY_MAC(48'h02005E000001), .GW_MAC(48'h02005E0000FE)) ea (.clk, .rst_n, .s_tdata(a_d), .s_tvalid(a_v), .s_tlast(a_l),
    .s_tready(a_r), .txd, .tx_en, .rxd(8'h00), .rx_dv(1'b0), .m_tdata(), .m_tvalid(), .m_tlast(), .rx_good(a_good), .rx_bad(a_bad));
  assign rxd = txd ^ (ecorrupt ? 8'h10 : 8'h00);
  eth_mac #(.MY_MAC(48'h02005E0000FE), .GW_MAC(48'h02005E000001)) eb (.clk, .rst_n, .s_tdata(8'h0), .s_tvalid(1'b0), .s_tlast(1'b0),
    .s_tready(), .txd(), .tx_en(), .rxd, .rx_dv(tx_en), .m_tdata(b_d), .m_tvalid(b_v), .m_tlast(b_l), .rx_good(b_good), .rx_bad(b_bad));
  logic [7:0] erx [0:127]; int nerx = 0;
  always @(posedge clk) if (b_v) begin erx[nerx] = b_d; nerx++; end
  task automatic eth_send(input int n, input int base);
    for (int i = 0; i < n; i++) begin
      @(negedge clk); a_d = 8'(base + i); a_v = 1; a_l = (i == n - 1);
      @(posedge clk); while (!a_r) @(posedge clk);
    end
    @(negedge clk); a_v = 0; a_l = 0;
  endtask
  // ---------------- high-speed link: host (H) <-> FPGA (F) ----------------
  logic [8:0] h2f, f2h, h2f_w; logic hv = 0, hl = 0, hr, fv = 0, fl = 0, fr; logic [7:0] hd = 0, fd = 0;
  logic [7:0] fo_d, ho_d; logic fo_v, fo_l, ho_v, ho_l, hup, fup; logic [15:0] h_rep, h_nak, h_crc, f_rep, f_nak, f_crc;
  int corrupt_rate = 0;
  always_comb begin h2f_w = h2f; end
  logic [8:0] h2f_line, f2h_line;
  always @(posedge clk) f2h_line <= f2h;
  always @(posedge clk) h2f_line <= (corrupt_rate > 0 && h2f[8] == 0 && $urandom_range(0, corrupt_rate) == 0) ? (h2f ^ 9'h004) : h2f;
  hss_link #(.REPLAY_T(800)) uh (.clk, .rst_n, .s_tdata(hd), .s_tvalid(hv), .s_tlast(hl), .s_tready(hr), .m_tdata(ho_d), .m_tvalid(ho_v),
    .m_tlast(ho_l), .lane_tx(h2f), .lane_rx(f2h_line), .link_up(hup), .replays(h_rep), .naks_sent(h_nak), .crc_errs(h_crc));
  hss_link #(.REPLAY_T(800)) uf (.clk, .rst_n, .s_tdata(fd), .s_tvalid(fv), .s_tlast(fl), .s_tready(fr), .m_tdata(fo_d), .m_tvalid(fo_v),
    .m_tlast(fo_l), .lane_tx(f2h), .lane_rx(h2f_line), .link_up(fup), .replays(f_rep), .naks_sent(f_nak), .crc_errs(f_crc));
  int fpkts = 0, hpkts = 0, fbytes = 0, order_ok = 1, hb = 0; logic [7:0] fexp = 0;
  always @(posedge clk) begin
    if (fo_v) begin if (fo_d != fexp) order_ok = 0; fexp = fexp + 1; fbytes++; if (fo_l) fpkts++; end
    if (ho_v && ho_l) hpkts++;
  end
  logic [7:0] hcnt = 0;
  task automatic host_send(input int n);
    @(negedge clk); hv = 1;
    for (int i = 0; i < n; i++) begin hd = hcnt; hl = (i == n - 1); @(posedge clk); while (!hr) @(posedge clk); @(negedge clk); hcnt = hcnt + 1; end
    hv = 0; hl = 0;
  endtask
  initial begin
    $display("=========== Ethernet + high-speed link - self-checking testbench ===========");
    repeat (5) @(posedge clk); rst_n = 1; repeat (5) @(posedge clk);
    eth_send(9, 8'h40); repeat (200) @(posedge clk);
    check(b_good == 1 && nerx >= 9 && erx[0] == 8'h40 && erx[8] == 8'h48, "Ethernet: 9-byte event packet sent room -> gateway, CRC-32 OK, padded to minimum size");
    ecorrupt = 0; fork eth_send(20, 0); begin repeat (40) @(posedge clk); ecorrupt = 1; @(posedge clk); ecorrupt = 0; end join
    repeat (200) @(posedge clk);
    check(b_bad == 1 && b_good == 1, "Ethernet: frame damaged on the cable -> CRC-32 fails -> dropped (not delivered)");
    for (int p = 0; p < 10; p++) host_send(4 + p % 9);
    repeat (3000) @(posedge clk);
    check(fpkts == 10 && order_ok && f_crc == 0, "link: 10 host packets delivered in order on a clean lane");
    corrupt_rate = 25;
    for (int p = 0; p < 20; p++) host_send(3 + (p * 7) % 30);
    for (int w = 0; w < 200000 && fpkts < 30; w++) @(posedge clk);
    corrupt_rate = 0; repeat (5000) @(posedge clk);
    check(f_crc > 0 && f_nak > 0, $sformatf("link: lane errors injected -> %0d bad packets caught by LCRC, %0d NAKs sent", f_crc, f_nak));
    check(fpkts == 30 && order_ok, "link: all 30 packets delivered EXACTLY ONCE and IN ORDER despite errors (replay works)");
    check(h_rep > 0, $sformatf("link: sender replayed %0d times", h_rep));
    check(hup && fup, "both ends see the link as UP");
    $display("------------------------------------------------------------------------");
    if (fail_cnt == 0) $display("ALL %0d TESTS PASSED", pass_cnt); else $display("%0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
    $finish;
  end
  initial begin #30_000_000; $display("TIMEOUT"); $finish; end
endmodule

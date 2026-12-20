// tb_cpu_cluster.sv - Stage 3 tests: (1) RISC-V core instruction self-test vs the Python reference simulator,
// (2) illegal-instruction detection, (3) 2-core cluster: hash-chained event diary vs an independent SHA-256 model,
// (4) worker core hangs -> isolated -> manager core migrates the work, diary stays correct.
`timescale 1ns/1ps
module tb_cpu_cluster;
  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;
  `include "sha256_ref.svh"
  int pass_cnt = 0, fail_cnt = 0;
  task automatic check(input logic ok, input string what);
    if (ok) begin pass_cnt++; $display("PASS  %s", what); end else begin fail_cnt++; $display("FAIL  %s   (t=%0t)", what, $time); end
  endtask

  // ---------- (1)+(2) single core with a slow memory (random wait states) ----------
  logic dreq, dwe, dready = 0, ill; logic [31:0] daddr, dwdata, drdata, pc;
  logic [31:0] tram [0:255];
  rv32_core #(.ROMFILE("selftest.mem")) u_test (.clk, .rst_n, .hold(1'b0), .irq(1'b0), .dreq, .dwe, .daddr, .dwdata, .drdata,
    .dready, .illegal(ill), .pc);
  assign drdata = tram[daddr[9:2]];
  always @(posedge clk) begin
    dready <= dreq && !dready && ($urandom_range(0, 2) == 0);         // 0-2+ wait states
    if (dreq && dready && dwe) tram[daddr[9:2]] <= dwdata;
  end
  logic ill2; logic [31:0] pc2;
  rv32_core #(.ROMFILE("illegal.mem")) u_bad (.clk, .rst_n, .hold(1'b0), .irq(1'b0), .dreq(), .dwe(), .daddr(), .dwdata(),
    .drdata(32'd0), .dready(1'b0), .illegal(ill2), .pc(pc2));

  // ---------- (3)+(4) the cluster ----------
  logic evt_valid = 0; logic [7:0] evt_code = 0; logic [1:0] hang = 0;
  logic [31:0] seal, seal_count; logic [1:0] alive, illegal; logic cfault; int faults = 0;
  cpu_cluster #(.ROM0("core0.mem"), .ROM1("core1.mem"), .CORE_WD(3000)) dut (.clk, .rst_n, .evt_valid, .evt_code,
    .soc_status(32'h0), .hang_inject(hang), .seal, .seal_count, .core_alive(alive), .core_illegal(illegal), .cluster_fault(cfault));
  always @(posedge clk) if (cfault) faults++;
  int worker_jobs = 0; logic c1irq_q = 0;
  always @(posedge clk) begin c1irq_q <= dut.u_c1.in_irq; if (dut.u_c1.in_irq && !c1irq_q) worker_jobs++; end

  // reference diary
  logic [255:0] chain = 256'd0; logic [7:0] evs [0:63]; int nev = 0;
  task automatic ref_block(input int first);
    for (int i = 0; i < 32; i++) mb[i] = chain[255 - 8*i -: 8];
    for (int e = 0; e < 8; e++) begin mb[32 + 4*e] = 0; mb[33 + 4*e] = 0; mb[34 + 4*e] = 0; mb[35 + 4*e] = evs[first + e]; end
    ml = 64; sha_ref(); chain = dig;
  endtask
  task automatic send_events(input int n);
    for (int i = 0; i < n; i++) begin
      @(negedge clk); evt_code = 8'($urandom_range(1, 16)); evs[nev] = evt_code; nev++; evt_valid = 1'b1;
      @(negedge clk); evt_valid = 1'b0; repeat (20) @(posedge clk);
    end
  endtask
  task automatic wait_count(input int n, input int limit);
    for (int w = 0; w < limit && seal_count < n; w++) @(posedge clk);
  endtask

  initial begin
    logic [31:0] exp [0:23]; int ok;
    $readmemh("selftest_expected.mem", exp);
    $display("=========== Stage 3: RISC-V cores + cluster - self-checking testbench ===========");
    repeat (5) @(posedge clk); rst_n = 1'b1;
    for (int w = 0; w < 20000 && !(u_test.ins == 32'h0000006f && u_test.pc > 32'd200); w++) @(posedge clk);
    ok = 1; for (int i = 0; i < 24; i++) if (tram[128 + i] !== exp[i]) begin ok = 0; $display("      word %0d: got %h expected %h", i, tram[128 + i], exp[i]); end
    check(ok, "core instruction self-test: all 24 results equal the Python reference simulator (with random memory wait states)");
    check(!ill, "self-test used only supported instructions");
    check(ill2 && pc2 == 32'd8, "unsupported instruction (ECALL) detected -> core stops and reports ILLEGAL");

    send_events(16);
    wait_count(2, 20000);
    ref_block(0); ref_block(8);
    check(seal_count == 2, "16 room events -> 2 diary blocks sealed");
    check(seal == chain[255:224], $sformatf("seal %h equals the independent SHA-256 hash-chain reference", seal));
    check(worker_jobs == 2, "both jobs were done by the WORKER core (mailbox interrupt -> accelerator -> reply)");
    check(dut.u_c0.illegal == 0 && dut.u_c1.illegal == 0 && alive == 2'b11, "both cores healthy");

    hang = 2'b10;                                                     // worker core freezes
    repeat (4000) @(posedge clk);
    check(alive == 2'b01 && faults >= 1, "worker core stopped its heartbeat -> ISOLATED, fault reported");
    send_events(8);
    wait_count(3, 30000); ref_block(16);
    check(seal_count == 3 && seal == chain[255:224], "manager core MIGRATED the job to itself: 3rd block sealed correctly");
    check(worker_jobs == 2, "the frozen worker did no further work");
    send_events(8); wait_count(4, 30000); ref_block(24);
    check(seal_count == 4 && seal == chain[255:224], "diary keeps working on one core");
    $display("------------------------------------------------------------------------");
    if (fail_cnt == 0) $display("ALL %0d TESTS PASSED", pass_cnt); else $display("%0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
    $finish;
  end
  initial begin #5_000_000; $display("TIMEOUT"); $finish; end
endmodule

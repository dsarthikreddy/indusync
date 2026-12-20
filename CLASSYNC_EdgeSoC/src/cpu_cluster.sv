// cpu_cluster.sv - 2-core RISC-V cluster. Job: keep a TAMPER-EVIDENT DIARY of room events.
//   Every 8 events: digest = SHA-256(previous digest | 8 events)  (a hash chain: change any old event -> every later
//   digest changes). Core 0 = manager (collects events, publishes the seal), core 1 = worker (runs hashing jobs).
//   CPU -> FPGA accelerator -> CPU: the SHA-256 work is done by a hardware accelerator that reads shared RAM itself.
// Shared resources: 256-word RAM, spinlock, 2 mailboxes with inter-core interrupts, timer, event FIFO.
// Health: each core writes a heartbeat; a silent core is ISOLATED (held), its lock released, and core 0 does its jobs.
// Memory map: 0x0000-0x03FF RAM | 0x1000 MMIO: 00 CORE_ID 04 SPINLOCK 08 MBOX0 0C MBOX1 10 MBOX_STATUS 14 IRQ_EN
//   18 TIMER 1C HEARTBEAT 20 CORE_ALIVE 24 ACC_SRC 28 ACC_CTRL(w:start r:{busy,done}) 30 EVT_POP 34 SOC_STATUS
//   38 SEAL 3C SEAL_COUNT 40-5C DIGEST[0..7]
`timescale 1ns/1ps
module cpu_cluster #(
  parameter              ROM0 = "core0.mem",
  parameter              ROM1 = "core1.mem",
  parameter logic [31:0] CORE_WD = 32'd1_000_000            // 10 ms without a heartbeat -> core isolated
)(
  input  logic        clk, rst_n,
  input  logic        evt_valid,                            // room events from the SoC
  input  logic [7:0]  evt_code,
  input  logic [31:0] soc_status,
  input  logic [1:0]  hang_inject,                          // test only: freeze a core
  output logic [31:0] seal, seal_count,
  output logic [1:0]  core_alive,
  output logic [1:0]  core_illegal,
  output logic        cluster_fault                         // pulse: a core was isolated or hit an illegal instruction
);
  // ---------------- cores ----------------
  logic [1:0]  dreq, dwe, dready, irq, isolated;
  logic [31:0] daddr [2], dwdata [2], drdata, pcv [2];
  logic [1:0]  irq_en, mbox_full;
  rv32_core #(.ROMFILE(ROM0)) u_c0 (.clk, .rst_n, .hold(hang_inject[0] || isolated[0]), .irq(irq[0]), .dreq(dreq[0]), .dwe(dwe[0]),
    .daddr(daddr[0]), .dwdata(dwdata[0]), .drdata, .dready(dready[0]), .illegal(core_illegal[0]), .pc(pcv[0]));
  rv32_core #(.ROMFILE(ROM1)) u_c1 (.clk, .rst_n, .hold(hang_inject[1] || isolated[1]), .irq(irq[1]), .dreq(dreq[1]), .dwe(dwe[1]),
    .daddr(daddr[1]), .dwdata(dwdata[1]), .drdata, .dready(dready[1]), .illegal(core_illegal[1]), .pc(pcv[1]));
  assign irq = mbox_full & irq_en;                          // inter-core interrupt = "you have mail"

  // ---------------- round-robin bus arbiter ----------------
  logic gnt, last, go;
  logic [31:0] ad, wd; logic we;
  logic [1:0] rq;
  assign rq = dreq & ~isolated;                             // an isolated core is cut off from the bus
  always_comb begin
    if (rq[0] && rq[1]) gnt = ~last; else gnt = rq[1];
    go = |rq;
    ad = daddr[gnt]; wd = dwdata[gnt]; we = dwe[gnt];
    dready = go ? (2'b01 << gnt) : 2'b00;
  end
  always_ff @(posedge clk or negedge rst_n) if (!rst_n) last <= 1'b0; else if (go) last <= gnt;

  // ---------------- shared RAM (port A: cores, port B: accelerator) ----------------
  logic [31:0] ram [256];
  logic [7:0]  acc_ra; logic [31:0] acc_rd;
  logic        is_mmio;
  assign is_mmio = ad[12];
  assign acc_rd  = ram[acc_ra];
  initial for (int i = 0; i < 256; i++) ram[i] = 32'd0;
  always_ff @(posedge clk) if (go && we && !is_mmio) ram[ad[9:2]] <= wd;

  // ---------------- SHA-256 accelerator (64-byte message = 2 compressions) ----------------
  localparam logic [255:0] IV = 256'h6a09e667bb67ae853c6ef372a54ff53a510e527f9b05688c1f83d9ab5be0cd19;
  typedef enum logic [2:0] {A_IDLE, A_LOAD, A_H1, A_W1, A_H2, A_W2} ast_t;
  ast_t ast;
  logic [511:0] blk; logic [255:0] hcur, h_out; logic [4:0] li; logic h_start, h_done, acc_done, second; logic [7:0] acc_src;
  sha256_core u_sha (.clk, .rst_n, .start(h_start), .h_in(second ? hcur : IV),
                     .block(second ? {8'h80, 440'd0, 64'd512} : blk), .h_out(h_out), .done(h_done));
  assign acc_ra = acc_src + 8'(li);

  // ---------------- MMIO + housekeeping ----------------
  logic [31:0] timer, mbox [2], hb_t [2];
  logic [1:0]  lock_owner;                                  // 0 free, 1 core0, 2 core1
  logic [7:0]  evq [16]; logic [3:0] ewp, erp; logic [4:0] ecnt;
  logic [31:0] mrd;
  logic [5:0]  mo;
  assign mo = ad[7:2];
  always_comb begin
    mrd = 32'd0;
    case (mo)
      6'h00: mrd = {31'd0, gnt};
      6'h01: mrd = (lock_owner == 2'd0 || lock_owner == 2'(gnt) + 2'd1) ? 32'd0 : 32'd1;
      6'h02: mrd = mbox[0];   6'h03: mrd = mbox[1];
      6'h04: mrd = {30'd0, mbox_full};
      6'h05: mrd = {30'd0, irq_en};
      6'h06: mrd = timer;
      6'h08: mrd = {30'd0, core_alive};
      6'h09: mrd = {24'd0, acc_src};
      6'h0A: mrd = {30'd0, ast != A_IDLE, acc_done};
      6'h0C: mrd = (ecnt != 0) ? {1'b1, 23'd0, evq[erp]} : 32'd0;
      6'h0D: mrd = soc_status;
      6'h0E: mrd = seal;      6'h0F: mrd = seal_count;
      default: if (mo >= 6'h10 && mo <= 6'h17) mrd = hcur[255 - 32*(int'(mo) - 16) -: 32];
    endcase
  end
  assign drdata = is_mmio ? mrd : ram[ad[9:2]];

  logic [1:0] alive_q, ill_q;
  assign core_alive = ~isolated;
  assign cluster_fault = |(isolated & ~alive_q) | |(core_illegal & ~ill_q);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      timer <= '0; mbox[0] <= '0; mbox[1] <= '0; mbox_full <= '0; irq_en <= '0; lock_owner <= '0;
      hb_t[0] <= '0; hb_t[1] <= '0; isolated <= '0; alive_q <= '0; ill_q <= '0;
      ewp <= '0; erp <= '0; ecnt <= '0; seal <= '0; seal_count <= '0;
      ast <= A_IDLE; blk <= '0; hcur <= '0; second <= 1'b0; li <= '0; h_start <= 1'b0; acc_done <= 1'b0; acc_src <= '0;
      for (int i = 0; i < 16; i++) evq[i] <= '0;
    end else begin
      timer <= timer + 1; h_start <= 1'b0; alive_q <= isolated; ill_q <= core_illegal;
      // event FIFO in (from the room) / out (popped by a core)
      if (evt_valid && ecnt != 5'd16) begin evq[ewp] <= evt_code; ewp <= ewp + 1'b1; end
      if (go && !we && is_mmio && mo == 6'h0C && ecnt != 0) erp <= erp + 1'b1;
      ecnt <= ecnt + 5'((evt_valid && ecnt != 5'd16) ? 1 : 0) - 5'((go && !we && is_mmio && mo == 6'h0C && ecnt != 0) ? 1 : 0);
      // core health: heartbeat watchdog -> isolate, free its lock
      for (int c = 0; c < 2; c++) begin
        if (go && we && is_mmio && mo == 6'h07 && 1'(gnt) == 1'(c)) hb_t[c] <= '0;
        else if (!isolated[c]) begin
          hb_t[c] <= hb_t[c] + 1;
          if (hb_t[c] >= CORE_WD || core_illegal[c]) isolated[c] <= 1'b1;
        end
      end
      if (lock_owner != 0 && isolated[lock_owner - 1]) lock_owner <= '0;
      if (go && is_mmio) begin
        if (!we) begin
          if (mo == 6'h01 && lock_owner == 2'd0) lock_owner <= 2'(gnt) + 2'd1;        // spinlock acquired
          if (mo == 6'h02) mbox_full[0] <= 1'b0;
          if (mo == 6'h03) mbox_full[1] <= 1'b0;
        end else case (mo)
          6'h01: if (lock_owner == 2'(gnt) + 2'd1) lock_owner <= '0;                  // release (owner only)
          6'h02: begin mbox[0] <= wd; mbox_full[0] <= 1'b1; end                      // mail + interrupt to core 0
          6'h03: begin mbox[1] <= wd; mbox_full[1] <= 1'b1; end
          6'h05: irq_en[gnt] <= wd[0];
          6'h09: acc_src <= wd[7:0];
          6'h0A: if (wd[0] && ast == A_IDLE) begin ast <= A_LOAD; li <= '0; acc_done <= 1'b0; second <= 1'b0; end
          6'h0E: seal <= wd;
          6'h0F: seal_count <= wd;
          default: ;
        endcase
      end
      // accelerator sequence: read 16 words from RAM (no CPU involved), hash 2 blocks
      case (ast)
        A_LOAD: begin blk[511 - 32*int'(li) -: 32] <= acc_rd; li <= li + 1'b1; if (li == 5'd15) ast <= A_H1; end
        A_H1:   if (!h_start) begin h_start <= 1'b1; ast <= A_W1; end
        A_W1:   if (h_done) begin hcur <= h_out; second <= 1'b1; ast <= A_H2; end
        A_H2:   begin h_start <= 1'b1; ast <= A_W2; end
        A_W2:   if (h_done) begin hcur <= h_out; acc_done <= 1'b1; ast <= A_IDLE; end
        default: ;
      endcase
    end
  end
endmodule

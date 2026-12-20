// rv32_core.sv - small RISC-V CPU core (RV32I subset): all integer ALU ops, branches, JAL/JALR, LUI/AUIPC, LW/SW,
// plus a simplified machine interrupt: on 'irq' it saves the PC and jumps to VEC; MRET returns.
// Not included (honest list): byte/half-word loads/stores, CSR instructions, ECALL/EBREAK, FENCE, privilege modes.
// Any unsupported instruction stops the core and raises 'illegal' (reported to the fault monitor).
`timescale 1ns/1ps
module rv32_core #(
  parameter              ROMFILE  = "core0.mem",
  parameter int          ROMWORDS = 256,
  parameter logic [31:0] VEC      = 32'h10
)(
  input  logic        clk, rst_n,
  input  logic        hold,                     // freeze (test: a hung core)
  input  logic        irq,
  output logic        dreq, dwe,
  output logic [31:0] daddr, dwdata,
  input  logic [31:0] drdata,
  input  logic        dready,
  output logic        illegal,
  output logic [31:0] pc
);
  logic [31:0] rom [ROMWORDS];
  initial $readmemh(ROMFILE, rom);
  logic [31:0] x [32];
  logic [31:0] ins, mepc, imm_i, imm_s, imm_b, imm_u, imm_j, a, b, alu_b, res, ea;
  logic [6:0]  op;
  logic [2:0]  f3;
  logic        in_irq, mem_wait, take;
  logic [4:0]  rd;
  assign ins   = rom[pc[$clog2(ROMWORDS)+1:2]];
  assign op    = ins[6:0];
  assign f3    = ins[14:12];
  assign rd    = ins[11:7];
  assign a     = x[ins[19:15]];
  assign b     = x[ins[24:20]];
  assign imm_i = {{20{ins[31]}}, ins[31:20]};
  assign imm_s = {{20{ins[31]}}, ins[31:25], ins[11:7]};
  assign imm_b = {{19{ins[31]}}, ins[31], ins[7], ins[30:25], ins[11:8], 1'b0};
  assign imm_u = {ins[31:12], 12'd0};
  assign imm_j = {{11{ins[31]}}, ins[31], ins[19:12], ins[20], ins[30:21], 1'b0};
  assign alu_b = (op == 7'h13) ? imm_i : b;
  always_comb begin
    case (f3)
      3'd0: res = (op == 7'h33 && ins[30]) ? a - b : a + alu_b;
      3'd1: res = a << alu_b[4:0];
      3'd2: res = {31'd0, $signed(a) < $signed(alu_b)};
      3'd3: res = {31'd0, a < alu_b};
      3'd4: res = a ^ alu_b;
      3'd5: res = ins[30] ? 32'($signed(a) >>> alu_b[4:0]) : a >> alu_b[4:0];
      3'd6: res = a | alu_b;
      default: res = a & alu_b;
    endcase
    case (f3)
      3'd0: take = (a == b);  3'd1: take = (a != b);
      3'd4: take = ($signed(a) < $signed(b));  3'd5: take = ($signed(a) >= $signed(b));
      3'd6: take = (a < b);   3'd7: take = (a >= b);
      default: take = 1'b0;
    endcase
    ea = a + ((op == 7'h23) ? imm_s : imm_i);
  end
  assign dreq   = mem_wait && !hold;                                  // a frozen core issues nothing
  assign dwe    = (op == 7'h23);
  assign daddr  = ea;
  assign dwdata = b;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      pc <= '0; mepc <= '0; in_irq <= 1'b0; mem_wait <= 1'b0; illegal <= 1'b0;
      for (int i = 0; i < 32; i++) x[i] <= '0;
    end else if (!hold && !illegal) begin
      if (mem_wait) begin                                             // waiting for the shared bus
        if (dready) begin
          mem_wait <= 1'b0; pc <= pc + 4;
          if (op == 7'h03 && rd != 0) x[rd] <= drdata;
        end
      end else if (irq && !in_irq) begin mepc <= pc; pc <= VEC; in_irq <= 1'b1; end
      else begin
        case (op)
          7'h37: begin if (rd != 0) x[rd] <= imm_u; pc <= pc + 4; end
          7'h17: begin if (rd != 0) x[rd] <= pc + imm_u; pc <= pc + 4; end
          7'h6F: begin if (rd != 0) x[rd] <= pc + 4; pc <= pc + imm_j; end
          7'h67: if (f3 == 0) begin if (rd != 0) x[rd] <= pc + 4; pc <= (a + imm_i) & ~32'd1; end else illegal <= 1'b1;
          7'h63: if (f3 == 2 || f3 == 3) illegal <= 1'b1; else pc <= take ? pc + imm_b : pc + 4;
          7'h03: if (f3 == 3'd2) mem_wait <= 1'b1; else illegal <= 1'b1;
          7'h23: if (f3 == 3'd2) mem_wait <= 1'b1; else illegal <= 1'b1;
          7'h13: if ((f3 == 1 && ins[31:25] != 0) || (f3 == 5 && ins[31:25] != 0 && ins[31:25] != 7'h20)) illegal <= 1'b1;
                 else begin if (rd != 0) x[rd] <= res; pc <= pc + 4; end
          7'h33: if (ins[31:25] != 0 && !(ins[31:25] == 7'h20 && (f3 == 0 || f3 == 5))) illegal <= 1'b1;
                 else begin if (rd != 0) x[rd] <= res; pc <= pc + 4; end
          7'h73: if (ins == 32'h30200073) begin pc <= mepc; in_irq <= 1'b0; end else illegal <= 1'b1;
          default: illegal <= 1'b1;
        endcase
      end
    end
  end
endmodule

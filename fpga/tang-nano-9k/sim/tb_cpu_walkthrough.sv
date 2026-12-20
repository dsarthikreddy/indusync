`timescale 1ns/1ps
module tb_cpu_walkthrough;
    reg clk = 0;
    always #5 clk = !clk;
    reg reset = 1;
    reg [31:0] instruction;
    reg [31:0] memory_word = 0;
    wire [31:0] pc, address, store_data;
    wire [3:0] store_mask;
    wire halted;
    integer steps = 50;
    integer step_number = 0;
    integer selected_pc;
    wire [31:0] x0_read = dut.rs1 == 0 ? dut.a : 32'bx;
    wire [31:0] x1 = dut.regs[1], x2 = dut.regs[2], x3 = dut.regs[3];
    wire [31:0] x4 = dut.regs[4], x5 = dut.regs[5], x6 = dut.regs[6];
    wire [31:0] x7 = dut.regs[7], x8 = dut.regs[8], x9 = dut.regs[9], x10 = dut.regs[10];

    room_rv32i dut(clk, reset, pc, instruction, address, store_data, store_mask, memory_word, halted);
    always @* begin
        case (pc)
            'h00: instruction = 32'h00c00093; // addi x1,x0,12
            'h04: instruction = 32'h00500113; // addi x2,x0,5
            'h08: instruction = 32'h002081b3; // add x3,x1,x2
            'h0c: instruction = 32'h40208233; // sub x4,x1,x2
            'h10: instruction = 32'h0020f2b3; // and x5,x1,x2
            'h14: instruction = 32'h0020e333; // or x6,x1,x2
            'h18: instruction = 32'h00111393; // slli x7,x2,1
            'h1c: instruction = 32'h00302023; // sw x3,0(x0)
            'h20: instruction = 32'h00002403; // lw x8,0(x0)
            'h24: instruction = 32'h00340463; // beq x8,x3,+8
            'h28: instruction = 32'h06300493; // wrong path
            'h2c: instruction = 32'h0080056f; // jal x10,+8
            'h30: instruction = 32'h06300493; // wrong path
            'h34: instruction = 32'h06300013; // addi x0,x0,99
            'h38: instruction = 32'h00100493; // addi x9,x0,1
            default: instruction = 32'h00100073; // ebreak
        endcase
    end
    always @(posedge clk)
        if (store_mask == 4'b1111 && address == 0) memory_word <= store_data;

    task automatic expect_value(input [31:0] actual, expected, input string label);
        if (actual !== expected) $fatal(1, "%s expected %h got %h", label, expected, actual);
        $display("PASS step %0d at PC=%02h  %s = %0d (0x%08h)", step_number, selected_pc, label, actual, actual);
    endtask

    initial begin
        if ($value$plusargs("steps=%d", steps) && steps < 1) $fatal(1, "Use a positive step count");
        $dumpfile("cpu_walkthrough.vcd");
        $dumpvars(0, tb_cpu_walkthrough);
        repeat (2) @(negedge clk);
        reset = 0;
        repeat (steps) begin
            selected_pc = pc;
            step_number = step_number + 1;
            @(negedge clk);
            case (selected_pc)
                'h00: expect_value(x1, 12, "ADDI x1");
                'h04: expect_value(x2, 5, "ADDI x2");
                'h08: expect_value(x3, 17, "ADD x3");
                'h0c: expect_value(x4, 7, "SUB x4");
                'h10: expect_value(x5, 4, "AND x5");
                'h14: expect_value(x6, 13, "OR x6");
                'h18: expect_value(x7, 10, "SLLI x7");
                'h1c: expect_value(memory_word, 17, "SW memory[0]");
                'h20: expect_value(x8, 17, "LW x8");
                'h24: expect_value(pc, 'h2c, "BEQ next PC");
                'h2c: begin
                    expect_value(pc, 'h34, "JAL next PC");
                    expect_value(x10, 'h30, "JAL return address");
                end
                'h34: expect_value(x0_read, 0, "Attempted write to x0");
                'h38: expect_value(x9, 1, "Read x0 back through ADDI x9,x0,1");
                'h3c: begin
                    expect_value({31'b0, halted}, 1, "EBREAK halted");
                    $display("ALL WALKTHROUGH CHECKS PASSED");
                    $finish;
                end
                default: $fatal(1, "Unexpected PC %h", selected_pc);
            endcase
        end
        $finish;
    end
endmodule

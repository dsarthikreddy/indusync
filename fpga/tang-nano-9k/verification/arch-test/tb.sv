`timescale 1ns/1ps
module arch_test #(parameter PIPELINED = 0);
    localparam BASE = 32'h80000000, WORDS = 2097152;
    reg clk = 0, reset = 1;
    always #5 clk = !clk;
    reg [31:0] mem [0:WORDS-1];
    wire [31:0] pc, addr, wdata;
    wire [3:0] mask;
    wire halted;
    wire [20:0] fetch_index = pc[22:2], data_index = addr[22:2];
    wire [31:0] fetch_word = pc >= BASE && pc < BASE + 4*WORDS ? mem[fetch_index] : 32'b0;
    wire [31:0] data_word = addr >= BASE && addr < BASE + 4*WORDS ? mem[data_index] : 32'b0;
    room_rv32i #(.PIPELINED(PIPELINED)) dut(
        clk, reset, pc, fetch_word, addr, wdata, mask, data_word, halted
    );
    integer begin_sig, end_sig, tohost, words, cycle, lane, index, out;
    reg [4095:0] image_path, signature_path;
    initial begin
        if (!$value$plusargs("image=%s", image_path) ||
            !$value$plusargs("output=%s", signature_path) ||
            !$value$plusargs("entry=%h", index) ||
            !$value$plusargs("words=%d", words) ||
            !$value$plusargs("begin=%h", begin_sig) ||
            !$value$plusargs("end=%h", end_sig) ||
            !$value$plusargs("tohost=%h", tohost))
            $fatal(1, "Missing architecture test parameters");
        $readmemh(image_path, mem, 0, words-1);
        repeat (2) @(negedge clk);
        dut.fetch_pc = index;
        reset = 0;
    end
    always @(posedge clk) if (!reset) begin
        if (mask != 0) begin
            if (addr < BASE || addr >= BASE + 4*WORDS)
                $fatal(1, "Store outside test memory: pc=%h addr=%h", dut.pc, addr);
            for (lane=0; lane<4; lane=lane+1)
                if (mask[lane]) mem[data_index][lane*8 +: 8] <= wdata[lane*8 +: 8];
            if (addr == tohost && mask == 4'b1111) begin
                if (wdata !== 1) $fatal(1, "Test signaled failure: %h", wdata);
                #1;
                out = $fopen(signature_path, "w");
                if (!out) $fatal(1, "Cannot write signature");
                for (integer i=begin_sig; i!=end_sig; i=i+4)
                    $fdisplay(out, "%08x", mem[(i-BASE)>>2]);
                $fclose(out);
                $finish;
            end
        end
        if (dut.valid && dut.trap)
            $fatal(1, "Unexpected halt: pc=%h opcode=%h data_addr=%h", dut.pc, dut.ins, addr);
    end
    initial begin
        repeat (100000) @(negedge clk);
        $fatal(1, "Timeout at PC %h", pc);
    end
endmodule

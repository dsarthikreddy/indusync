`timescale 1ns/1ps
module tb_room_cpu #(parameter PIPELINED = 0);
    reg clk = 0;
    always #5 clk = !clk;
    reg reset = 1;
    wire [31:0] fetch_addr, data_addr, store_data;
    wire [3:0] store_mask;
    wire halted;
    reg [31:0] rom [0:255];
    reg [31:0] data [0:1];
    integer cycles = 0;
    integer result_writes = 0;
    room_rv32i #(.PIPELINED(PIPELINED)) dut(
        clk, reset, fetch_addr, rom[fetch_addr[9:2]], data_addr, store_data,
        store_mask, data[data_addr[2]], halted
    );
    always @(posedge clk) begin
        if (!reset) cycles <= cycles + 1;
        if (store_mask != 0 && data_addr == 4) result_writes <= result_writes + 1;
        for (integer lane = 0; lane < 4; lane++)
            if (store_mask[lane]) data[data_addr[2]][lane*8 +: 8] <= store_data[lane*8 +: 8];
    end
    initial begin
        $readmemh("room_cpu_isa.mem", rom);
        repeat (3) @(negedge clk);
        reset = 0;
        for (integer timeout = 0; timeout < 512 && !halted; timeout++)
            @(negedge clk);
        if (!halted || result_writes != 1 || data[1] !== 32'h52563332 ||
            data[0] !== 32'h123403ff || store_mask !== 0)
            $fatal(1, "CPU ISA checks failed: signature=%h data=%h writes=%d", data[1], data[0], result_writes);
        $display("PASS RV32I pipeline=%0d cycles=%0d", PIPELINED, cycles);
        $finish;
    end
endmodule

module tb_cpu_single;
    tb_room_cpu #(.PIPELINED(0)) test();
endmodule

module tb_cpu_pipeline;
    tb_room_cpu #(.PIPELINED(1)) test();
endmodule

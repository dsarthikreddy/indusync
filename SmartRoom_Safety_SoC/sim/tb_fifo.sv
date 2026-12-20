`timescale 1ns/1ps
module tb_fifo;
    reg clk = 0, reset = 1, push = 0, pop = 0;
    always #5 clk = !clk;
    reg [7:0] data_in = 0;
    wire [7:0] data_out;
    wire empty, full, overflow, underflow;
    wire [2:0] count;
    byte unsigned expected[$];
    byte unsigned removed;
    reg [15:0] random_bits = 16'hace1;
    int checks = 0;
    byte_fifo #(.ADDRESS_BITS(2)) dut(.*);
    reg [7:0] requests = 0;
    wire [7:0] grant;
    priority_events scheduler(.clk(clk), .reset(reset), .requests(requests), .grant(grant));

    task automatic step(input bit p, input bit q, input byte unsigned value);
        bit read_ok, write_ok;
        @(negedge clk);
        push = p; pop = q; data_in = value;
        read_ok = q && expected.size() > 0;
        write_ok = p && (expected.size() < 4 || read_ok);
        #1;
        if (overflow !== (p && !write_ok) || underflow !== (q && !read_ok))
            $fatal(1, "FIFO error flags at step %0d", checks / 3);
        if (read_ok) begin
            removed = expected.pop_front();
            if (data_out !== removed) $fatal(1, "FIFO read order");
        end
        if (write_ok) expected.push_back(value);
        @(posedge clk);
        #1;
        if (count != expected.size() || empty !== (expected.size() == 0) ||
            full !== (expected.size() == 4))
            $fatal(1, "FIFO occupancy");
        checks += 3;
    endtask

    initial begin
        repeat (3) @(negedge clk);
        reset = 0;
        step(0, 1, 0);
        for (int i = 0; i < 4; i++) step(1, 0, i);
        step(1, 0, 8'hfe);
        step(1, 1, 8'hff);
        repeat (64) begin
            random_bits = {random_bits[14:0], random_bits[15] ^ random_bits[13] ^ random_bits[12] ^ random_bits[10]};
            step(random_bits[0], random_bits[1], random_bits[15:8]);
        end
        repeat (5) step(0, 1, 0);
        @(negedge clk);
        requests = 8'h81;
        #1;
        if (grant !== 8'h01) $fatal(1, "Highest priority must be granted first");
        checks++;
        @(negedge clk);
        requests = 8'h01;
        for (int i = 0; i < 64; i++) begin
            #1;
            if (grant == 8'h80) begin
                checks++;
                break;
            end
            if (i == 63) $fatal(1, "Pending low-priority event starved");
            @(negedge clk);
        end
        $display("PASS %0d checks", checks);
        $finish;
    end
    initial begin #10000; $fatal(1, "FIFO simulation timeout"); end
endmodule

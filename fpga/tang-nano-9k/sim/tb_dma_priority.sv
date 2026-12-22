`timescale 1ns/1ps
module tb_dma_priority;
    reg clk = 0;
    always #5 clk = !clk;
    reg reset = 1;
    reg [7:0] requests = 0;
    wire [7:0] grant;
    priority_events arb(clk, reset, requests, grant);
    integer phase, mask, i, n, k, age, idx, start_at, checks = 0;
    reg [7:0] backlog, expected;
    reg [31:0] stimulus = 32'h1234abcd;
    reg scheduler_done = 0, dma_done = 0;

    // Independent model: scan in priority order, starting at a rotating
    // position on every eighth nonempty grant. One pending bit per source.
    task automatic step(input reg [7:0] req);
        begin
            requests = req;
            backlog = backlog | req;
            expected = 0;
            start_at = (age % 8 == 7) ? (age / 8) % 8 : 0;
            for (k=0; k<8; k=k+1) begin
                idx = (start_at+k)%8;
                if (backlog[idx] && !expected) expected[idx] = 1;
            end
            #1;
            if (grant !== expected)
                $fatal(1,"phase %d ready %h expected %h got %h",age%64,backlog,expected,grant);
            checks = checks+1;
            backlog = backlog & ~expected;
            if (expected) age = age+1;
            @(negedge clk);
        end
    endtask
    task automatic restart;
        begin
            reset = 1; requests = 0;
            @(negedge clk);
            reset = 0; backlog = 0; age = 0;
        end
    endtask
    initial begin
        @(negedge clk);
        for (phase=0; phase<64; phase=phase+1)
            for (mask=0; mask<256; mask=mask+1) begin
                restart();
                repeat (phase) step(1);
                step(mask[7:0]);
                repeat (8) step(0);
            end
        $display("PASS scheduler: 256 request masks x 64 grant phases, including pending drain");
        restart();
        repeat (128) step(255);
        repeat (8) step(0);
        for (n=0;n<10000;n=n+1) begin
            stimulus = stimulus*1664525 + 1013904223;
            step(stimulus[31:24]);
        end
        repeat (8) step(0);
        step(255); restart(); step(0);
        $display("PASS scheduler: continuous contention, 10000 mixed cycles and reset, %0d grants/idle checks",checks);
        scheduler_done = 1;
    end

    compact_room dut(.clk(clk),.s1_n(1'b1),.s2_n(1'b1),.uart_rx_pin(1'b1),.uart_tx_pin(),.led_n());
    integer seqno, w;
    reg [351:0] record;
    reg [63:0] sample_event;
    task automatic append_one;
        begin
            if (dut.log_ready !== 1) $fatal(1,"not ready");
            force dut.expected_tag = sample_event;
            force dut.log_append = 1;
            @(negedge dut.clk_half);
            release dut.log_append; release dut.expected_tag;
            while (!dut.dma_active) begin
                if (dut.log_ready !== 0) $fatal(1,"ready during hashing");
                @(negedge dut.clk_half);
            end
        end
    endtask
    initial begin
        repeat (15) @(negedge dut.clk_half);
        for (seqno=1; seqno<=12; seqno=seqno+1) begin
            sample_event = 64'h524f4f4d00000000 + seqno;
            append_one();
            record = {dut.mac,sample_event,seqno};
            if (seqno==1 && dut.mac !== 256'h55c4a77abcfedfb6157fb64b59013f7574c2df6176c57b97fc66b598d6597cd3)
                $fatal(1,"first digest mismatch");
            force dut.address = 8'h90;
            for (w=0;w<11;w=w+1) begin
                if (dut.dma_active !== 1 || dut.dma_word !== w[3:0] ||
                    dut.committed !== seqno-1 || dut.log_ready !== 0 || dut.read_data !== 0)
                    $fatal(1,"early publish or wrong DMA index at record %d word %d",seqno,w);
                @(negedge dut.clk_half);
                if (dut.attendance_ram[(seqno%4)*16+w] !== record[32*w+:32])
                    $fatal(1,"wrong DMA data %d %d",seqno,w);
            end
            release dut.address;
            if (dut.dma_active !== 0 || dut.committed !== seqno || dut.log_ready !== 1 ||
                dut.previous_mac !== record[351:96]) $fatal(1,"commit failed");
        end
        $display("PASS DMA: 12 records x 11 writes, hidden while busy, commit after final word");
        append_one();
        repeat (5) @(negedge dut.clk_half);
        force dut.reset = 1;
        @(negedge dut.clk_half);
        release dut.reset;
        force dut.address = 8'h90;
        repeat (3) @(negedge dut.clk_half);
        if (dut.dma_active !== 0 || dut.committed !== 0 || dut.previous_mac !== 0 ||
            dut.log_ready !== 1 || dut.read_data !== 0) $fatal(1,"partial record leaked after reset");
        release dut.address;
        sample_event = 64'h524f4f4d00000001;
        append_one();
        repeat (11) @(negedge dut.clk_half);
        if (dut.committed !== 1 || dut.previous_mac !== 256'h55c4a77abcfedfb6157fb64b59013f7574c2df6176c57b97fc66b598d6597cd3)
            $fatal(1,"failed restart");
        force dut.committed = 32'hffffffff;
        #1;
        if (dut.log_ready !== 0) $fatal(1,"sequence wrap allowed");
        release dut.committed;
        $display("PASS DMA: reset halfway, clean restart, sequence limit");
        dma_done = 1;
    end
    initial begin
        wait (scheduler_done && dma_done);
        $display("PASS DMA AND PRIORITY SIMULATION");
        $finish;
    end
    initial #12000000 $fatal(1,"timeout");
endmodule

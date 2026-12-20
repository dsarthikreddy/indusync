`timescale 1ns/1ps
module tb_compact;
`ifdef SMARTROOM_CPU_DSP
    GSR GSR(.GSRI(1'b1));
`endif
    reg clk = 0;
    always #5 clk = !clk;
    wire tx;
    wire [5:0] leds;
    compact_room #(.BUS_DEMOS(1), .CLASS_SCORES(1)) dut (.clk(clk), .s1_n(1'b1), .s2_n(1'b1), .uart_rx_pin(1'b1),
                      .uart_tx_pin(tx), .led_n(leds));
    integer row, col, feature, expected;
    integer low_seed, high_seed;
    reg [3:0] covered_labels = 0;
    reg covered_tie = 0;
    function automatic integer signed_nibble(input integer value);
        return ((value + 8) & 15) - 8;
    endfunction
    task automatic check_labels(input integer seed_low, seed_high);
        integer r, c, k, total, best, winner, ties;
        reg [7:0] labels;
        for (r = 0; r < 4; r = r + 1) begin
            best = -1024;
            for (c = 0; c < 4; c = c + 1) begin
                total = 0;
                for (k = 0; k < 8; k = k + 1)
                    total += signed_nibble(((k % 2) ? seed_low : seed_high) + r + k) *
                             signed_nibble(((k % 2) ? seed_high : seed_low) - k - c);
                if (total > best) begin
                    best = total;
                    winner = c;
                    ties = 1;
                end else if (total == best) begin
                    ties += 1;
                end
            end
            covered_labels[winner] = 1;
            if (ties > 1) covered_tie = 1;
            labels[r*2 +: 2] = winner[1:0];
        end
        if (dut.class_status !== {16'h434c, 8'h01, labels})
            $fatal(1, "Wrong class status for seed %h,%h: %h", seed_low, seed_high, dut.class_status);
    endtask
    initial begin
        repeat (15) @(negedge dut.clk_half);
        if (dut.class_status !== 32'h434c0000) $fatal(1, "Labels ready before first sample");
        force dut.sample_data = 24'h001925;
        force dut.sample = 1;
        @(negedge dut.clk_half);
        release dut.sample;
        release dut.sample_data;
        repeat (320) @(negedge dut.clk_half);
        if (dut.cpu0_cycles !== 5 || dut.cpu1_cycles !== 5 ||
            dut.cpu0_data !== (32'h001925 ^ 1) || dut.cpu1_data !== (32'h001925 ^ 2))
            $fatal(1, "Both compact CPUs must execute the five-instruction ROM");
        if (!dut.result_ready || !dut.hmac_ready)
            $fatal(1, "An accelerator did not finish");
        check_labels(37, 25);
        for (row = 0; row < 4; row = row + 1)
            for (col = 0; col < 4; col = col + 1) begin
                expected = 0;
                for (feature = 0; feature < 8; feature = feature + 1)
                    expected = expected +
                        signed_nibble(((feature % 2) ? 37 : 25) + row + feature) *
                        signed_nibble(((feature % 2) ? 25 : 37) - feature - col);
                if (dut.c_values[(row*4+col)*32 +: 32] !== expected)
                    $fatal(1, "Matrix mismatch at %0d,%0d", row, col);
            end
        if (dut.mac !== 256'hcc9032b694e8bfb57c2fd7455cbe127d1b93b70e518064d76f9754832306c088)
            $fatal(1, "HMAC differs from Python reference");
        force dut.expected_tag = 64'hcc9032b694e8bfb5;
        force dut.authenticate = 1;
        @(negedge dut.clk_half);
        if (!dut.tag_accepted) $fatal(1, "Correct tag rejected");
        @(negedge dut.clk_half);
        if (dut.tag_accepted) $fatal(1, "Used tag accepted again");
        release dut.authenticate;
        release dut.expected_tag;
        repeat (6500) @(negedge dut.clk_half);
        if (dut.bus_result !== 5'b00011)
            $fatal(1, "Unexpected SPI/I2C loopback result or removed bus bit: %05b", dut.bus_result);
        force dut.sample_data = 24'h001908;
        force dut.sample = 1;
        @(negedge dut.clk_half);
        release dut.sample;
        release dut.sample_data;
        repeat (2) @(negedge dut.clk_half);
        if (dut.class_status[8] !== 0) $fatal(1, "Previous labels remained ready");
        repeat (40) @(negedge dut.clk_half);
        check_labels(8, 25);
        for (row = 0; row < 4; row = row + 1)
            for (col = 0; col < 4; col = col + 1) begin
                expected = 0;
                for (feature = 0; feature < 8; feature = feature + 1)
                    expected = expected +
                        signed_nibble(((feature % 2) ? 8 : 25) + row + feature) *
                        signed_nibble(((feature % 2) ? 25 : 8) - feature - col);
                if (dut.c_values[(row*4+col)*32 +: 32] !== expected)
                    $fatal(1, "USB demonstration matrix mismatch at %0d,%0d", row, col);
            end
        for (high_seed = 0; high_seed < 16; high_seed += 1)
            for (low_seed = 0; low_seed < 16; low_seed += 1) begin
                force dut.sample_data = {12'b0, high_seed[3:0], 4'b0, low_seed[3:0]};
                force dut.sample = 1;
                @(negedge dut.clk_half);
                release dut.sample;
                release dut.sample_data;
                repeat (45) @(negedge dut.clk_half);
                check_labels(low_seed, high_seed);
            end
        if (covered_labels !== 4'b1111 || !covered_tie)
            $fatal(1, "Expected all four labels and a tie");
        repeat (400) @(negedge dut.clk_half);
        if (!dut.log_ready || dut.committed != 0) $fatal(1, "Attendance failed to initialize");
        force dut.expected_tag = 64'h524f4f4d00000001;
        force dut.log_append = 1;
        @(negedge dut.clk_half);
        release dut.log_append;
        release dut.expected_tag;
        wait (dut.dma_active);
        @(negedge dut.clk_half);
        if (dut.committed != 0 || dut.log_ready)
            $fatal(1, "Attendance exposed an incomplete record");
        repeat (12) @(negedge dut.clk_half);
        if (dut.committed != 1 || !dut.log_ready ||
            dut.previous_mac !== 256'h55c4a77abcfedfb6157fb64b59013f7574c2df6176c57b97fc66b598d6597cd3 ||
            {dut.attendance_ram[18],dut.attendance_ram[17],dut.attendance_ram[16]} !==
                {64'h524f4f4d00000001,32'h00000001})
            $fatal(1, "Incorrect HMAC or DMA record");
        $display("PASS compact dual RV32, score labels, SPI/I2C and HMAC attendance DMA");
        $finish;
    end
    initial #1000000 $fatal(1, "Compact test timeout");
endmodule

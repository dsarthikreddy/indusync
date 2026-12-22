`timescale 1ns/1ps
module tb_dashboard;
    reg clk = 0, reset = 1;
    always #5 clk = ~clk;
    reg [9:0] state_word = {3'd2, 4'b1001, 3'b011};
    wire latch_frame, visible, hsync, vsync;
    wire [2:0] rgb;
    dashboard_raster raster(clk, reset, state_word, latch_frame, visible, hsync, vsync, rgb);
    reg level = 0;
    reg [1:0] control = 0;
    reg encode_visible = 0;
    wire [9:0] symbol;
    dashboard_tmds_bit encoder(clk, reset, encode_visible, level, control, symbol);
    integer moving_balance = 0;
    integer expected, horizontal, vertical;
    integer active_pixels = 0, pulse_pixels = 0, pulse_lines = 0, frames_latched = 0;
    integer active_color_tests = 0;

    task automatic check_encoding(input reg value);
        reg [8:0] q;
        integer bit_index, ones, lower;
        reg [9:0] reference;
        begin
            level = value;
            // Reference algorithm applies the general TMDS transform to
            // a palette byte of either 8'h00 or 8'hFF.
            q[0] = value;
            q[8] = !value;
            for (bit_index = 1; bit_index < 8; bit_index = bit_index + 1)
                q[bit_index] = value ? ~(q[bit_index-1] ^ value) : q[bit_index-1] ^ value;
            ones = 0;
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1)
                ones = ones + q[bit_index];
            lower = 2*ones - 8;
            if (moving_balance == 0 || lower == 0)
                reference = {!q[8], q[8], q[8] ? q[7:0] : ~q[7:0]};
            else if ((moving_balance > 0 && lower > 0) || (moving_balance < 0 && lower < 0))
                reference = {1'b1, q[8], ~q[7:0]};
            else
                reference = {1'b0, q[8], q[7:0]};
            @(negedge clk);
            if (symbol !== reference) $fatal(1, "TMDS mismatch");
            moving_balance = moving_balance - 10;
            for (bit_index = 0; bit_index < 10; bit_index = bit_index + 1)
                moving_balance = moving_balance + 2*symbol[bit_index];
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        reset = 0;
        for (integer code=0; code<4; code=code+1) begin
            control = code[1:0];
            @(negedge clk);
            case (code)
                0: expected = 10'b1101010100;
                1: expected = 10'b0010101011;
                2: expected = 10'b0101010100;
                3: expected = 10'b1010101011;
            endcase
            if (symbol !== expected[9:0]) $fatal(1, "Control symbol mismatch");
        end
        encode_visible = 1;
        for (integer n=0; n<2000; n=n+1)
            check_encoding((n%31) > 8);
        $display("PASS 2,000 TMDS palette symbols and all four blanking codes");
    end

    initial begin
        wait(!reset);
        for (vertical=0; vertical<525; vertical=vertical+1) begin
            for (horizontal=0; horizontal<858; horizontal=horizontal+1) begin
                if (raster.x!==horizontal[9:0] || raster.y!==vertical[9:0])
                    $fatal(1, "Raster count");
                if (visible) active_pixels=active_pixels+1;
                if (!hsync) pulse_pixels=pulse_pixels+1;
                if (horizontal==0 && !vsync) pulse_lines=pulse_lines+1;
                if (latch_frame) frames_latched=frames_latched+1;
                if (horizontal==128 && vertical==200) begin
                    if (rgb!==3'b010) $fatal(1, "Normal status bar");
                    state_word[9:7]=4;
                    active_color_tests=active_color_tests+1;
                end
                if (horizontal==256 && vertical==200) begin
                    if (rgb!==3'b100) $fatal(1, "Emergency status bar");
                    active_color_tests=active_color_tests+1;
                end
                @(negedge clk);
            end
        end
        if (active_pixels!=720*480 || pulse_pixels!=62*525 ||
            pulse_lines!=6 || frames_latched!=1 || active_color_tests!=2)
            $fatal(1, "Frame timing mismatch");
        $display("PASS 720x480 raster, sync timing and normal/emergency colors");
        $finish;
    end
    initial #6000000 $fatal(1, "Dashboard test timeout");
endmodule

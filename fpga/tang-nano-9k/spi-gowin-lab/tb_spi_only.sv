`timescale 1ns/1ps
module tb_spi_only;
    reg clk=0, s1_n=1, s2_n=1;
    always #5 clk=~clk;
    wire [5:0] led_n;
    spi_only #(.FILTER_CLOCKS(4), .BLINK_CLOCKS(12)) dut(clk,s1_n,s2_n,led_n);

    integer checked=0;
    reg inject_fault=0, sweeping=0;
    reg [7:0] expected_one;
    always @(negedge clk) begin
        if (dut.done && !inject_fault) begin
            if (dut.rx !== (sweeping ? 8'(checked-5) : expected_one))
                $fatal(1,"SPI mismatch at transfer %0d:",checked,dut.rx);
            checked = checked+1;
        end
    end
    task automatic press(input integer clocks);
        @(negedge clk); s1_n=0;
        repeat(clocks) @(negedge clk);
        s1_n=1;
        repeat(10) @(negedge clk);
    endtask
    task automatic assert_lights(input integer n);
        if (led_n !== ~(6'b111111 >> (6-n))) $fatal(1,"Expected %0d lights, got %b",n,led_n);
    endtask
    task automatic one_test(input reg [7:0] sample,input integer n);
        expected_one=sample;
        press(10);
        while(dut.passed!=n) @(negedge clk);
        @(negedge clk); assert_lights(n);
    endtask
    task automatic clear;
        @(negedge clk); s2_n=0;
        repeat(12) @(negedge clk);
        s2_n=1;
        repeat(12) @(negedge clk);
        assert_lights(0);
    endtask

    initial begin
        repeat(15) @(negedge clk);
        assert_lights(0);
        press(1); // Short glitch must not trigger a transfer.
        if (dut.running) $fatal(1,"Button glitch accepted");
        expected_one=8'h00;
        press(400); // Long press must only run one test.
        assert_lights(1);
        if(checked!=1) $fatal(1,"Held button repeated");
        one_test(8'hff,2);
        one_test(8'ha5,3);
        one_test(8'h5a,4);
        one_test(8'h81,5);
        sweeping=1;
        press(10);
        wait(dut.passed==6);
        @(negedge clk); assert_lights(6);
        if(checked!=261) $fatal(1,"Wrong sweep length: %0d",checked);
        clear();

        sweeping=0;
        one_test(8'h00,1);
        inject_fault=1;
        force dut.serial_data=0;
        press(10);
        wait(dut.failed);
        wait(dut.flash_on);
        @(negedge clk); assert_lights(6);
        wait(!dut.flash_on);
        @(negedge clk); assert_lights(0);
        release dut.serial_data;
        clear();
        $display("PASS SPI-only lab: five patterns, all 256 sweep bytes, LEDs, reset, button filter and forced-error blink");
        $finish;
    end
    initial #1000000 $fatal(1,"Test timeout");
endmodule

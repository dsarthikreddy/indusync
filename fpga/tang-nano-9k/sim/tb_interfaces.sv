`timescale 1ns/1ps
module tb_interfaces;
    reg clk=0, reset=1;
    always #5 clk=~clk;
    reg spi_start=0, miso=0;
    reg [7:0] spi_in=0;
    wire [7:0] spi_out;
    wire spi_busy, done, sck, mosi;
    spi_master #(.DIV(4)) spi(clk,!reset,spi_start,spi_in,spi_out,spi_busy,done,sck,mosi,miso);
    reg valid=0, last=0, ack=0;
    reg [7:0] data=0;
    wire ready, busy, nack, scl_low, sda_low;
    wire scl=!scl_low, sda=!(sda_low||ack);
    i2c_master #(.QDIV(4)) i2c(clk,!reset,7'h3c,valid,data,last,ready,busy,nack,scl_low,sda_low,sda);
    reg uart_in=1, send=0;
    reg [7:0] to_send=0;
    wire serial_out, sending, received, frame_error;
    wire [7:0] from_rx;
    uart_rx #(.BIT_CLOCKS(117)) rx(clk,reset,uart_in,from_rx,received,frame_error);
    uart_tx #(.BIT_CLOCKS(117)) tx(clk,reset,send,to_send,serial_out,sending);
    integer rx_count=0, errors=0, i;
    reg [7:0] latest;
    reg spi_pass=0, i2c_pass=0, tx_pass=0, rx_pass=0;
    always @(negedge clk) begin
        if(received) begin rx_count=rx_count+1; latest=from_rx; end
        if(frame_error) errors=errors+1;
    end
    task automatic spi_byte(input reg [7:0] request, reply);
        integer bit_index;
        time previous_edge;
        begin
            @(negedge clk); spi_in=request; miso=reply[7]; spi_start=1;
            @(negedge clk); spi_start=0; previous_edge=$time-5;
            for(bit_index=7;bit_index>=0;bit_index=bit_index-1) begin
                @(posedge sck);
                if(mosi!==request[bit_index] || $time-previous_edge!=40)
                    $fatal(1,"SPI rising edge data/timing at bit %0d",bit_index);
                previous_edge=$time;
                @(negedge sck);
                if($time-previous_edge!=40) $fatal(1,"SPI high period");
                previous_edge=$time;
                if(bit_index>0) begin
                    @(negedge clk); miso=reply[bit_index-1];
                end
            end
            #1;
            if(!done || spi_busy || spi_out!==reply) $fatal(1,"SPI byte/done");
            @(negedge clk); @(negedge clk);
            if(done || sck) $fatal(1,"SPI did not return to idle");
        end
    endtask
    task automatic submit(input reg [7:0] value,input reg final_byte);
        @(negedge clk);
        if(!ready) $fatal(1,"I2C not ready");
        data=value; last=final_byte; valid=1;
        @(negedge clk); valid=0;
        data=~value; last=!final_byte;
    endtask
    task automatic wire_byte(input reg [7:0] value,input reg accept);
        integer bit_index;
        for(bit_index=7;bit_index>=0;bit_index=bit_index-1) begin
            @(posedge scl); #1;
            if(sda!==value[bit_index]) $fatal(1,"I2C value %h wrong bit %0d",value,bit_index);
            @(negedge scl);
        end
        @(negedge clk); ack=accept;
        @(posedge scl); #1;
        if(sda_low || sda!==!accept) $fatal(1,"I2C ACK slot");
        @(negedge scl); @(negedge clk); ack=0;
    endtask
    task automatic start_condition;
        @(negedge sda);
        if(!scl) $fatal(1,"I2C START");
        @(negedge scl);
    endtask
    task automatic stop_condition;
        @(posedge scl); #1;
        if(sda) $fatal(1,"I2C STOP setup");
        @(posedge sda);
        if(!scl) $fatal(1,"I2C STOP");
        wait(!busy);
    endtask
    task automatic uart_frame(input reg [7:0] value,input reg good_stop);
        integer bit_index;
        @(negedge clk); uart_in=0; repeat(117) @(negedge clk);
        for(bit_index=0;bit_index<8;bit_index=bit_index+1) begin
            uart_in=value[bit_index]; repeat(117) @(negedge clk);
        end
        uart_in=good_stop; repeat(117) @(negedge clk);
    endtask
    task automatic check_tx(input reg [7:0] value);
        integer bit_index;
        @(negedge clk); to_send=value; send=1;
        @(negedge serial_out);
        @(negedge clk); send=0; to_send=~value;
        repeat(57) @(negedge clk);
        if(serial_out!==0 || !sending) $fatal(1,"UART TX start");
        for(bit_index=0;bit_index<8;bit_index=bit_index+1) begin
            repeat(117) @(negedge clk);
            if(serial_out!==value[bit_index]) $fatal(1,"UART TX data");
        end
        repeat(117) @(negedge clk);
        if(serial_out!==1 || !sending) $fatal(1,"UART TX stop");
        wait(!sending);
    endtask
    initial begin
        repeat(4) @(negedge clk); reset=0;
        for(i=0;i<256;i=i+1) spi_byte(i[7:0],i[7:0]^8'h96);
        $display("PASS SPI: 256 independent MOSI/MISO pairs, mode 0 clock, order and done");
        spi_pass=1;
    end
    initial begin
        wait(!reset);
        submit(8'ha6,0); start_condition(); wire_byte(8'h78,1); wire_byte(8'ha6,1);
        repeat(90) begin @(negedge clk); if(scl || !ready) $fatal(1,"I2C did not wait for valid"); end
        submit(8'h39,1); wire_byte(8'h39,1); stop_condition();
        if(nack) $fatal(1,"Good transaction reported NACK");
        submit(8'hff,1); start_condition(); wire_byte(8'h78,0); stop_condition();
        if(!nack) $fatal(1,"Address NACK missed");
        submit(8'h00,1); start_condition(); wire_byte(8'h78,1); wire_byte(8'h00,0); stop_condition();
        if(!nack) $fatal(1,"Data NACK missed");
        submit(8'h55,1); start_condition(); wire_byte(8'h78,1); wire_byte(8'h55,1); stop_condition();
        if(nack) $fatal(1,"NACK not cleared on retry");
        $display("PASS I2C: address + write, START/STOP, delayed second byte, address/data NACK and retry");
        i2c_pass=1;
    end
    initial begin : rx_test
        integer n;
        wait(!reset);
        @(negedge clk); uart_in=0; repeat(15) @(negedge clk); uart_in=1;
        repeat(130) @(negedge clk);
        if(rx_count || errors) $fatal(1,"False start accepted");
        for(n=0;n<256;n=n+1) begin
            uart_frame(n[7:0],1);
            if(rx_count!=n+1 || latest!==n[7:0]) $fatal(1,"UART RX value %0d",n);
        end
        uart_frame(8'hfe,0);
        repeat(2000) @(negedge clk);
        if(errors!=1 || rx_count!=256) $fatal(1,"UART framing or break handling");
        uart_in=1; repeat(120) @(negedge clk);
        uart_frame(8'ha5,1);
        if(rx_count!=257 || latest!==8'ha5) $fatal(1,"UART recovery");
        $display("PASS UART RX: 256 back-to-back bytes, false start, bad stop, break and recovery");
        rx_pass=1;
    end
    initial begin : tx_test
        integer n;
        wait(!reset);
        for(n=0;n<256;n=n+1) check_tx(n[7:0]);
        $display("PASS UART TX: 256 independently decoded 8N1 bytes");
        tx_pass=1;
    end
    initial begin
        wait(spi_pass && i2c_pass && tx_pass && rx_pass);
        $display("PASS interface simulation");
        $finish;
    end
    initial #5000000 $fatal(1,"Interface test timeout");
endmodule

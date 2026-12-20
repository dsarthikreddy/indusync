// tb_oled.sv - drives the takeover status screen into the OLED model and saves the picture to oled_frame.hex
`timescale 1ns/1ps
module tb_oled;
  logic clk = 0, rst_n = 0; always #5 clk = ~clk;
  logic scl_lo, sda_lo, ack_lo, fdone, nack, active = 0;
  wire scl = !scl_lo; wire sda = !(sda_lo || ack_lo);
  oled_status #(.QDIV(2), .REFRESH(200000)) dut (.clk, .rst_n, .active, .cause(4'd5), .maint(1'b0), .lockdown(1'b0), .repair(1'b0),
    .retries(4'd2), .people(8'd3), .scl_lo, .sda_lo, .sda_in(sda), .frame_done(fdone), .nack);
  ssd1306_model oled (.scl, .sda, .ack_lo);
  initial begin
    int f;
    repeat (5) @(posedge clk); rst_n = 1; repeat (5) @(posedge clk); active = 1;
    wait (fdone); repeat (20) @(posedge clk);
    $display("frame done: %0d pixel bytes received, nack=%0d", oled.bytes_rx, nack);
    f = $fopen("oled_frame.hex", "w"); for (int i = 0; i < 1024; i++) $fdisplay(f, "%02x", oled.fb[i]); $fclose(f);
    $finish;
  end
  initial begin #20_000_000; $display("TIMEOUT"); $finish; end
endmodule

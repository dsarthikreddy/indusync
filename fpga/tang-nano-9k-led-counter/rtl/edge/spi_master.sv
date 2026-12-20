// spi_master.sv - SPI mode 0 byte transfer (clock idle low, sample on rising edge). Used by the FPGA to talk to the
// RC522 card reader directly when it has taken over from a failed ESP32.
`timescale 1ns/1ps
module spi_master #(parameter int DIV = 25) (       // SCK = clk / (2*DIV): 100 MHz / 50 = 2 MHz
  input  logic       clk, rst_n, start,
  input  logic [7:0] tx,
  output logic [7:0] rx,
  output logic       busy, done,
  output logic       sck, mosi,
  input  logic       miso
);
  logic [7:0]  sh, rsh;
  logic [2:0]  bitc;
  logic [15:0] cnt;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin sh <= '0; rsh <= '0; rx <= '0; bitc <= '0; cnt <= '0; busy <= 1'b0; done <= 1'b0; sck <= 1'b0; mosi <= 1'b0; end
    else begin
      done <= 1'b0;
      if (!busy) begin
        sck <= 1'b0;
        if (start) begin sh <= tx; mosi <= tx[7]; busy <= 1'b1; bitc <= '0; cnt <= '0; end
      end else if (cnt == 16'(DIV - 1)) begin
        cnt <= '0;
        if (!sck) begin sck <= 1'b1; rsh <= {rsh[6:0], miso}; end                 // rising edge: sample
        else begin                                                              // falling edge: next bit
          sck <= 1'b0;
          if (bitc == 3'd7) begin busy <= 1'b0; done <= 1'b1; rx <= rsh; end
          else begin bitc <= bitc + 1'b1; mosi <= sh[6]; sh <= {sh[6:0], 1'b0}; end
        end
      end else cnt <= cnt + 1'b1;
    end
  end
endmodule

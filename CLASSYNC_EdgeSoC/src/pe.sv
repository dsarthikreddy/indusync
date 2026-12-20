// pe.sv - one Processing Element of the systolic array: multiply-accumulate (acc += a * b),
// then pass 'a' to the right neighbour and 'b' to the neighbour below. Maps to one DSP48 slice.
`timescale 1ns/1ps
module pe (
  input  logic               clk, rst_n, clear, en,
  input  logic signed [7:0]  a_in, b_in,
  output logic signed [7:0]  a_out, b_out,
  output logic signed [31:0] acc
);
  logic signed [15:0] prod;
  assign prod = a_in * b_in;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)      begin acc <= '0; a_out <= '0; b_out <= '0; end
    else if (clear)  begin acc <= '0; a_out <= '0; b_out <= '0; end
    else if (en)     begin acc <= acc + 32'(prod); a_out <= a_in; b_out <= b_in; end
  end
endmodule

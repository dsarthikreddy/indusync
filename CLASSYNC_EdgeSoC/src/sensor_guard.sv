// sensor_guard.sv - STAGE 2: removes false alarms. A sensor change is accepted only if it stays the same for
// STABLE clock cycles (a 2 ms spike from a gas sensor or PIR flicker is ignored; real smoke is not).
`timescale 1ns/1ps
module sensor_guard #(
  parameter int N      = 3,              // number of digital sensors (flame, gas, motion ...)
  parameter logic [31:0] STABLE = 32'd5_000_000   // 50 ms at 100 MHz
)(
  input  logic         clk, rst_n,
  input  logic [N-1:0] raw,              // straight from the sensors (noisy)
  output logic [N-1:0] clean             // trustworthy values
);
  logic [N-1:0] s1, s2;                  // 2-flop synchronizers (sensors are not clocked)
  logic [31:0]  cnt [N];
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s1 <= '0; s2 <= '0; clean <= '0;
      for (int i = 0; i < N; i++) cnt[i] <= '0;
    end else begin
      s1 <= raw; s2 <= s1;
      for (int i = 0; i < N; i++) begin
        if (s2[i] == clean[i]) cnt[i] <= '0;                       // nothing changed
        else if (cnt[i] >= STABLE - 1) begin clean[i] <= s2[i]; cnt[i] <= '0; end
        else cnt[i] <= cnt[i] + 1'b1;                                // changed, but not long enough yet
      end
    end
  end
endmodule

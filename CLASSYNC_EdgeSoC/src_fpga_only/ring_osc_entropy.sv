// ring_osc_entropy.sv - REAL-FPGA ONLY noise source for trng.sv (NOT simulated: a free-running oscillator loop has no
// meaningful behaviour in an RTL simulator). Several 1-inverter ring oscillators run at slightly different speeds; their
// XOR is sampled by the system clock. Jitter makes the sampled bit unpredictable. Needs in the XDC:
//   set_property ALLOW_COMBINATORIAL_LOOPS TRUE [get_nets -hier -filter {NAME =~ *ro_*}]
// Its quality MUST be checked on the real board (the trng health tests will stop it if it is stuck or biased).
module ring_osc_entropy #(parameter int N = 7) (input logic clk, rst_n, output logic ent_bit, ent_valid);
  (* DONT_TOUCH = "true", KEEP = "true" *) logic [N-1:0] ro_;
  genvar i;
  generate for (i = 0; i < N; i++) begin : g_ro
    (* DONT_TOUCH = "true", KEEP = "true" *) LUT1 #(.INIT(2'b01)) u_inv (.O(ro_[i]), .I0(ro_[i]));    // inverter in a loop
  end endgenerate
  logic s1, s2; logic [1:0] div;
  always_ff @(posedge clk or negedge rst_n)
    if (!rst_n) begin s1 <= 1'b0; s2 <= 1'b0; div <= '0; ent_valid <= 1'b0; ent_bit <= 1'b0; end
    else begin s1 <= ^ro_; s2 <= s1; div <= div + 1'b1; ent_valid <= (div == 2'd3); if (div == 2'd3) ent_bit <= s2; end
endmodule

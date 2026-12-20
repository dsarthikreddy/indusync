// trng.sv - random-number generator: raw noise bits (ring oscillators on the real FPGA) -> continuous health tests
// (repetition-count and adaptive-proportion, in the style of NIST SP 800-90B) -> SHA-256 conditioning -> 256-bit pool.
// If the noise source fails (stuck, biased) it stops giving numbers and raises FAIL instead of giving weak ones.
// The cut-off values here are for this simulation; a real product must set them from an entropy assessment.
`timescale 1ns/1ps
module trng #(parameter int RCT_CUTOFF = 32, parameter int APT_WINDOW = 512, parameter int APT_CUTOFF = 400) (
  input  logic        clk, rst_n,
  input  logic        ent_bit, ent_valid,
  input  logic        take,                     // consume one 32-bit word
  output logic [31:0] word,
  output logic        ready, fail
);
  localparam logic [255:0] IV = 256'h6a09e667bb67ae853c6ef372a54ff53a510e527f9b05688c1f83d9ab5be0cd19;
  logic [255:0] raw, pool, h_out;
  logic [8:0]   nraw;
  logic [2:0]   widx;
  logic         prev, h_start, h_done, hashing;
  logic [15:0]  rct, apt_n, apt_c;
  logic         apt_ref;
  sha256_core u_sha (.clk, .rst_n, .start(h_start), .h_in(IV), .block({raw, 8'h80, 184'd0, 64'd256}), .h_out(h_out), .done(h_done));
  assign word = ready ? pool[255 - 32*int'(widx) -: 32] : 32'd0;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      raw <= '0; pool <= '0; nraw <= '0; widx <= '0; prev <= 1'b0; h_start <= 1'b0; hashing <= 1'b0; ready <= 1'b0; fail <= 1'b0;
      rct <= '0; apt_n <= '0; apt_c <= '0; apt_ref <= 1'b0;
    end else begin
      h_start <= 1'b0;
      if (ent_valid && !fail) begin
        // repetition count test
        if (ent_bit == prev) begin rct <= rct + 1'b1; if (int'(rct) + 1 >= RCT_CUTOFF) fail <= 1'b1; end else rct <= 16'd1;
        prev <= ent_bit;
        // adaptive proportion test
        if (apt_n == 0) begin apt_ref <= ent_bit; apt_c <= 16'd1; apt_n <= 16'd1; end
        else begin
          if (ent_bit == apt_ref) begin apt_c <= apt_c + 1'b1; if (int'(apt_c) + 1 >= APT_CUTOFF) fail <= 1'b1; end
          apt_n <= (int'(apt_n) + 1 >= APT_WINDOW) ? 16'd0 : apt_n + 1'b1;
        end
        if (!hashing && nraw < 9'd256) begin raw <= {raw[254:0], ent_bit}; nraw <= nraw + 1'b1; end
      end
      if (!hashing && nraw == 9'd256 && (!ready || (take && widx == 3'd7)) && !fail) begin h_start <= 1'b1; hashing <= 1'b1; end
      if (h_done) begin pool <= h_out; ready <= 1'b1; widx <= '0; nraw <= '0; hashing <= 1'b0; end
      else if (take && ready) begin
        if (widx == 3'd7) ready <= 1'b0; else widx <= widx + 1'b1;
      end
      if (fail) ready <= 1'b0;
    end
  end
endmodule

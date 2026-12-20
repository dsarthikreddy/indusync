// sha256_core.sv - one SHA-256 compression (one 512-bit block), 64 rounds, one round per clock.
// Part of: CLASSYNC 4.0 "QR Visitor Pass Verifier" (hardware version of the ESP32's HMAC-SHA-256 check).
`timescale 1ns/1ps
module sha256_core (
  input  logic         clk,
  input  logic         rst_n,
  input  logic         start,      // 1-clock pulse: begin hashing 'block' starting from chaining value 'h_in'
  input  logic [255:0] h_in,       // chaining value (IV for the first block)
  input  logic [511:0] block,      // 64 message bytes, byte 0 = block[511:504]
  output logic [255:0] h_out,      // result (valid when done = 1)
  output logic         done        // 1-clock pulse when h_out is ready
);
  function automatic logic [31:0] rotr(input logic [31:0] x, input int n);
    return (x >> n) | (x << (32 - n));
  endfunction

  function automatic logic [31:0] kc(input logic [5:0] i);   // SHA-256 round constants
    case (i)
      6'd0:  kc = 32'h428a2f98; 6'd1:  kc = 32'h71374491; 6'd2:  kc = 32'hb5c0fbcf; 6'd3:  kc = 32'he9b5dba5;
      6'd4:  kc = 32'h3956c25b; 6'd5:  kc = 32'h59f111f1; 6'd6:  kc = 32'h923f82a4; 6'd7:  kc = 32'hab1c5ed5;
      6'd8:  kc = 32'hd807aa98; 6'd9:  kc = 32'h12835b01; 6'd10: kc = 32'h243185be; 6'd11: kc = 32'h550c7dc3;
      6'd12: kc = 32'h72be5d74; 6'd13: kc = 32'h80deb1fe; 6'd14: kc = 32'h9bdc06a7; 6'd15: kc = 32'hc19bf174;
      6'd16: kc = 32'he49b69c1; 6'd17: kc = 32'hefbe4786; 6'd18: kc = 32'h0fc19dc6; 6'd19: kc = 32'h240ca1cc;
      6'd20: kc = 32'h2de92c6f; 6'd21: kc = 32'h4a7484aa; 6'd22: kc = 32'h5cb0a9dc; 6'd23: kc = 32'h76f988da;
      6'd24: kc = 32'h983e5152; 6'd25: kc = 32'ha831c66d; 6'd26: kc = 32'hb00327c8; 6'd27: kc = 32'hbf597fc7;
      6'd28: kc = 32'hc6e00bf3; 6'd29: kc = 32'hd5a79147; 6'd30: kc = 32'h06ca6351; 6'd31: kc = 32'h14292967;
      6'd32: kc = 32'h27b70a85; 6'd33: kc = 32'h2e1b2138; 6'd34: kc = 32'h4d2c6dfc; 6'd35: kc = 32'h53380d13;
      6'd36: kc = 32'h650a7354; 6'd37: kc = 32'h766a0abb; 6'd38: kc = 32'h81c2c92e; 6'd39: kc = 32'h92722c85;
      6'd40: kc = 32'ha2bfe8a1; 6'd41: kc = 32'ha81a664b; 6'd42: kc = 32'hc24b8b70; 6'd43: kc = 32'hc76c51a3;
      6'd44: kc = 32'hd192e819; 6'd45: kc = 32'hd6990624; 6'd46: kc = 32'hf40e3585; 6'd47: kc = 32'h106aa070;
      6'd48: kc = 32'h19a4c116; 6'd49: kc = 32'h1e376c08; 6'd50: kc = 32'h2748774c; 6'd51: kc = 32'h34b0bcb5;
      6'd52: kc = 32'h391c0cb3; 6'd53: kc = 32'h4ed8aa4a; 6'd54: kc = 32'h5b9cca4f; 6'd55: kc = 32'h682e6ff3;
      6'd56: kc = 32'h748f82ee; 6'd57: kc = 32'h78a5636f; 6'd58: kc = 32'h84c87814; 6'd59: kc = 32'h8cc70208;
      6'd60: kc = 32'h90befffa; 6'd61: kc = 32'ha4506ceb; 6'd62: kc = 32'hbef9a3f7; default: kc = 32'hc67178f2;
    endcase
  endfunction

  typedef enum logic [1:0] {IDLE, RUN, FINISH} state_t;
  state_t st;
  logic [31:0] a, b, c, d, e, f, g, h;
  logic [31:0] w [0:15];               // sliding window: w[0] = W[t]
  logic [255:0] h_keep;
  logic [5:0]  t;

  // one round (combinational)
  logic [31:0] s1, ch, temp1, s0, maj, temp2, w_new;
  always_comb begin
    s1    = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
    ch    = (e & f) ^ (~e & g);
    temp1 = h + s1 + ch + kc(t) + w[0];
    s0    = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
    maj   = (a & b) ^ (a & c) ^ (b & c);
    temp2 = s0 + maj;
    w_new = (rotr(w[14], 17) ^ rotr(w[14], 19) ^ (w[14] >> 10)) + w[9] +
            (rotr(w[1], 7) ^ rotr(w[1], 18) ^ (w[1] >> 3)) + w[0];
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st <= IDLE; done <= 1'b0; t <= '0; h_out <= '0; h_keep <= '0;
      {a, b, c, d, e, f, g, h} <= '0;
      for (int i = 0; i < 16; i++) w[i] <= '0;
    end else begin
      done <= 1'b0;
      case (st)
        IDLE: if (start) begin
          h_keep <= h_in;
          {a, b, c, d, e, f, g, h} <= h_in;
          for (int i = 0; i < 16; i++) w[i] <= block[511 - 32*i -: 32];
          t  <= '0;
          st <= RUN;
        end
        RUN: begin
          h <= g; g <= f; f <= e; e <= d + temp1;
          d <= c; c <= b; b <= a; a <= temp1 + temp2;
          for (int i = 0; i < 15; i++) w[i] <= w[i + 1];
          w[15] <= w_new;
          t <= t + 1'b1;
          if (t == 6'd63) st <= FINISH;
        end
        FINISH: begin
          h_out <= {h_keep[255:224] + a, h_keep[223:192] + b, h_keep[191:160] + c, h_keep[159:128] + d,
                    h_keep[127:96]  + e, h_keep[95:64]   + f, h_keep[63:32]   + g, h_keep[31:0]    + h};
          done <= 1'b1;
          st   <= IDLE;
        end
        default: st <= IDLE;
      endcase
    end
  end
endmodule

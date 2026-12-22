// hmac_sha256.sv - HMAC-SHA-256 for keys up to 64 bytes and messages up to 55 bytes (4 compressions).
// This is exactly the check the ESP32 does for visitor QR passes (make_pass.py: HMAC-SHA256, first 12 hex chars).
`timescale 1ns/1ps
module hmac_sha256 #(
  parameter int MAXMSG = 55,                      // single-block inner message (55 bytes + padding)
  parameter bit HOLD_KEY_AT_SOURCE = 0             // caller holds key stable until done
)(
  input  logic                clk,
  input  logic                rst_n,
  input  logic                start,              // 1-clock pulse
  input  logic [511:0]        key,                // key bytes, byte 0 = key[511:504], zero padded (length <= 64)
  input  logic [MAXMSG*8-1:0] msg,                // message bytes, byte 0 = msg[MAXMSG*8-1 -: 8]
  input  logic [5:0]          msg_len,            // 0 .. 55
  output logic [255:0]        mac,
  output logic                done
);
  localparam logic [255:0] IV = 256'h6a09e667bb67ae853c6ef372a54ff53a510e527f9b05688c1f83d9ab5be0cd19;

  logic [511:0]        key_q;
  logic [MAXMSG*8-1:0] msg_q;
  logic [5:0]          len_q;
  logic [255:0]        inner, chain;
  logic [1:0]          phase;
  logic                busy;

  logic         core_start, core_done;
  logic [255:0] core_hin, core_hout;
  logic [511:0] core_blk;
  sha256_core u_core (.clk, .rst_n, .start(core_start), .h_in(core_hin), .block(core_blk), .h_out(core_hout), .done(core_done));

  // inner message block: msg || 0x80 || 0... || length in bits of (64-byte key block + msg)
  logic [511:0] blk_msg;
  logic [63:0]  bitlen;
  always_comb begin
    bitlen = (64'd64 + {58'd0, len_q}) << 3;
    for (int i = 0; i < 56; i++) begin
      if (i < MAXMSG && i < int'(len_q)) blk_msg[511 - 8*i -: 8] = msg_q[MAXMSG*8 - 1 - 8*i -: 8];
      else if (i == int'(len_q))         blk_msg[511 - 8*i -: 8] = 8'h80;
      else                         blk_msg[511 - 8*i -: 8] = 8'h00;
    end
    blk_msg[63:0] = bitlen;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy <= 1'b0; done <= 1'b0; phase <= '0; core_start <= 1'b0;
      core_hin <= '0; core_blk <= '0; mac <= '0; inner <= '0; chain <= '0;
      key_q <= '0; msg_q <= '0; len_q <= '0;
    end else begin
      done <= 1'b0;
      core_start <= 1'b0;
      if (start && !busy) begin                      // phase 0: H(IV, key ^ ipad)
        if (!HOLD_KEY_AT_SOURCE) key_q <= key;
        msg_q <= msg; len_q <= msg_len;
        core_hin <= IV; core_blk <= key ^ {64{8'h36}}; core_start <= 1'b1;
        phase <= 2'd0; busy <= 1'b1;
      end else if (busy && core_done) begin
        case (phase)
          2'd0: begin chain <= core_hout; core_hin <= core_hout; core_blk <= blk_msg; core_start <= 1'b1; phase <= 2'd1; end
        2'd1: begin inner <= core_hout; core_hin <= IV;
                    core_blk <= (HOLD_KEY_AT_SOURCE ? key : key_q) ^ {64{8'h5c}};
                    core_start <= 1'b1; phase <= 2'd2; end
          2'd2: begin chain <= core_hout; core_hin <= core_hout;
                      core_blk <= {inner, 8'h80, 184'd0, 64'd768}; core_start <= 1'b1; phase <= 2'd3; end
          default: begin mac <= core_hout; done <= 1'b1; busy <= 1'b0; end
        endcase
      end
    end
  end
endmodule

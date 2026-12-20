// secure_boot.sv - at power-up, before the AI is allowed to run: hash the factory AI model stored in the chip (ROM)
// with SHA-256 and compare with the golden fingerprint. Match -> load it into the Mini-TPU (the AI works even if the
// ESP32 never starts). Mismatch (corrupted / altered image) -> do NOT load; AI stays off until a signed model arrives.
// (FPGA bitstream authentication itself is done by the FPGA vendor's configuration logic, not by this module.)
`timescale 1ns/1ps
module secure_boot #(
  parameter logic [287:0] ROM    = 288'h00020001000200000003000000000200000001010000fb04000001000000020028c4b09c,   // 32 weights + 4 biases
  parameter logic [255:0] GOLDEN = 256'h6aa22ebb15c63799e77ab4ef16cda4443201b12cb074b5c32ae7c09786b0981b
)(
  input  logic       clk, rst_n,
  input  logic       inj_flip,                  // test only: corrupt one bit of the image
  output logic       boot_done, boot_ok,
  output logic       w_we, b_we,
  output logic [4:0] idx,
  output logic [7:0] data
);
  localparam logic [255:0] IV = 256'h6a09e667bb67ae853c6ef372a54ff53a510e527f9b05688c1f83d9ab5be0cd19;
  logic [287:0] img;
  logic         h_start, h_done;
  logic [255:0] h_out;
  logic [5:0]   i;
  typedef enum logic [1:0] {S_HASH, S_WAIT, S_LOAD, S_DONE} st_t;
  st_t st;
  assign img = ROM ^ {inj_flip, 287'd0};
  sha256_core u_sha (.clk, .rst_n, .start(h_start), .h_in(IV), .block({img, 8'h80, 152'd0, 64'd288}), .h_out(h_out), .done(h_done));
  assign w_we = (st == S_LOAD) && (i < 6'd32);
  assign b_we = (st == S_LOAD) && (i >= 6'd32);
  assign idx  = (i < 6'd32) ? i[4:0] : 5'(i - 6'd32);
  assign data = img[287 - 8*int'(i) -: 8];
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin st <= S_HASH; i <= '0; h_start <= 1'b0; boot_done <= 1'b0; boot_ok <= 1'b0; end
    else begin
      h_start <= 1'b0;
      case (st)
        S_HASH: begin h_start <= 1'b1; st <= S_WAIT; end
        S_WAIT: if (h_done) begin
                  if (h_out == GOLDEN) begin st <= S_LOAD; i <= '0; end
                  else begin st <= S_DONE; boot_done <= 1'b1; boot_ok <= 1'b0; end
                end
        S_LOAD: begin i <= i + 1'b1; if (i == 6'd35) begin st <= S_DONE; boot_done <= 1'b1; boot_ok <= 1'b1; end end
        default: ;
      endcase
    end
  end
endmodule

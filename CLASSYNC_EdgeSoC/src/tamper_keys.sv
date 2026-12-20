// tamper_keys.sv - key store + tamper guard (a small "hardware security module").
// Holds the 256-bit signing key. If the box is opened (case switch) or the supply is glitched (brown-out comparator),
// the key is ERASED at once: stolen hardware cannot be used to sign commands. Door safety keeps working.
// A new key can be written only with the physical service jumper fitted (someone present at the box).
`timescale 1ns/1ps
module tamper_keys #(parameter logic [255:0] FACTORY_KEY = 256'h0) (
  input  logic         clk, rst_n,
  input  logic         case_open, supply_glitch, service,
  input  logic         key_wr, key_commit,
  input  logic [2:0]   key_idx,
  input  logic [31:0]  key_word,
  output logic         key_valid, tamper,
  output logic [255:0] key,
  output logic         ev_tamper,
  output logic [15:0]  tamper_cnt
);
  logic [1:0] c_s, g_s;
  logic [255:0] stage;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      c_s <= '0; g_s <= '0; key <= FACTORY_KEY; key_valid <= (FACTORY_KEY != 0); tamper <= 1'b0; ev_tamper <= 1'b0;
      tamper_cnt <= '0; stage <= '0;
    end else begin
      c_s <= {c_s[0], case_open}; g_s <= {g_s[0], supply_glitch}; ev_tamper <= 1'b0;
      if ((c_s[1] || g_s[1]) && !tamper) begin
        key <= '0; key_valid <= 1'b0; tamper <= 1'b1; ev_tamper <= 1'b1; tamper_cnt <= tamper_cnt + 1'b1; stage <= '0;
      end else if (service) begin
        if (key_wr) stage[255 - 32*int'(key_idx) -: 32] <= key_word;
        if (key_commit && !c_s[1] && !g_s[1]) begin key <= stage; key_valid <= (stage != 0); tamper <= 1'b0; end
      end
    end
  end
endmodule

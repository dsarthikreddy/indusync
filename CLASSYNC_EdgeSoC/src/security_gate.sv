// security_gate.sv - "nobody gives orders without a valid signature".
// Sits between the scheduler and the DMA. Protected commands (register writes, AI weights, AI biases) are executed only
// if the ESP32 sent an AUTH ticket just before them:  tag = first 8 bytes of
//     HMAC-SHA256(key, session_id | counter | type | seq | payload)
// - wrong/missing tag      -> rejected (NAK), slot freed, nothing written      (fake commands, fake AI models)
// - counter not increasing -> rejected as a REPLAY                            (recorded commands played back)
// - session_id is random per power-up -> tickets from before a reboot are useless
// Service mode (physical jumper on the board) bypasses the check so a technician can re-provision a key.
`timescale 1ns/1ps
module security_gate import edgesoc_pkg::*; (
  input  logic         clk, rst_n,
  input  logic         in_valid,
  input  desc_t        in_desc,
  output logic         in_ready,
  output logic         out_valid,
  output desc_t        out_desc,
  input  logic         out_ready,
  output logic [2:0]   rd_slot,
  output logic [4:0]   rd_idx,
  input  logic [7:0]   rd_data,
  output logic         free_c,
  output logic [2:0]   free_c_slot,
  input  logic         enforce, service_mode, key_valid, session_ready,
  input  logic [255:0] key,
  input  logic [31:0]  session,
  output logic         nak_valid,
  output logic [7:0]   nak_seq,
  input  logic         nak_ready,
  output logic         ev_ok, ev_fail, ev_replay,
  output logic [31:0]  last_ctr
);
  typedef enum logic [2:0] {IDLE, RD_AUTH, RD_PAY, HASH, WAITH, PASS, REJECT} st_t;
  st_t st;
  desc_t d;
  logic [5:0]  cnt;
  logic [31:0] t_ctr;
  logic [63:0] t_tag;
  logic        t_valid;
  logic [7:0]  msgb [55];
  logic [439:0] msg;
  logic        h_start, h_done;
  logic [255:0] mac;
  logic        prot, pass_now;

  assign prot     = (in_desc.ptype == T_REG_WR) || (in_desc.ptype == T_WEIGHT) || (in_desc.ptype == T_BIAS);
  assign pass_now = (st == IDLE) && in_valid && (in_desc.ptype != T_AUTH) && !(prot && enforce && !service_mode);
  assign out_valid = pass_now || (st == PASS);
  assign out_desc  = (st == PASS) ? d : in_desc;
  assign in_ready  = (st == IDLE) && (pass_now ? out_ready : 1'b1);
  assign rd_slot   = d.slot;
  assign rd_idx    = cnt[4:0];
  assign nak_valid = (st == REJECT);
  assign nak_seq   = d.seq;
  always_comb for (int i = 0; i < 55; i++) msg[439 - 8*i -: 8] = msgb[i];

  hmac_sha256 #(.MAXMSG(55)) u_hmac (.clk, .rst_n, .start(h_start), .key({key, 256'd0}), .msg(msg),
                                     .msg_len(6'd10 + d.len), .mac(mac), .done(h_done));

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st <= IDLE; d <= '0; cnt <= '0; t_ctr <= '0; t_tag <= '0; t_valid <= 1'b0; last_ctr <= '0; h_start <= 1'b0;
      free_c <= 1'b0; free_c_slot <= '0; {ev_ok, ev_fail, ev_replay} <= '0;
      for (int i = 0; i < 55; i++) msgb[i] <= 8'h00;
    end else begin
      h_start <= 1'b0; free_c <= 1'b0; {ev_ok, ev_fail, ev_replay} <= '0;
      case (st)
        IDLE: if (in_valid && in_ready && !pass_now) begin
          d <= in_desc; cnt <= '0;
          if (in_desc.ptype == T_AUTH) st <= RD_AUTH;
          else if (!t_valid || !key_valid || !session_ready) begin ev_fail <= 1'b1; st <= REJECT; free_c <= 1'b1; free_c_slot <= in_desc.slot; end
          else if (t_ctr <= last_ctr) begin ev_replay <= 1'b1; t_valid <= 1'b0; st <= REJECT; free_c <= 1'b1; free_c_slot <= in_desc.slot; end
          else begin
            msgb[0] <= session[31:24]; msgb[1] <= session[23:16]; msgb[2] <= session[15:8]; msgb[3] <= session[7:0];
            msgb[4] <= t_ctr[31:24];   msgb[5] <= t_ctr[23:16];   msgb[6] <= t_ctr[15:8];   msgb[7] <= t_ctr[7:0];
            msgb[8] <= {4'd0, in_desc.ptype}; msgb[9] <= in_desc.seq;
            st <= (in_desc.len == 0) ? HASH : RD_PAY;
          end
        end
        RD_AUTH: begin
          if (cnt < 6'd4) t_ctr <= {t_ctr[23:0], rd_data}; else t_tag <= {t_tag[55:0], rd_data};
          cnt <= cnt + 1'b1;
          if (cnt == 6'd11) begin t_valid <= 1'b1; free_c <= 1'b1; free_c_slot <= d.slot; st <= IDLE; end
        end
        RD_PAY: begin
          msgb[10 + int'(cnt)] <= rd_data; cnt <= cnt + 1'b1;
          if (cnt == d.len - 1'b1) st <= HASH;
        end
        HASH:  begin h_start <= 1'b1; st <= WAITH; end
        WAITH: if (h_done) begin
          t_valid <= 1'b0;                                           // a ticket is used once, pass or fail
          if (mac[255:192] == t_tag) begin last_ctr <= t_ctr; ev_ok <= 1'b1; st <= PASS; end
          else begin ev_fail <= 1'b1; st <= REJECT; free_c <= 1'b1; free_c_slot <= d.slot; end
        end
        PASS:   if (out_ready) st <= IDLE;
        REJECT: if (nak_ready) st <= IDLE;
        default: st <= IDLE;
      endcase
    end
  end
endmodule

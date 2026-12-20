// hss_link.sv - reliable high-speed serial link layer between a host CPU and the FPGA (modelled on the PCIe Data Link
// Layer): every packet gets a 12-bit sequence number and a CRC-32 (LCRC); the receiver answers ACK or NAK (small DLLPs);
// unacknowledged packets stay in a replay buffer and are re-sent after a NAK or a timeout, so data arrives exactly once
// and in order even when the lane corrupts bytes. The lane is abstract 9-bit symbols {k, byte} (as after 8b/10b
// decoding); the electrical SERDES/PHY is NOT modelled.
`timescale 1ns/1ps
module hss_link #(parameter int SLOTS = 4, parameter int MAXB = 48, parameter logic [31:0] REPLAY_T = 32'd2000) (
  input  logic       clk, rst_n,
  input  logic [7:0] s_tdata, input logic s_tvalid, s_tlast, output logic s_tready,     // packets to send
  output logic [7:0] m_tdata, output logic m_tvalid, m_tlast,                          // packets received (in order)
  output logic [8:0] lane_tx, input logic [8:0] lane_rx,
  output logic       link_up,                                                            // peer heard recently
  output logic [15:0] replays, naks_sent, crc_errs
);
  localparam logic [8:0] K_IDL = 9'h1BC, K_STP = 9'h1FB, K_END = 9'h1FD, K_SDP = 9'h15C;
  function automatic logic [31:0] crc_b(input logic [31:0] c, input logic [7:0] d);
    logic [31:0] x; x = c ^ {24'd0, d};
    for (int i = 0; i < 8; i++) x = x[0] ? ((x >> 1) ^ 32'hEDB88320) : (x >> 1);
    return x;
  endfunction
  localparam int SW = $clog2(SLOTS);
  // ---------- replay buffer ----------
  logic [7:0] rbuf [SLOTS * MAXB]; logic [5:0] rlen [SLOTS]; logic [11:0] rseq [SLOTS];
  logic [SW:0] head, tail, sendp; logic [11:0] next_seq; logic [5:0] wi;
  logic accepting;
  // ---------- DLLP to send ----------
  logic dllp_pend, dllp_nak; logic [11:0] dllp_seq;
  // ---------- TX ----------
  typedef enum logic [2:0] {X_IDLE, X_PKT, X_CRC, X_END, X_DLLP} xst_t;
  xst_t xs; logic [5:0] xi; logic [31:0] xcrc; logic [2:0] di; logic [7:0] dll [4];
  logic [SW-1:0] sslot;
  assign sslot = sendp[SW-1:0];
  assign s_tready = accepting;
  always_comb begin
    lane_tx = K_IDL;
    case (xs)
      X_PKT:  lane_tx = (xi == 0) ? K_STP : (xi == 1) ? {1'b0, 4'd0, rseq[sslot][11:8]} : (xi == 2) ? {1'b0, rseq[sslot][7:0]}
                        : {1'b0, rbuf[int'(sslot) * MAXB + int'(xi) - 3]};
      X_CRC:  lane_tx = {1'b0, 8'(~xcrc >> (8 * int'(xi)))};
      X_END:  lane_tx = K_END;
      X_DLLP: lane_tx = (di == 0) ? K_SDP : (di == 5) ? K_END : {1'b0, dll[di - 1]};
      default: ;
    endcase
  end
  // ---------- RX ----------
  logic [7:0] pb [MAXB + 8]; logic [6:0] pn; logic in_pkt, in_dllp; logic [11:0] exp_seq; logic [31:0] pcrc;
  logic [5:0] oi, olen; logic outing; logic [31:0] quiet, rt, ka;
  logic [7:0] delivery [MAXB];
  assign m_tdata  = delivery[oi];
  assign m_tvalid = outing;
  assign m_tlast  = outing && (oi == olen - 1'b1);
  assign link_up  = (quiet < 32'd5000);
  logic [11:0] ack_s; logic ack_in, nak_in;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      head <= '0; tail <= '0; sendp <= '0; next_seq <= '0; wi <= '0; accepting <= 1'b0;
      dllp_pend <= 1'b0; dllp_nak <= 1'b0; dllp_seq <= '0; xs <= X_IDLE; xi <= '0; xcrc <= '1; di <= '0;
      pn <= '0; in_pkt <= 1'b0; in_dllp <= 1'b0; exp_seq <= '0; pcrc <= '1; oi <= '0; olen <= '0; outing <= 1'b0;
      quiet <= 32'hFFFF; rt <= '0; ka <= '0; replays <= '0; naks_sent <= '0; crc_errs <= '0; ack_in <= 1'b0; nak_in <= 1'b0; ack_s <= '0;
      for (int i = 0; i < 4; i++) dll[i] <= '0;
      for (int i = 0; i < SLOTS; i++) begin rlen[i] <= '0; rseq[i] <= '0; end
    end else begin
      ack_in <= 1'b0; nak_in <= 1'b0;
      // keep-alive: an ACK of what we already have, every 2000 quiet clocks, so the peer knows we are alive
      ka <= (xs != X_IDLE) ? 32'd0 : ka + 1;
      if (ka >= 32'd2000 && !dllp_pend && xs == X_IDLE) begin dllp_pend <= 1'b1; dllp_nak <= 1'b0; dllp_seq <= exp_seq - 1'b1; ka <= '0; end
      // ---- accept a user packet into a free replay slot (store and forward) ----
      if (!accepting && s_tvalid && (tail - head) != (SW+1)'(SLOTS)) begin accepting <= 1'b1; wi <= '0; end
      if (accepting && s_tvalid) begin
        if (wi < 6'(MAXB)) rbuf[int'(tail[SW-1:0]) * MAXB + int'(wi)] <= s_tdata;
        wi <= wi + 1'b1;
        if (s_tlast) begin accepting <= 1'b0; rlen[tail[SW-1:0]] <= wi + 1'b1; rseq[tail[SW-1:0]] <= next_seq; next_seq <= next_seq + 1'b1; tail <= tail + 1'b1; end
      end
      // ---- transmitter ----
      case (xs)
        X_IDLE: if (dllp_pend) begin
                  xs <= X_DLLP; di <= '0; dllp_pend <= 1'b0;
                  dll[0] <= dllp_nak ? 8'h10 : 8'h00; dll[1] <= {4'd0, dllp_seq[11:8]}; dll[2] <= dllp_seq[7:0];
                  dll[3] <= (dllp_nak ? 8'h10 : 8'h00) ^ {4'd0, dllp_seq[11:8]} ^ dllp_seq[7:0] ^ 8'h5A;
                end else if (sendp != tail) begin xs <= X_PKT; xi <= '0; xcrc <= '1; end
        X_PKT:  begin
                  if (xi >= 1) xcrc <= crc_b(xcrc, lane_tx[7:0]);
                  xi <= xi + 1'b1;
                  if (xi == 6'd2 + rlen[sslot]) begin xs <= X_CRC; xi <= '0; end
                end
        X_CRC:  begin xi <= xi + 1'b1; if (xi == 6'd3) xs <= X_END; end
        X_END:  begin xs <= X_IDLE; sendp <= sendp + 1'b1; end
        X_DLLP: begin di <= di + 1'b1; if (di == 3'd5) xs <= X_IDLE; end
        default: xs <= X_IDLE;
      endcase
      // ---- receiver ----
      quiet <= (lane_rx != K_IDL) ? 32'd0 : ((quiet == 32'hFFFF_FFFF) ? quiet : quiet + 1);
      if (lane_rx == K_STP) begin in_pkt <= 1'b1; in_dllp <= 1'b0; pn <= '0; pcrc <= '1; end
      else if (lane_rx == K_SDP) begin in_dllp <= 1'b1; in_pkt <= 1'b0; pn <= '0; end
      else if (lane_rx == K_END) begin
        if (in_pkt) begin                                            // TLP finished: check LCRC + sequence
          in_pkt <= 1'b0;
          if (pn >= 7'd7 && pcrc == 32'hDEBB20E3 && !outing) begin
            if ({pb[0][3:0], pb[1]} == exp_seq) begin
              for (int i = 0; i < MAXB; i++)
                if (i < int'(pn) - 6) delivery[i] <= pb[i + 2];
              exp_seq <= exp_seq + 1'b1; outing <= 1'b1; oi <= '0; olen <= 6'(pn - 7'd6);
              dllp_pend <= 1'b1; dllp_nak <= 1'b0; dllp_seq <= exp_seq;
            end else begin dllp_pend <= 1'b1; dllp_nak <= 1'b0; dllp_seq <= exp_seq - 1'b1; end    // duplicate: re-ACK
          end else begin
            crc_errs <= crc_errs + 1'b1; naks_sent <= naks_sent + 1'b1;
            dllp_pend <= 1'b1; dllp_nak <= 1'b1; dllp_seq <= exp_seq - 1'b1;                       // ask for a replay
          end
        end else if (in_dllp) begin
          in_dllp <= 1'b0;
          if (pn == 7'd4 && (pb[0] ^ pb[1] ^ pb[2] ^ 8'h5A) == pb[3]) begin ack_s <= {pb[1][3:0], pb[2]}; ack_in <= (pb[0] == 8'h00); nak_in <= (pb[0] == 8'h10); end
        end
      end else if ((in_pkt || in_dllp) && !lane_rx[8]) begin
        if (pn < 7'(MAXB + 8)) pb[6'(pn)] <= lane_rx[7:0];
        pn <= pn + 1'b1;
        if (in_pkt) pcrc <= crc_b(pcrc, lane_rx[7:0]);
      end
      if (outing) begin if (oi == olen - 1'b1) outing <= 1'b0; oi <= oi + 1'b1; end
      // ---- ACK / NAK / replay timer ----
      if (ack_in || nak_in) begin
        rt <= '0;
        if (head != tail && $signed(ack_s - rseq[head[SW-1:0]]) >= 0) head <= head + 1'b1;   // free acknowledged slots (one per DLLP)
        if (nak_in && xs == X_IDLE) begin sendp <= (head != tail && $signed(ack_s - rseq[head[SW-1:0]]) >= 0) ? head + 1'b1 : head; replays <= replays + 1'b1; end
      end else if (head != sendp) begin
        rt <= rt + 1;
        if (rt >= REPLAY_T && xs == X_IDLE) begin sendp <= head; rt <= '0; replays <= replays + 1'b1; end   // no answer: replay
      end else rt <= '0;
    end
  end
endmodule

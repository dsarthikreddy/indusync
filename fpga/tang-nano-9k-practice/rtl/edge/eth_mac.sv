// eth_mac.sv - Ethernet MAC (byte-wide GMII-style interface to an external PHY chip): wired backup uplink.
// TX: preamble + SFD + destination/source MAC + EtherType + payload (padded to 46) + CRC-32 FCS + inter-frame gap.
// RX: finds SFD, checks the CRC-32 (residue method), keeps only frames for our MAC (or broadcast) with our EtherType,
// then streams the payload out. The PHY itself (analog line driver) is an external chip, not part of this design.
`timescale 1ns/1ps
module eth_mac #(
  parameter logic [47:0] MY_MAC  = 48'h02_00_5E_00_00_01,   // locally administered address
  parameter logic [47:0] GW_MAC  = 48'h02_00_5E_00_00_FE,   // gateway
  parameter logic [15:0] ETYPE   = 16'h88B5                 // IEEE local experimental EtherType
)(
  input  logic       clk, rst_n,
  input  logic [7:0] s_tdata, input logic s_tvalid, s_tlast, output logic s_tready,     // payload to send
  output logic [7:0] txd, output logic tx_en,
  input  logic [7:0] rxd, input logic rx_dv,
  output logic [7:0] m_tdata, output logic m_tvalid, m_tlast,                          // payload received
  output logic [15:0] rx_good, rx_bad
);
  function automatic logic [31:0] crc_b(input logic [31:0] c, input logic [7:0] d);
    logic [31:0] x; x = c ^ {24'd0, d};
    for (int i = 0; i < 8; i++) x = x[0] ? ((x >> 1) ^ 32'hEDB88320) : (x >> 1);
    return x;
  endfunction
  // ---------------- TX ----------------
  typedef enum logic [2:0] {T_IDLE, T_PRE, T_HDR, T_PAY, T_PAD, T_FCS, T_IFG} tst_t;
  tst_t ts; logic [6:0] tc; logic [31:0] tcrc; logic [111:0] hdr; logic [7:0] tb;
  assign hdr = {GW_MAC, MY_MAC, ETYPE};
  assign s_tready = (ts == T_PAY);
  always_comb begin
    case (ts)
      T_PRE: tb = (tc == 7'd7) ? 8'hD5 : 8'h55;
      T_HDR: tb = hdr[111 - 8*int'(tc) -: 8];
      T_PAY: tb = s_tdata;
      T_FCS: tb = 8'(~tcrc >> (8 * int'(tc)));
      default: tb = 8'h00;
    endcase
  end
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin ts <= T_IDLE; tc <= '0; tcrc <= '1; txd <= '0; tx_en <= 1'b0; end
    else begin
      tx_en <= (ts == T_PRE || ts == T_HDR || (ts == T_PAY && s_tvalid) || ts == T_PAD || ts == T_FCS);
      txd <= tb;
      case (ts)
        T_IDLE: if (s_tvalid) begin ts <= T_PRE; tc <= '0; end
        T_PRE:  begin tc <= tc + 1'b1; if (tc == 7'd7) begin ts <= T_HDR; tc <= '0; tcrc <= '1; end end
        T_HDR:  begin tcrc <= crc_b(tcrc, tb); tc <= tc + 1'b1; if (tc == 7'd13) begin ts <= T_PAY; tc <= '0; end end
        T_PAY:  if (s_tvalid) begin
                  tcrc <= crc_b(tcrc, tb); tc <= tc + 1'b1;
                  if (s_tlast) begin ts <= (tc + 1'b1 < 7'd46) ? T_PAD : T_FCS; if (tc + 1'b1 >= 7'd46) tc <= '0; end
                end
        T_PAD:  begin tcrc <= crc_b(tcrc, 8'h00); tc <= tc + 1'b1; if (tc == 7'd45) begin ts <= T_FCS; tc <= '0; end end
        T_FCS:  begin tc <= tc + 1'b1; if (tc == 7'd3) begin ts <= T_IFG; tc <= '0; end end
        T_IFG:  begin tc <= tc + 1'b1; if (tc == 7'd11) ts <= T_IDLE; end
        default: ts <= T_IDLE;
      endcase
    end
  end
  // ---------------- RX ----------------
  logic [7:0] rb [128]; logic [7:0] rn, ro, rend; logic in_frame, sfd, outing, dv_q; logic [31:0] rcrc;
  assign m_tdata  = rb[ro[6:0]];
  assign m_tvalid = outing;
  assign m_tlast  = outing && (ro == rend);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin rn <= '0; ro <= '0; rend <= '0; in_frame <= 1'b0; sfd <= 1'b0; outing <= 1'b0; dv_q <= 1'b0; rcrc <= '1; rx_good <= '0; rx_bad <= '0; end
    else begin
      dv_q <= rx_dv;
      if (rx_dv && !in_frame) begin if (rxd == 8'hD5) begin in_frame <= 1'b1; rn <= '0; rcrc <= '1; end end
      else if (rx_dv && in_frame) begin if (rn != 8'd128) begin rb[rn[6:0]] <= rxd; rn <= rn + 1'b1; end rcrc <= crc_b(rcrc, rxd); end
      if (!rx_dv && dv_q && in_frame) begin                          // end of frame: check and filter
        in_frame <= 1'b0;
        if (rcrc == 32'hDEBB20E3 && rn >= 8'd64 && rn < 8'd128 &&
            ({rb[0], rb[1], rb[2], rb[3], rb[4], rb[5]} == MY_MAC || {rb[0], rb[1], rb[2], rb[3], rb[4], rb[5]} == 48'hFFFF_FFFF_FFFF) &&
            {rb[12], rb[13]} == ETYPE) begin
          rx_good <= rx_good + 1'b1; outing <= 1'b1; ro <= 8'd14; rend <= rn - 8'd5;
        end else if (rcrc != 32'hDEBB20E3) rx_bad <= rx_bad + 1'b1;
      end
      if (outing) begin if (ro == rend) outing <= 1'b0; ro <= ro + 1'b1; end
    end
  end
endmodule

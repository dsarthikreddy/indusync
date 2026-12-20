// tx_framer.sv - builds packets going back to the ESP32 (same format, with CRC-8) from three sources.
// Order of importance: AI results > command answers > room events.
`timescale 1ns/1ps
module tx_framer import edgesoc_pkg::*; (
  input  logic        clk, rst_n,
  input  logic        res_valid,                   // AI result waiting
  input  logic [7:0]  res_seq,
  input  logic [1:0]  res_class,
  input  logic [31:0] res_score,
  output logic        res_ready,
  input  logic        rsp_valid,                   // command answer waiting
  input  logic [3:0]  rsp_type,
  input  logic [7:0]  rsp_seq,
  input  logic [31:0] rsp_data,
  output logic        rsp_ready,
  input  logic        evt_valid,                   // room event waiting
  input  logic [7:0]  evt_code,
  output logic        evt_ready,
  output logic [7:0]  m_tdata,
  output logic        m_tvalid, m_tlast,
  input  logic        m_tready
);
  logic [7:0] fr [10];
  logic [3:0] n, i;
  logic       sending;
  logic [7:0] evt_seq;
  logic [7:0] nf [10];
  logic [3:0] nn;
  logic [1:0] src;                                  // 1 result, 2 response, 3 event
  logic [7:0] c;
  always_comb begin
    for (int k = 0; k < 10; k++) nf[k] = 8'h00;
    nn = 4'd0; src = 2'd0;
    if (res_valid) begin
      src = 2'd1;
      nf[1] = {T_RESULT, 2'b00, (res_class != 2'd0) ? P_EMERGENCY : P_NORMAL}; nf[2] = res_seq; nf[3] = 8'd5;
      nf[4] = {6'd0, res_class}; nf[5] = res_score[31:24]; nf[6] = res_score[23:16]; nf[7] = res_score[15:8]; nf[8] = res_score[7:0];
      nn = 4'd10;
    end else if (rsp_valid) begin
      src = 2'd2;
      nf[1] = {rsp_type, 2'b00, P_NORMAL}; nf[2] = rsp_seq;
      if (rsp_type == T_REG_DATA) begin
        nf[3] = 8'd4; nf[4] = rsp_data[31:24]; nf[5] = rsp_data[23:16]; nf[6] = rsp_data[15:8]; nf[7] = rsp_data[7:0]; nn = 4'd9;
      end else begin nf[3] = 8'd0; nn = 4'd5; end
    end else if (evt_valid) begin
      src = 2'd3;
      nf[1] = {T_EVENT, 2'b00, P_NORMAL}; nf[2] = evt_seq; nf[3] = 8'd1; nf[4] = evt_code; nn = 4'd6;
    end
    nf[0] = SYNC;
    c = 8'h00;
    for (int k = 1; k < 9; k++) if (k < int'(nn) - 1) c = crc8_upd(c, nf[k]);
    if (nn != 0) nf[nn - 1] = c;
  end
  assign res_ready = !sending && (src == 2'd1);
  assign rsp_ready = !sending && (src == 2'd2);
  assign evt_ready = !sending && (src == 2'd3);
  assign m_tvalid  = sending;
  assign m_tdata   = fr[i];
  assign m_tlast   = sending && (i == n - 1'b1);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin sending <= 1'b0; i <= '0; n <= '0; evt_seq <= '0; for (int k = 0; k < 10; k++) fr[k] <= '0; end
    else if (!sending) begin
      if (src != 2'd0) begin
        for (int k = 0; k < 10; k++) fr[k] <= nf[k];
        n <= nn; i <= '0; sending <= 1'b1;
        if (src == 2'd3) evt_seq <= evt_seq + 1'b1;
      end
    end else if (m_tready) begin
      if (i == n - 1'b1) sending <= 1'b0;
      i <= i + 1'b1;
    end
  end
endmodule

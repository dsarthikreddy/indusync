// i2c_master.sv - I2C write-only master (START, address+W, data bytes, STOP) with ACK checking. Open-drain outputs:
// scl_lo / sda_lo = 1 pulls the line low; 0 releases it (pull-up resistor makes it high).
`timescale 1ns/1ps
module i2c_master #(parameter int QDIV = 63) (            // quarter bit period: 100 MHz / (4*63) ~ 400 kHz
  input  logic       clk, rst_n,
  input  logic [6:0] addr,
  input  logic       tx_valid,                             // byte stream for one transaction
  input  logic [7:0] tx_data,
  input  logic       tx_last,
  output logic       tx_ready,
  output logic       busy, nack,                           // nack: the device did not answer
  output logic       scl_lo, sda_lo,
  input  logic       sda_in
);
  typedef enum logic [2:0] {IDLE, START, BIT, ACK, NEXT_BYTE, STOP} st_t;
  st_t st;
  logic [15:0] q; logic [1:0] ph; logic [7:0] sh, first_data; logic [2:0] bitn;
  logic last, first, first_last;
  assign busy = (st != IDLE);
  assign tx_ready = st == IDLE || st == NEXT_BYTE;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin st <= IDLE; q <= '0; ph <= '0; sh <= '0; bitn <= '0; last <= 1'b0; first <= 1'b0; nack <= 1'b0; scl_lo <= 1'b0; sda_lo <= 1'b0; first_data <= '0; first_last <= 1'b0; end
    else if (st == IDLE) begin
      scl_lo <= 1'b0; sda_lo <= 1'b0;
      if (tx_valid) begin
        st <= START; q <= '0; ph <= '0; sh <= {addr, 1'b0};
        first <= 1'b1; last <= 1'b0; nack <= 1'b0;
        first_data <= tx_data; first_last <= tx_last;
      end
    end else if (st == NEXT_BYTE) begin
      // Wait for an actual handshake with SCL held low between bytes.
      if (tx_valid) begin sh <= tx_data; last <= tx_last; st <= BIT; bitn <= '0; end
    end else if (q != 16'(QDIV - 1)) q <= q + 1'b1;
    else begin
      q <= '0; ph <= ph + 1'b1;
      case (st)
        START: case (ph) 2'd1: sda_lo <= 1'b1; 2'd3: begin scl_lo <= 1'b1; st <= BIT; bitn <= '0; end default: ; endcase
        BIT: case (ph)                                            // low: set data, high: hold, low again
          2'd0: sda_lo <= !sh[7];
          2'd1: scl_lo <= 1'b0;
          2'd3: begin scl_lo <= 1'b1; sh <= {sh[6:0], 1'b0}; bitn <= bitn + 1'b1; if (bitn == 3'd7) st <= ACK; end
          default: ;
        endcase
        ACK: case (ph)
          2'd0: sda_lo <= 1'b0;                                    // release for the device's ACK
          2'd1: scl_lo <= 1'b0;
          2'd2: if (sda_in) nack <= 1'b1;
          2'd3: begin
            scl_lo <= 1'b1;
            if (last || nack) st <= STOP;
            else if (first) begin
              sh <= first_data; last <= first_last; first <= 1'b0; st <= BIT; bitn <= '0;
            end else st <= NEXT_BYTE;
          end
        endcase
        STOP: case (ph) 2'd0: sda_lo <= 1'b1; 2'd1: scl_lo <= 1'b0; 2'd2: sda_lo <= 1'b0; 2'd3: st <= IDLE; endcase
        default: st <= IDLE;
      endcase
    end
  end
endmodule

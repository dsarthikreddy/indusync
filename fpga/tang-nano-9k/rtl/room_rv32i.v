// RV32I integer core for zero-wait-state instruction and data ports.
// PIPELINED adds a fetch register. A taken redirect flushes that stage.
module room_rv32i #(parameter PIPELINED = 0, parameter PC_BITS = 32)(
    input wire clk, reset,
    output wire [31:0] fetch_addr,
    input wire [31:0] fetch_data,
    output wire [31:0] data_addr, store_data,
    output wire [3:0] store_mask,
    input wire [31:0] load_data,
    output reg halted
);
    reg [PC_BITS-1:0] fetch_pc;
    wire [31:0] pc, ins;
    wire valid;
    reg redirect, trap, write_rd, store;
    reg [31:0] target, result;
    assign fetch_addr = fetch_pc;
    generate if (PIPELINED) begin : pipeline
        reg [PC_BITS-1:0] exec_pc;
        reg [31:0] exec_ins;
        reg exec_valid;
        assign pc = exec_pc;
        assign ins = exec_ins;
        assign valid = exec_valid;
        always @(posedge clk) begin
            if (reset) begin
                fetch_pc <= 0;
                exec_valid <= 0;
            end else if (!halted) begin
                exec_pc <= fetch_pc;
                exec_ins <= fetch_data;
                exec_valid <= !(valid && (redirect || trap));
                fetch_pc <= valid && redirect ? target : fetch_pc + 4;
            end
        end
    end else begin : single_cycle
        assign pc = fetch_pc;
        assign ins = fetch_data;
        assign valid = 1'b1;
        always @(posedge clk)
            if (reset) fetch_pc <= 0;
            else if (!halted && !trap) fetch_pc <= redirect ? target : fetch_pc + 4;
    end endgenerate

    wire [6:0] opcode = ins[6:0];
    wire [2:0] funct3 = ins[14:12];
    wire [6:0] funct7 = ins[31:25];
    wire [4:0] rs1 = ins[19:15], rs2 = ins[24:20], rd = ins[11:7];
    // x0 is hardwired. Other registers have unspecified power-on values.
    reg [31:0] regs [0:31];
    wire [31:0] a = rs1 == 0 ? 32'b0 : regs[rs1];
    wire [31:0] b = rs2 == 0 ? 32'b0 : regs[rs2];
    wire [31:0] imm_i = {{20{ins[31]}}, ins[31:20]};
    wire [31:0] imm_s = {{20{ins[31]}}, ins[31:25], ins[11:7]};
    wire [31:0] imm_b = {{19{ins[31]}}, ins[31], ins[7], ins[30:25], ins[11:8], 1'b0};
    wire [31:0] imm_j = {{11{ins[31]}}, ins[31], ins[19:12], ins[20], ins[30:21], 1'b0};
    wire [31:0] imm_u = {ins[31:12], 12'b0};
    wire [31:0] operand = opcode == 7'h33 || opcode == 7'h63 ? b :
                          opcode == 7'h23 ? imm_s : imm_i;
    wire subtract = opcode == 7'h33 && funct3 == 0 && ins[30];
    // Share one carry chain. The low bit provides the two's-complement
    // carry-in only for SUB; shift it out after the addition.
    wire [31:0] adder_operand = operand ^ {32{subtract}};
    wire [32:0] adder_with_carry = {a, 1'b1} + {adder_operand, subtract};
    wire [31:0] sum = adder_with_carry[32:1];
    wire less_signed = $signed(a) < $signed(operand);
    wire less_unsigned = a < operand;
    wire [31:0] next_pc = pc + 4;
    wire [31:0] pc_offset = opcode == 7'h63 ? imm_b : opcode == 7'h6f ? imm_j : imm_u;
    wire [31:0] pc_relative = pc + pc_offset;
    assign data_addr = sum;
    wire [1:0] lane = sum[1:0];
    wire [7:0] byte_value = load_data[lane*8 +: 8];
    wire [15:0] half_value = lane[1] ? load_data[31:16] : load_data[15:0];
    reg [3:0] lanes;
    assign store_data = funct3 == 0 ? {4{b[7:0]}} : funct3 == 1 ? {2{b[15:0]}} : b;
    assign store_mask = !reset && valid && !halted && !trap && store ? lanes : 4'b0;
    // One right shifter implements both directions by reversing left-shift bits.
    wire left = funct3 == 1;
    wire arithmetic_shift = !left && ins[30];
    wire [31:0] shift_input, shift_result;
    wire signed [32:0] extended = {arithmetic_shift && a[31], shift_input};
    wire [32:0] shifted = extended >>> operand[4:0];
    genvar bit_index;
    generate for (bit_index = 0; bit_index < 32; bit_index = bit_index + 1) begin : shift_bits
        assign shift_input[bit_index] = left ? a[31-bit_index] : a[bit_index];
        assign shift_result[bit_index] = left ? shifted[31-bit_index] : shifted[bit_index];
    end endgenerate

    always @* begin
        redirect = 0;
        trap = 0;
        write_rd = 0;
        store = 0;
        target = 0;
        result = 0;
        lanes = 0;
        case (opcode)
            7'h37: begin write_rd = 1; result = imm_u; end
            7'h17: begin write_rd = 1; result = pc_relative; end
            7'h6f, 7'h67: begin
                write_rd = 1;
                result = next_pc;
                redirect = 1;
                target = opcode == 7'h6f ? pc_relative : {sum[31:1], 1'b0};
                trap = opcode == 7'h67 && funct3 != 0;
            end
            7'h63: begin
                target = pc_relative;
                case (funct3)
                    0: redirect = a == b;
                    1: redirect = a != b;
                    4: redirect = less_signed;
                    5: redirect = !less_signed;
                    6: redirect = less_unsigned;
                    7: redirect = !less_unsigned;
                    default: trap = 1;
                endcase
            end
            7'h03: begin
                write_rd = 1;
                case (funct3)
                    0, 4: result = {{24{!funct3[2] && byte_value[7]}}, byte_value};
                    1, 5: begin
                        result = {{16{!funct3[2] && half_value[15]}}, half_value};
                        trap = lane[0];
                    end
                    2: begin result = load_data; trap = |lane; end
                    default: trap = 1;
                endcase
            end
            7'h23: begin
                store = 1;
                case (funct3)
                    0: lanes = 4'b0001 << lane;
                    1: begin lanes = lane[1] ? 4'b1100 : 4'b0011; trap = lane[0]; end
                    2: begin lanes = 4'b1111; trap = |lane; end
                    default: trap = 1;
                endcase
            end
            7'h13, 7'h33: begin
                write_rd = 1;
                if (opcode == 7'h33 || funct3 == 1 || funct3 == 5)
                    trap = funct7 != 0 && !(funct7 == 7'h20 &&
                           (funct3 == 5 || (opcode == 7'h33 && funct3 == 0)));
                case (funct3)
                    0: result = sum;
                    1, 5: result = shift_result;
                    2: result = {31'b0, less_signed};
                    3: result = {31'b0, less_unsigned};
                    4: result = a ^ operand;
                    6: result = a | operand;
                    7: result = a & operand;
                endcase
            end
            // The local bus completes accesses in order within one cycle.
            7'h0f: trap = funct3 != 0;
            // ECALL, EBREAK and illegal encodings halt this bare-metal core.
            default: trap = 1;
        endcase
        if (redirect && (|target[1:0] || (PC_BITS < 32 && |(target >> PC_BITS)))) trap = 1;
    end

    always @(posedge clk) begin
        if (reset) halted <= 0;
        else if (valid && trap) halted <= 1;
        if (!reset && valid && !halted && !trap && write_rd && rd != 0)
            regs[rd] <= result;
    end
endmodule

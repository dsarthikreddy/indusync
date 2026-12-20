module byte_fifo #(
    parameter ADDRESS_BITS = 4
) (
    input wire clk, reset, push, pop,
    input wire [7:0] data_in,
    output wire [7:0] data_out,
    output wire empty, full, overflow, underflow,
    output reg [ADDRESS_BITS:0] count
);
    localparam DEPTH = 1 << ADDRESS_BITS;
    reg [7:0] memory [0:DEPTH-1];
    reg [ADDRESS_BITS-1:0] head, tail;
    wire read_byte = pop && !empty;
    wire write_byte = push && (!full || read_byte);

    assign empty = count == 0;
    assign full = count == DEPTH;
    assign overflow = push && !write_byte;
    assign underflow = pop && !read_byte;
    assign data_out = memory[head];

    always @(posedge clk) begin
        if (reset) begin
            head <= 0;
            tail <= 0;
            count <= 0;
        end else begin
            if (read_byte)
                head <= head + 1'b1;
            if (write_byte) begin
                memory[tail] <= data_in;
                tail <= tail + 1'b1;
            end
            case ({write_byte, read_byte})
                2'b10: count <= count + 1'b1;
                2'b01: count <= count - 1'b1;
                default: ;
            endcase
        end
    end
endmodule

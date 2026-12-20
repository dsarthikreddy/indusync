module priority_events (
    input wire clk, reset,
    input wire [7:0] requests,
    output wire [7:0] grant
);
    reg [7:0] pending;
    reg [2:0] priority_run, cursor;
    wire [7:0] ready = pending | requests;
    wire [7:0] rotated_tail = ready & (8'hff << cursor);
    wire [7:0] first = ready & (~ready + 8'd1);
    wire [7:0] from_cursor = rotated_tail & (~rotated_tail + 8'd1);
    assign grant = priority_run == 7 && rotated_tail != 0 ? from_cursor : first;

    always @(posedge clk) begin
        if (reset) begin
            pending <= 0;
            priority_run <= 0;
            cursor <= 0;
        end else begin
            pending <= ready & ~grant;
            if (grant != 0) begin
                priority_run <= priority_run + 1'b1;
                if (priority_run == 7)
                    cursor <= cursor + 1'b1;
            end
        end
    end
endmodule

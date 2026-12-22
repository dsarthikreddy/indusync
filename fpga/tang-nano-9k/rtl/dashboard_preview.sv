module dashboard_preview(
    input wire clk, s1_n,
    output wire vid_clk_p, vid_clk_n, vid_b_p, vid_b_n,
                vid_g_p, vid_g_n, vid_r_p, vid_r_n
);
    reg [3:0] startup = 0;
    reg [1:0] button = 2'b11;
    always @(posedge clk) begin
        startup <= {startup[2:0], 1'b1};
        button <= {button[0], s1_n};
    end
    dashboard_video video(
        .clk27(clk), .soc_clk(clk), .soc_reset(!startup[3]),
        .status({button[1] ? 3'd2 : 3'd4, 4'b1111, 3'b011}),
        .video_status(), .vid_clk_p(vid_clk_p), .vid_clk_n(vid_clk_n),
        .vid_b_p(vid_b_p), .vid_b_n(vid_b_n), .vid_g_p(vid_g_p),
        .vid_g_n(vid_g_n), .vid_r_p(vid_r_p), .vid_r_n(vid_r_n)
    );
endmodule

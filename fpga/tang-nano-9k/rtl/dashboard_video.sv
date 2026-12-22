// 720x480p video-only dashboard. The raster uses a one-bit palette per
// color channel so the three TMDS encoders need only encode 00 and FF.
module dashboard_tmds_bit(
    input wire clk, reset, visible, level,
    input wire [1:0] control,
    output reg [9:0] symbol
);
    reg signed [3:0] balance;
    always @(posedge clk) begin
        if (reset || !visible) begin
            balance <= 0;
            case (control)
                2'b00: symbol <= 10'b1101010100;
                2'b01: symbol <= 10'b0010101011;
                2'b10: symbol <= 10'b0101010100;
                2'b11: symbol <= 10'b1010101011;
            endcase
        end else if (balance < 0) begin
            symbol <= level ? 10'h0ff : 10'h3ff;
            balance <= balance + (level ? 4'sd3 : 4'sd5);
        end else begin
            symbol <= level ? 10'h200 : 10'h100;
            balance <= balance - 4'sd4;
        end
    end
endmodule

module dashboard_raster(
    input wire clk, reset,
    input wire [9:0] state_word,
    output wire frame_latch, visible, hsync, vsync,
    output reg [2:0] rgb
);
    reg [9:0] x, y;
    wire [3:0] cx = x[9:6];
    wire [2:0] cy = y[8:6];
    wire [2:0] mode = state_word[9:7];
    reg [4:0] glyph;
    wire [2:0] glyph_x = x[5:3];
    wire [2:0] glyph_y = y[5:3];
    wire [2:0] accent = state_word[2:0];
    wire [3:0] leds = state_word[6:3]; // journal, array, I2C, SPI
    assign visible = x < 720 && y < 480;
    assign hsync = !(x >= 736 && x < 798);
    assign vsync = !(y >= 489 && y < 495);
    assign frame_latch = x == 0 && y == 480;

    always @(posedge clk) begin
        if (reset) begin
            x <= 0;
            y <= 0;
        end else if (x == 857) begin
            x <= 0;
            y <= y == 524 ? 10'd0 : y + 1'b1;
        end else begin
            x <= x + 1'b1;
        end
    end

    // Compact 5x7 glyphs for a fixed ROOM title.
    always @* begin
        glyph = 0;
        case (cx)
            1: case (glyph_y)
                0,3: glyph = 5'b11110;
                1,2: glyph = 5'b10001;
                4: glyph = 5'b10100;
                5: glyph = 5'b10010;
                6: glyph = 5'b10001;
                default: glyph = 0;
            endcase
            2,3: case (glyph_y)
                0,6: glyph = 5'b01110;
                1,2,3,4,5: glyph = 5'b10001;
                default: glyph = 0;
            endcase
            4: case (glyph_y)
                0,3,4,5,6: glyph = 5'b10001;
                1: glyph = 5'b11011;
                2: glyph = 5'b10101;
                default: glyph = 0;
            endcase
            default: glyph = 0;
        endcase
        rgb = 3'b000;
        if (visible) begin
            if (cy == 1 && glyph_x < 5 && glyph[4-glyph_x])
                rgb = accent;
            else if (cy == 3 && cx >= 1 && cx <= 9)
                case (mode)
                    2: rgb = 3'b010; // green: normal
                    3: rgb = 3'b110; // yellow: warning
                    4,5: rgb = 3'b100; // red: emergency or failsafe
                    default: rgb = 3'b001;
                endcase
            else if (cy == 5 && cx >= 1 && cx <= 8 && !cx[0])
                rgb = leds[cx[2:1]-1'b1] ? 3'b010 : 3'b100;
        end
    end
endmodule

module dashboard_video(
    input wire clk27, soc_clk, soc_reset,
    input wire [9:0] status,
    output wire [1:0] video_status,
    output wire vid_clk_p, vid_clk_n, vid_b_p, vid_b_n,
                vid_g_p, vid_g_n, vid_r_p, vid_r_n
);
    wire serial_clk, pixel_clk, locked;
    rPLL #(.FCLKIN("27"), .IDIV_SEL(0), .FBDIV_SEL(4), .ODIV_SEL(4),
           .DEVICE("GW1NR-9C")) pll(
        .CLKIN(clk27), .CLKOUT(serial_clk), .LOCK(locked),
        .CLKFB(1'b0), .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0),
        .DUTYDA(4'b0), .PSDA(4'b0), .FDLY(4'b0), .RESET(1'b0), .RESET_P(1'b0)
    );
    CLKDIV #(.DIV_MODE("5")) divide_pixel(
        .HCLKIN(serial_clk), .RESETN(locked), .CALIB(1'b0), .CLKOUT(pixel_clk)
    );
    reg [1:0] video_release;
    always @(posedge pixel_clk or negedge locked)
        if (!locked) video_release <= 0;
        else video_release <= {video_release[0], 1'b1};
    wire pixel_reset = !video_release[1];
    reg frame_toggle;
    (* async_reg = "true" *) reg [1:0] frame_sync, lock_sync;
    assign video_status = {lock_sync[1], frame_sync[1]};

    // Keep the payload steady until the receiving domain acknowledges it.
    (* async_reg = "true" *) reg [1:0] ack_sync, request_sync;
    reg request, ack;
    reg [9:0] mailbox, latest, frame_word;
    always @(posedge soc_clk) begin
        if (soc_reset) begin
            ack_sync <= 0;
            request <= 0;
            mailbox <= 0;
            frame_sync <= 0;
            lock_sync <= 0;
        end else begin
            ack_sync <= {ack_sync[0], ack};
            frame_sync <= {frame_sync[0], frame_toggle};
            lock_sync <= {lock_sync[0], locked};
            if (ack_sync[1] == request) begin
                mailbox <= status;
                request <= !request;
            end
        end
    end
    wire frame_latch, visible, hs, vs;
    wire [2:0] rgb;
    always @(posedge pixel_clk) begin
        if (pixel_reset) begin
            request_sync <= 0;
            ack <= 0;
            latest <= 0;
            frame_word <= 0;
            frame_toggle <= 0;
        end else begin
            request_sync <= {request_sync[0], request};
            if (request_sync[1] != ack) begin
                latest <= mailbox;
                ack <= request_sync[1];
            end
            if (frame_latch) begin
                frame_word <= latest;
                frame_toggle <= !frame_toggle;
            end
        end
    end
    dashboard_raster raster(pixel_clk, pixel_reset, frame_word, frame_latch,
                            visible, hs, vs, rgb);
    wire [9:0] blue, green, red;
    dashboard_tmds_bit b_enc(pixel_clk, pixel_reset, visible, rgb[0], {vs, hs}, blue);
    dashboard_tmds_bit g_enc(pixel_clk, pixel_reset, visible, rgb[1], 2'b0, green);
    dashboard_tmds_bit r_enc(pixel_clk, pixel_reset, visible, rgb[2], 2'b0, red);
    dashboard_lane b_out(pixel_clk, serial_clk, pixel_reset, blue, vid_b_p, vid_b_n);
    dashboard_lane g_out(pixel_clk, serial_clk, pixel_reset, green, vid_g_p, vid_g_n);
    dashboard_lane r_out(pixel_clk, serial_clk, pixel_reset, red, vid_r_p, vid_r_n);
    // Put the divided pixel clock directly on the clock pair. Only the
    // three data pairs consume serializer routing.
    ELVDS_OBUF clock_out(.I(pixel_clk), .O(vid_clk_p), .OB(vid_clk_n));
endmodule

module dashboard_lane(
    input wire pixel_clk, serial_clk, reset,
    input wire [9:0] symbol,
    output wire p, n
);
    wire bit_out;
    OSER10 video_oser(
        .PCLK(pixel_clk), .FCLK(serial_clk), .RESET(reset), .Q(bit_out),
        .D0(symbol[0]), .D1(symbol[1]), .D2(symbol[2]), .D3(symbol[3]), .D4(symbol[4]),
        .D5(symbol[5]), .D6(symbol[6]), .D7(symbol[7]), .D8(symbol[8]), .D9(symbol[9])
    );
    ELVDS_OBUF video_buf(.I(bit_out), .O(p), .OB(n));
endmodule

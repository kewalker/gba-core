// APF VIDEO is a pixel stream with one-clock sync events, not raster sync
// regions. Register all data/control together before the APF DDR serializer.
//
// Scaler slot (video.json scaler_modes index): the first clock after each
// active line carries the APF end-of-line word "set scaler slot"
// (RGB[23:13] slot, [12:3] zero, [2:0] function 0), which takes effect on
// the next frame. Slot 0 sends an all-zero word, the previous blanking value.
// Slot CROP_SLOT is 240x136: its frames drop CROP_LINES lines at the top and
// bottom. The crop follows the slot sent during the previous frame, so the
// active height always matches the slot the scaler is using.
module gba_apf_video_out #(parameter [2:0] CROP_SLOT=3'd3, parameter [7:0] CROP_LINES=8'd12) (
    input  wire clk, reset,
    input  wire [23:0] rgb_in,
    input  wire de_in, skip_in, hs_region, vs_region,
    input  wire [2:0] slot_request,
    output reg [23:0] rgb,
    output reg de, skip, hs, vs,
    output reg crop
);
    reg hs_previous,vs_previous;
    wire hs_start=hs_region && !hs_previous;
    wire vs_start=vs_region && !vs_previous;
    reg [2:0] slot;
    reg [7:0] line;
    reg de_previous,visible_previous;
    wire line_cropped=crop && (line<CROP_LINES || line>=8'd160-CROP_LINES);
    wire visible=de_in && !line_cropped;
    always @(posedge clk) begin
        if(reset) begin
            rgb<=0;de<=0;skip<=0;hs<=0;vs<=0;
            hs_previous<=0;vs_previous<=0;
            slot<=0;crop<=0;line<=0;de_previous<=0;visible_previous<=0;
        end else begin
            de_previous<=de_in;
            visible_previous<=visible;
            if(de_previous && !de_in) line<=line+1'b1;
            if(vs_start) begin
                line<=0;
                crop<=slot==CROP_SLOT;
                slot<=slot_request;
            end
            rgb<=visible ? rgb_in : visible_previous ? {8'd0,slot,13'd0} : 24'd0;
            de<=visible;
            // SKIP only suppresses active pixels. Raster counters advance
            // on a dot-enable edge, so their sync region rises immediately
            // before a held/skipped dot. Forwarding that skip marked every
            // one-clock HS/VS event as skipped. Keep blanking and sync events
            // explicitly valid for receivers that qualify control by SKIP.
            skip<=visible && skip_in && !hs_start && !vs_start;
            // Sync is independent of pixel acceptance. SKIP is meaningful
            // during DE; it must never suppress a line or frame event.
            hs<=hs_start;
            vs<=vs_start;
            hs_previous<=hs_region;
            vs_previous<=vs_region;
        end
    end
endmodule

// Colors setting: 0 off, 1 Soft Colors (mild desaturation, applied here before
// APF output and the playtime overlay), 2 GBA screen (gba_screen_colors).
module gba_soft_colors (
    input wire host_clk,video_clk,video_reset,
    input wire bridge_wr,bridge_rd,bridge_endian_little,
    input wire [31:0] bridge_addr,bridge_wr_data,
    output wire [31:0] bridge_rdata,
    input wire frame_start,
    input wire [23:0] rgb_in,
    output wire [23:0] rgb_out,
    output reg screen_colors // video_clk, changes at a frame start
);
    localparam [31:0] SETTING_ADDRESS=32'h1000001c;
    reg enabled_host=0,screen_host=0;
    reg [1:0] readback=0;
    wire [1:0] setting=bridge_endian_little ? bridge_wr_data[25:24] : bridge_wr_data[1:0];
    always @(posedge host_clk) begin
        if(bridge_wr && bridge_addr==SETTING_ADDRESS) begin
            enabled_host<=setting==2'd1;screen_host<=setting==2'd2;
        end
        if(bridge_rd && bridge_addr==SETTING_ADDRESS)
            readback<={screen_host,enabled_host};
    end
    assign bridge_rdata=bridge_endian_little ? {6'd0,readback,24'd0} : {30'd0,readback};

    (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [2:0] enabled_sync,screen_sync;
    reg enabled_frame;
    always @(posedge video_clk) begin
        if(video_reset) begin
            enabled_sync<=0;screen_sync<=0;
            enabled_frame<=0;screen_colors<=0;
        end else begin
            enabled_sync<={enabled_sync[1:0],enabled_host};
            screen_sync<={screen_sync[1:0],screen_host};
            if(frame_start) begin
                enabled_frame<=enabled_sync[2];screen_colors<=screen_sync[2];
            end
        end
    end

    wire [7:0] red=rgb_in[23:16],green=rgb_in[15:8],blue=rgb_in[7:0];
    // floor((R + 2G + B) / 16) is a quarter of the weighted gray level.
    wire [9:0] weighted_sum={2'b0,red}+{1'b0,green,1'b0}+{2'b0,blue};
    wire [7:0] gray_quarter={2'b0,weighted_sum[9:4]};
    wire [7:0] red_soft=red-{2'b0,red[7:2]}+gray_quarter;
    wire [7:0] green_soft=green-{2'b0,green[7:2]}+gray_quarter;
    wire [7:0] blue_soft=blue-{2'b0,blue[7:2]}+gray_quarter;
    assign rgb_out=enabled_frame ? {red_soft,green_soft,blue_soft} : rgb_in;
endmodule

// "GBA screen": the colors of a GBA's own LCD. Each pixel goes from the
// panel's 5-bit levels to linear light (gamma 1.6), through a 3x3 matrix that
// mixes the primaries as the panel did, and back. Every row of the matrix
// sums to 1024, so grays, black and white keep their level. The matrix is the
// one of the "gba-color" display shader, also used by the MiSTer GBA core.
//
// Two table reads fit in one pixel clock: the per-channel products are read
// on the falling edge, their sums address the output table on the rising
// edge. The picture, valid and sync signals are one clock later in every mode.
// Outside the active picture RGB carries APF scaler words and is not changed.
module gba_screen_colors (
    input wire clk,enable,
    input wire [23:0] rgb_in,
    input wire de_in,skip_in,hs_in,vs_in,
    output wire [23:0] rgb,
    output reg de,skip,hs,vs
);
    initial begin de=0;skip=0;hs=0;vs=0;end
    localparam [383:0] LINEAR={12'd4095,12'd3886,12'd3681,12'd3480,12'd3283,12'd3091,12'd2903,12'd2719,12'd2540,12'd2366,12'd2196,12'd2031,12'd1871,12'd1716,12'd1566,12'd1421,12'd1282,12'd1148,12'd1019,12'd897,12'd780,12'd670,12'd566,12'd469,12'd379,12'd296,12'd221,12'd155,12'd98,12'd51,12'd17,12'd0};
    // Output level for each of 1024 linear steps, last step first.
    localparam [8191:0] LEVEL={256'hfffffffffefefefefefefdfdfdfdfdfdfcfcfcfcfcfcfcfbfbfbfbfbfbfafafa,
        256'hfafafafaf9f9f9f9f9f9f8f8f8f8f8f8f7f7f7f7f7f7f7f6f6f6f6f6f6f5f5f5,
        256'hf5f5f5f4f4f4f4f4f4f3f3f3f3f3f3f3f2f2f2f2f2f2f1f1f1f1f1f1f0f0f0f0,
        256'hf0f0efefefefefefeeeeeeeeeeeeedededededededececececececebebebebeb,
        256'hebeaeaeaeaeaeae9e9e9e9e9e9e8e8e8e8e8e8e7e7e7e7e7e7e6e6e6e6e6e6e5,
        256'he5e5e5e5e5e4e4e4e4e4e4e3e3e3e3e3e3e2e2e2e2e2e2e1e1e1e1e1e1e0e0e0,
        256'he0e0e0dfdfdfdfdfdfdededededededddddddddddddcdcdcdcdcdcdbdbdbdbdb,
        256'hdbdadadadadad9d9d9d9d9d9d8d8d8d8d8d8d7d7d7d7d7d7d6d6d6d6d6d6d5d5,
        256'hd5d5d5d4d4d4d4d4d4d3d3d3d3d3d3d2d2d2d2d2d2d1d1d1d1d1d0d0d0d0d0d0,
        256'hcfcfcfcfcfcfcecececececdcdcdcdcdcdcccccccccccbcbcbcbcbcbcacacaca,
        256'hcacac9c9c9c9c9c8c8c8c8c8c8c7c7c7c7c7c6c6c6c6c6c6c5c5c5c5c5c4c4c4,
        256'hc4c4c4c3c3c3c3c3c2c2c2c2c2c2c1c1c1c1c1c0c0c0c0c0c0bfbfbfbfbfbebe,
        256'hbebebebdbdbdbdbdbdbcbcbcbcbcbbbbbbbbbbbabababababab9b9b9b9b9b8b8,
        256'hb8b8b8b7b7b7b7b7b6b6b6b6b6b6b5b5b5b5b5b4b4b4b4b4b3b3b3b3b3b2b2b2,
        256'hb2b2b2b1b1b1b1b1b0b0b0b0b0afafafafafaeaeaeaeaeadadadadadacacacac,
        256'hacabababababaaaaaaaaaaa9a9a9a9a9a8a8a8a8a8a7a7a7a7a7a6a6a6a6a6a5,
        256'ha5a5a5a5a4a4a4a4a4a3a3a3a3a3a2a2a2a2a2a1a1a1a1a1a0a0a0a0a09f9f9f,
        256'h9f9e9e9e9e9e9d9d9d9d9d9c9c9c9c9c9b9b9b9b9b9a9a9a9a99999999999898,
        256'h9898989797979796969696969595959595949494949393939393929292929291,
        256'h91919190909090908f8f8f8f8e8e8e8e8e8d8d8d8d8c8c8c8c8c8b8b8b8b8a8a,
        256'h8a8a8a8989898988888888888787878786868686858585858584848484838383,
        256'h83828282828281818181808080807f7f7f7f7e7e7e7e7d7d7d7d7d7c7c7c7c7b,
        256'h7b7b7b7a7a7a7a79797979787878787777777776767676757575757474747473,
        256'h7373737272727271717171707070706f6f6f6f6e6e6e6e6d6d6d6d6c6c6c6c6b,
        256'h6b6b6a6a6a6a6969696968686868676767676666666565656564646464636363,
        256'h62626262616161606060605f5f5f5f5e5e5e5d5d5d5d5c5c5c5b5b5b5a5a5a5a,
        256'h5959595858585857575756565655555555545454535353525252525151515050,
        256'h504f4f4f4e4e4e4d4d4d4c4c4c4c4b4b4b4a4a4a494949484848474747464646,
        256'h45454544444443434242424141414040403f3f3f3e3e3d3d3d3c3c3c3b3b3a3a,
        256'h3a393939383837373736363535353434333333323231313130302f2f2e2e2e2d,
        256'h2d2c2c2b2b2a2a29292928282727262625252424232322222121201f1f1e1e1d,
        256'h1d1c1c1b1a1a19181817161615141413121111100f0e0d0c0b0a090807050300};
    function automatic signed [12:0] product(input integer level,input integer coefficient);
        product=13'((coefficient*int'(LINEAR[level*12+:12])+(coefficient<0 ? -512 : 512))/1024);
    endfunction
    // A channel's own product is what the other two leave of its level, so
    // rounding cannot tint a gray.
    function automatic signed [12:0] remainder(input integer level,input integer first,input integer second);
        remainder=13'(int'(LINEAR[level*12+:12])-int'(product(level,first))-int'(product(level,second)));
    endfunction
    // One row per 5-bit level: what this channel adds to red, green and blue.
    (* ramstyle="M10K" *) reg [38:0] from_red[0:31];
    (* ramstyle="M10K" *) reg [38:0] from_green[0:31];
    (* ramstyle="M10K" *) reg [38:0] from_blue[0:31];
    (* ramstyle="M10K" *) reg [7:0] level_red[0:1023];
    (* ramstyle="M10K" *) reg [7:0] level_green[0:1023];
    (* ramstyle="M10K" *) reg [7:0] level_blue[0:1023];
    initial begin
        for(integer n=0;n<32;n=n+1)begin
            from_red[n]={remainder(n,174,-15),product(n,92),product(n,164)};
            from_green[n]={product(n,174),remainder(n,92,236),product(n,87)};
            from_blue[n]={product(n,-15),product(n,236),remainder(n,164,87)};
        end
        for(integer n=0;n<1024;n=n+1)begin
            level_red[n]=LEVEL[n*8+:8];level_green[n]=LEVEL[n*8+:8];level_blue[n]=LEVEL[n*8+:8];
        end
    end
    reg [38:0] red_part,green_part,blue_part;
    always @(negedge clk)begin
        red_part<=from_red[rgb_in[23:19]];
        green_part<=from_green[rgb_in[15:11]];
        blue_part<=from_blue[rgb_in[7:3]];
    end
    // Sum, round to 1024 steps and clip.
    function automatic [9:0] mixed(input signed [12:0] a,input signed [12:0] b,input signed [12:0] c);
        reg signed [14:0] sum;
        begin
            sum=15'(a)+15'(b)+15'(c)+15'sd2;
            mixed=sum[14] ? 10'd0 : sum[13:12]!=0 ? 10'd1023 : sum[11:2];
        end
    endfunction
    reg [7:0] red,green,blue;
    reg [23:0] plain=0;
    reg corrected=0;
    always @(posedge clk)begin
        red<=level_red[mixed(red_part[38:26],green_part[38:26],blue_part[38:26])];
        green<=level_green[mixed(red_part[25:13],green_part[25:13],blue_part[25:13])];
        blue<=level_blue[mixed(red_part[12:0],green_part[12:0],blue_part[12:0])];
        plain<=rgb_in;corrected<=enable && de_in;
        de<=de_in;skip<=skip_in;hs<=hs_in;vs<=vs_in;
    end
    assign rgb=corrected ? {red,green,blue} : plain;
endmodule

// Aspect settings, one per screen; OS Notify 0x00B2 reports the dock state.
// TV aspect 0..3 picks scaler slot 0..3 (video.json): native 3:2, wide 5:3,
// stretch 16:9, zoom 16:9 (crop). Handheld aspect 0..2 picks slot 0, 4
// (4:3) or 5 (fill, 10:9). The handheld value 3 is unused and reads native.
module gba_aspect_setting (
    input wire host_clk,video_clk,video_reset,
    input wire bridge_wr,bridge_rd,bridge_endian_little,
    input wire [31:0] bridge_addr,bridge_wr_data,
    output wire [31:0] bridge_rdata,
    input wire docked,
    output reg [2:0] slot
);
    localparam [31:0] TV_ADDRESS=32'h1000002c,HANDHELD_ADDRESS=32'h10000030;
    reg [1:0] tv_host=0,handheld_host=0,readback=0;
    reg [2:0] slot_host=0;
    wire [1:0] write_value=bridge_endian_little ? bridge_wr_data[25:24] : bridge_wr_data[1:0];
    always @(posedge host_clk) begin
        if(bridge_wr && bridge_addr==TV_ADDRESS) tv_host<=write_value;
        if(bridge_wr && bridge_addr==HANDHELD_ADDRESS) handheld_host<=write_value;
        if(bridge_rd && bridge_addr==TV_ADDRESS) readback<=tv_host;
        if(bridge_rd && bridge_addr==HANDHELD_ADDRESS) readback<=handheld_host;
        slot_host<=docked ? {1'b0,tv_host} :
            handheld_host==2'd1 ? 3'd4 : handheld_host==2'd2 ? 3'd5 : 3'd0;
    end
    assign bridge_rdata=bridge_endian_little ? {6'd0,readback,24'd0} : {30'd0,readback};

    // Multi-bit value: accept it only when two synchronized samples agree.
    // gba_apf_video_out latches the result at its frame boundary.
    (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [2:0] slot_sync0,slot_sync1;
    reg [2:0] slot_sync2;
    always @(posedge video_clk) begin
        if(video_reset) begin
            slot_sync0<=0;slot_sync1<=0;slot_sync2<=0;slot<=0;
        end else begin
            slot_sync0<=slot_host;slot_sync1<=slot_sync0;slot_sync2<=slot_sync1;
            if(slot_sync2==slot_sync1) slot<=slot_sync2;
        end
    end
endmodule

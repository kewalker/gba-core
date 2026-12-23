// Serial seconds-to-duration conversion. The display retains its original
// 9999-hour limit; output packs {4'd0, days[8:0], hours[4:0], minutes[5:0]}.
module gba_playtime_format(
    input wire clk,start,
    input wire [31:0] seconds,
    output reg busy=0,
    output reg done=0,
    output reg [23:0] duration_binary=0
);
    reg [31:0] dividend=0;
    reg [6:0] remainder=0;
    reg [5:0] bit_index=0;
    reg [1:0] phase=0;
    reg [5:0] minutes=0;
    wire [7:0] divisor=phase==2 ? 8'd24 : 8'd60;
    wire [7:0] trial={remainder,dividend[31]};
    wire [7:0] residue=trial>=divisor ? trial-divisor : trial;
    wire [31:0] quotient={dividend[30:0],trial>=divisor};
    always @(posedge clk)begin
        done<=0;
        if(start && !busy)begin
            busy<=1;phase<=0;bit_index<=0;dividend<=seconds;remainder<=0;
        end else if(busy)begin
            dividend<=quotient;remainder<=residue[6:0];bit_index<=bit_index+1'b1;
            if(bit_index==31)begin
                bit_index<=0;remainder<=0;phase<=phase+1'b1;
                if(phase==1)begin
                    minutes<=residue[5:0];
                    if(quotient>9999)begin
                        duration_binary<={4'd0,9'd416,5'd15,6'd59};busy<=0;done<=1;
                    end
                end
                if(phase==2)begin
                    duration_binary<={4'd0,quotient[8:0],residue[4:0],minutes};busy<=0;done<=1;
                end
            end
        end
    end
endmodule

// Use spare block RAM for decimal digits, keeping conversion out of logic
// cells. All fields and both channels have the same one-video-clock latency.
module gba_playtime_decode(
    input wire clk,
    input wire [23:0] session_binary,total_binary,
    output reg [27:0] session_bcd=0,
    output reg [27:0] total_bcd=0
);
    (* ramstyle="M10K" *) reg [11:0] days[0:511];
    (* ramstyle="M10K" *) reg [7:0] hours[0:31];
    (* ramstyle="M10K" *) reg [7:0] minutes[0:63];
    initial begin
        for(integer n=0;n<512;n=n+1)days[n]={4'(n/100),4'((n/10)%10),4'(n%10)};
        for(integer n=0;n<32;n=n+1)hours[n]={4'(n/10),4'(n%10)};
        for(integer n=0;n<64;n=n+1)minutes[n]={4'(n/10),4'(n%10)};
    end
    always @(posedge clk)begin
        session_bcd<={days[session_binary[19:11]],hours[session_binary[10:6]],minutes[session_binary[5:0]]};
        total_bcd<={days[total_binary[19:11]],hours[total_binary[10:6]],minutes[total_binary[5:0]]};
    end
endmodule

// A compact optional clock/playtime overlay. All APF data/control gets the same
// single register stage; held/skipped pixels never advance the coordinates.
// Settings and formatted values must be held in this clock domain. Snapshot
// them at VS so changing counters/settings cannot tear a displayed frame.
// LOADING builds also draw "Loading..." and a progress bar on black while
// Play Cartridge copies the cartridge. If the boot fails the whole bar turns
// red and the text becomes "No cartridge" (load_missing: the Pocket reports no
// usable GBA cartridge) or "Check cart" (nothing could be read: an empty
// slot, which the Pocket still reports as a powered cartridge, or bad contacts).
// During play they show "Save failed!" over the game for 512 frames (about 8.5
// seconds) when a save did not reach the cartridge, whatever the overlay setting.
module gba_playtime_overlay #(parameter bit LOADING=0)(
    input wire clk,reset,
    input wire [23:0] rgb_in,
    input wire de_in,skip_in,hs_in,vs_in,
    input wire short_frame, // 136 active lines (zoom aspect) instead of 160
    input wire [2:0] show, // wall / session / total, all off by default upstream
    input wire [2:0] corner, // 0..3: legacy corners; 4: top centre; 5: bottom centre
    input wire wall_valid,
    input wire [15:0] wall_hhmm,
    input wire [27:0] session_hhmm,total_hhmm,
    input wire loading,load_failed,load_missing, // video clock; used only when LOADING
    input wire [7:0] load_progress, // 0..255 of the copy
    input wire save_failed, // video clock; the last cartridge write failed
    output wire [23:0] rgb,
    output reg de=0,
    output reg skip=0,
    output reg hs=0,
    output reg vs=0
);
    reg [8:0] x=0,y=0;
    reg previous_de=0;
    reg [1:0] line_count=0,first_line=0,second_line=0;
    reg [2:0] position=0;
    reg clock_valid=0;
    reg [15:0] wall=0;
    reg [27:0] session=0,total=0;
    // Symbols from 32 up appear only in the fixed messages.
    function automatic [14:0] glyph(input [5:0] ch);
        case(ch)
            0:glyph=15'b111_101_101_101_111;
            1:glyph=15'b010_110_010_010_111;
            2:glyph=15'b111_001_111_100_111;
            3:glyph=15'b111_001_111_001_111;
            4:glyph=15'b101_101_111_001_001;
            5:glyph=15'b111_100_111_001_111;
            6:glyph=15'b111_100_111_101_111;
            7:glyph=15'b111_001_010_010_010;
            8:glyph=15'b111_101_111_101_111;
            9:glyph=15'b111_101_111_001_111;
            10:glyph=15'b000_010_000_010_000;
            11:glyph=15'b111_100_100_100_111; // C (current session)
            12:glyph=15'b111_010_010_010_010; // T
            13:glyph=15'b110_101_101_101_101; // N
            14:glyph=15'b001_001_111_101_111; // d
            15:glyph=15'b100_100_111_101_101; // h
            16:glyph=15'b000_000_111_111_101; // m
            17:glyph=0; // blank
            18:glyph=15'b100_100_100_100_111; // L
            19:glyph=15'b000_000_111_101_111; // o
            20:glyph=15'b000_110_001_111_111; // a
            21:glyph=15'b010_000_010_010_010; // i
            22:glyph=15'b000_000_110_101_101; // n
            23:glyph=15'b000_111_101_111_001; // g
            24:glyph=15'b000_000_000_000_010; // .
            25:glyph=15'b000_000_111_100_111; // c
            26:glyph=15'b000_000_111_100_100; // r
            27:glyph=15'b010_111_010_010_011; // t
            28:glyph=15'b000_111_111_100_111; // e
            29:glyph=15'b100_101_110_101_101; // k
            32:glyph=15'b111_100_111_001_111; // S
            33:glyph=15'b000_000_101_101_010; // v
            34:glyph=15'b011_010_111_010_010; // f
            35:glyph=15'b010_010_010_010_010; // l
            36:glyph=15'b010_010_010_000_010; // !
            default:glyph=15'b000_000_111_000_000; // unavailable clock
        endcase
    endfunction
    function automatic [1:0] raster_mask(input [5:0] symbol,input [2:0] px,py);
        reg [14:0] bitmap;
        begin
            bitmap=glyph(symbol);raster_mask=0;
            for(integer gy=0;gy<5;gy=gy+1)begin
                for(integer gx=0;gx<3;gx=gx+1)begin
                    if(bitmap[14-gy*3-gx])begin
                        if(px==gx+1 && py==gy+1)raster_mask[1]=1;
                        if(px>=gx && px<=gx+2 && py>=gy && py<=gy+2)raster_mask[0]=1;
                    end
                end
            end
        end
    endfunction
    // Messages are twelve 5-pixel cells: " Loading... ", "No cartridge",
    // " Check cart " and "Save failed!". "Loading..." keeps its original position, (95,70).
    function automatic [5:0] message_symbol(input integer bank,character);
        string text;
        begin
            text=bank==0 ? " Loading... " : bank==1 ? "No cartridge" : bank==2 ? " Check cart " : "Save failed!";
            case(text[character])
                "S":message_symbol=32;"v":message_symbol=33;"f":message_symbol=34;"l":message_symbol=35;"!":message_symbol=36;
                "L":message_symbol=18;"o":message_symbol=19;"a":message_symbol=20;"d":message_symbol=14;
                "i":message_symbol=21;"n":message_symbol=22;"g":message_symbol=23;".":message_symbol=24;
                "N":message_symbol=13;"C":message_symbol=11;"c":message_symbol=25;"r":message_symbol=26;
                "t":message_symbol=27;"e":message_symbol=28;"h":message_symbol=15;"k":message_symbol=29;default:message_symbol=17;
            endcase
        end
    endfunction
    // 4096x2 still fills one M10K; release builds keep the 2048-entry ROM.
    (* romstyle="M10K" *) reg [1:0] font_masks[0:(LOADING ? 4095 : 2047)];
    initial begin
        for(integer n=0;n<2048;n=n+1)font_masks[n]=raster_mask({1'b0,n[10:6]},n[5:3],n[2:0]);
        // Upper half: one 64x8 bitmap per message, addressed {bank,row,column}.
        if(LOADING)for(integer n=0;n<2048;n=n+1)
            font_masks[2048+n]=n%64<60 && (n/64)%8<7 ?
                raster_mask(message_symbol(n/512,(n%64)/5),3'((n%64)%5),3'((n/64)%8)) : 2'd0;
    end
    reg [1:0] pixel_mask=0;
    reg show_loading=0,loading_failed=0,loading_missing=0;
    reg [7:0] progress=0;
    // The message is a fixed 60x7 bitmap at (90,70) in the font ROM's upper
    // half, addressed {bank, row, column}; the playtime text path is untouched.
    wire in_message_x=x>=9'd90 && x<9'd150;
    wire in_loading_text=in_message_x && y>=9'd70 && y<9'd77;
    // "Save failed!" is at (90,38): the same row and column arithmetic, and
    // clear of every overlay position.
    reg show_warning=0;
    reg [9:0] warning_age=0;
    wire in_warning_text=show_warning && in_message_x && y>=9'd38 && y<9'd45;
    // A red panel keeps it readable over game text: x 84..155, y 35..47.
    wire in_warning_panel=show_warning && x>=9'd84 && x<9'd156 && y>=9'd35 && y<9'd48;
    wire [5:0] loading_column=x[5:0]+6'd38; // x-90 mod 64
    wire [1:0] message_bank=!show_loading ? 2'd3 : !loading_failed ? 2'd0 : loading_missing ? 2'd1 : 2'd2;
    wire [2:0] loading_row=y[2:0]+3'd2; // y-70 mod 8
    reg mask_enabled=0;
    reg [23:0] base_rgb=0;
    // ROM and base pixel capture on the same edge. The output mux retains
    // the existing one-clock RGB/control latency without a second stage.
    always @(posedge clk)begin
        if(LOADING && (show_loading || in_warning_text))pixel_mask<=font_masks[{1'b1,message_bank,loading_row,loading_column}];
        else pixel_mask<=font_masks[{1'b0,ch,column,row}];
    end
    assign rgb=mask_enabled ? (pixel_mask[1] ? 24'hffffff : pixel_mask[0] ? 24'd0 : base_rgb) : base_rgb;
    wire centred=position==4 || position==5;
    wire bottom=position==2 || position==3 || position==5;
    wire has_days=duration[27:16]!=0;
    reg [2:0] day_digits;
    always @*begin
        if(duration[27:24]!=0)day_digits=3;
        else if(duration[23:20]!=0)day_digits=2;
        else day_digits=1;
    end
    wire [4:0] text_chars=source_line==0 ? 5 : has_days ? 10+day_digits : 8;
    wire [8:0] text_width={4'd0,text_chars}*9'd5;
    wire [8:0] origin_x=centred ? (9'd240-text_width)/2 : position[0] ? 9'd238-text_width : 9'd2;
    // short_frame: the 240x136 zoom slot drops 24 lines, so the bottom moves up.
    wire [8:0] origin_y=bottom ? (short_frame ? 9'd134 : 9'd158)-{4'd0,line_count,3'd0} : 9'd2;
    // A 128-pixel bar under the text: x 56..183, y 82..85.
    wire [8:0] bar_x=x-9'd56;
    wire in_bar=y>=9'd82 && y<9'd86 && bar_x<9'd128;
    wire bar_filled=progress!=0 && bar_x[6:0]<=progress[7:1];
    // A failed boot fills the whole bar red, so a failure at 0% is visible.
    wire [23:0] loading_rgb=!in_bar ? 24'd0 : loading_failed ? 24'hff3030 : !bar_filled ? 24'h404040 : 24'hffffff;
    wire in_area=x>=origin_x && x<origin_x+text_width && y>=origin_y && y<origin_y+9'd24;
    wire [4:0] local_y=5'(y-origin_y);
    wire [1:0] line_number=local_y[4:3];
    wire [1:0] source_line=line_number==0 ? first_line : line_number==1 ? second_line : 2'd2;
    wire [6:0] local_x=7'(x-origin_x);
    // The font ROM already registers this address. A combinational lookup
    // shares quotient and remainder without adding a pixel of latency.
    (* romstyle="MLAB" *) reg [7:0] character_columns[0:127];
    initial for(integer pixel=0;pixel<128;pixel=pixel+1)
        character_columns[pixel]={5'(pixel/5),3'(pixel%5)};
    wire [4:0] character=character_columns[local_x][7:3];
    wire [2:0] column=character_columns[local_x][2:0],row=local_y[2:0];
    reg [4:0] ch;
    reg line_enabled;
    reg [27:0] duration;
    wire [4:0] duration_start=has_days ? {2'd0,day_digits}+5'd3 : 5'd1;
    always @*begin
        ch=13;duration=source_line==1 ? session : total;
        line_enabled=line_number<line_count;
        if(source_line==0)begin
            case(character)
                0:ch=clock_valid ? wall[15:12] : 4'd13;
                1:ch=clock_valid ? wall[11:8] : 4'd13;
                2:ch=10;
                3:ch=clock_valid ? wall[7:4] : 4'd13;
                4:ch=clock_valid ? wall[3:0] : 4'd13;
                default:ch=15;
            endcase
        end else begin
            ch=17;
            if(character==0)ch=source_line==1 ? 11 : 12;
            else if(has_days && character<=day_digits)begin
                // Bound the digit mux explicitly; avoid a wide variable shift.
                case(day_digits-character[2:0])
                    0:ch={1'b0,duration[19:16]};
                    1:ch={1'b0,duration[23:20]};
                    2:ch={1'b0,duration[27:24]};
                    default:ch=17;
                endcase
            end else if(has_days && character=={2'd0,day_digits}+5'd1)ch=14;
            else begin
                if(character==duration_start)ch={1'b0,duration[15:12]};
                else if(character==duration_start+5'd1)ch={1'b0,duration[11:8]};
                else if(character==duration_start+5'd2)ch=15;
                else if(character==duration_start+5'd4)ch={1'b0,duration[7:4]};
                else if(character==duration_start+5'd5)ch={1'b0,duration[3:0]};
                else if(character==duration_start+5'd6)ch=16;
            end
        end
    end
    always @(posedge clk)begin
        if(reset)begin
            x<=0;y<=0;previous_de<=0;line_count<=0;show_loading<=0;show_warning<=0;warning_age<=0;
            base_rgb<=0;mask_enabled<=0;de<=0;skip<=0;hs<=0;vs<=0;
        end else begin
            de<=de_in;skip<=skip_in;hs<=hs_in;vs<=vs_in;
            // Blanking RGB carries APF scaler commands; recolor active pixels only.
            base_rgb<=!de_in ? rgb_in : show_loading ? loading_rgb : in_warning_panel ? 24'hb00000 : rgb_in;
            mask_enabled<=de_in && (show_loading ? in_loading_text : in_warning_text ? 1'b1 :
                in_area && row<7 && line_enabled && (source_line!=0 || character<5));
            previous_de<=de_in;
            if(previous_de && !de_in)y<=y+1'b1;
            if(de_in && !skip_in)x<=x+1'b1;
            if(hs_in)x<=0;
            if(vs_in)begin
                x<=0;y<=0;position<=corner;
                // Pack enabled sources once per frame, off the pixel path.
                line_count<={1'b0,show[0]}+{1'b0,show[1]}+{1'b0,show[2]};
                first_line<=show[0] ? 2'd0 : show[1] ? 2'd1 : 2'd2;
                second_line<=show[0] && show[1] ? 2'd1 : 2'd2;
                clock_valid<=wall_valid;wall<=wall_hhmm;session<=session_hhmm;total<=total_hhmm;
                show_loading<=LOADING && loading;loading_failed<=LOADING && load_failed;
                loading_missing<=LOADING && load_missing;
                show_warning<=LOADING && !loading && save_failed && !warning_age[9];
                if(!save_failed)warning_age<=0;
                else if(!warning_age[9])warning_age<=warning_age+1'b1;
                progress<=LOADING ? load_progress : 8'd0;
            end
        end
    end
endmodule

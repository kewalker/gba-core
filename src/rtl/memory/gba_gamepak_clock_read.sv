// Read a Play Cartridge game's S-3511 clock once, between the ROM copy and the
// save import, so the emulated clock starts from the cartridge's own time.
// It only reads: the chip is sent its status and date/time read commands, as
// Pokemon Emerald does (pokeemerald siirtc.c), and its time is never set.
// Direction and read enable are left as after power-on (0).
// `valid` holds only for a powered chip with a well-formed date and time.
module gba_gamepak_clock_read (
    input wire clk,reset,start,
    output reg busy=0,
    output reg done=0,
    output reg valid=0,
    // {second,minute,hour (24 h),5'd0,weekday,day,month,year}, BCD, and the
    // status byte as the emulated clock keeps it. Steady once done.
    output wire [55:0] calendar,
    output wire [7:0] control,
    // Game Pak pins: halfword accesses to the GPIO registers at 0x080000C4,
    // C6 and C8, with the ROM bus timing of gba_gamepak_native_bus.
    output wire [23:0] pins,
    output reg ad_drive=0,
    output reg high_drive=0,
    output reg cs1_n=1,
    output reg rd_n=1,
    output reg wr_n=1,
    input wire [15:0] ad_in
);
    localparam [7:0] READ_STATUS=8'h63,READ_DATETIME=8'h65;
    localparam [1:0] DATA=0,DIRECTION=1,CONTROL=2;
    // GPIO data bits: 0 SCK, 1 SIO, 2 CS.
    localparam IDLE=0,OPEN=1,COMMAND=2,TURN=3,BITS=4,CLOSE=5,FINISH=6,CHECK=7;
    reg [2:0] stage=IDLE;
    reg [2:0] step=0;
    reg [5:0] index=0;
    reg datetime=0;
    reg [7:0] status=0;
    reg [55:0] shift=0;
    // One access: address 8 clocks, select 8, data or turnaround 8, strobe
    // 20, hold 8, release 8.
    reg [5:0] tick=0;
    reg active=0,writing=0;
    reg [1:0] register=0;
    reg [3:0] value=0;
    // Halfword addresses 0x62, 0x63 and 0x64, then the written value.
    assign pins={8'd0,tick<16 ? {13'd12,register==DATA ? 3'd2 : register==DIRECTION ? 3'd3 : 3'd4} : {12'd0,value}};
    function automatic bcd_ok(input [7:0] number,input [7:0] low,high);
        bcd_ok=number[3:0]<10 && number[7:4]<10 && number>=low && number<=high;
    endfunction
    // The emulated clock keeps hours in 24-hour form. In 12-hour mode bit 7
    // is PM; in 24-hour mode it is set from noon and is not part of the hour.
    wire [7:0] hour_raw=shift[39:32];
    wire [7:0] hour_base=(hour_raw & 8'h3f)==8'h12 && !status[6] ? 8'h00 : hour_raw & 8'h3f;
    wire [7:0] hour=status[6] || !hour_raw[7] ? hour_base :
        (hour_base[3:0]>=8 ? hour_base+8'h18 : hour_base+8'h12);
    assign calendar={shift[55:48] & 8'h7f,shift[47:40],hour,5'd0,shift[26:24],shift[23:0]};
    assign control=status & 8'h6a;
    wire [7:0] command=datetime ? READ_DATETIME : READ_STATUS;
    wire [5:0] data_bits=datetime ? 6'd55 : 6'd7;
    task automatic access(input write,input [1:0] target,input [3:0] data);
        begin active<=1;writing<=write;register<=target;value<=data;tick<=0;end
    endtask
    always @(posedge clk) begin
        done<=0;
        if(reset)begin
            busy<=0;valid<=0;stage<=IDLE;active<=0;
            ad_drive<=0;high_drive<=0;cs1_n<=1;rd_n<=1;wr_n<=1;
        end else if(active)begin
            tick<=tick+1'b1;
            case(tick)
                0:begin ad_drive<=1;high_drive<=1;end
                8:cs1_n<=0;
                16:ad_drive<=writing;
                24:begin rd_n<=writing;wr_n<=!writing;end
                43:begin
                    rd_n<=1;wr_n<=1;
                    // Shift each sampled SIO bit in at the top, as it is sent.
                    if(!writing)shift<={ad_in[1],shift[55:1]};
                end
                51:begin cs1_n<=1;ad_drive<=0;high_drive<=0;end
                59:active<=0;
                default:;
            endcase
        end else case(stage)
            IDLE:if(start)begin
                busy<=1;valid<=0;datetime<=0;step<=0;stage<=OPEN;
            end
            OPEN:begin
                // Enable reads, drive all three pins, then select the chip.
                case(step)
                    0:access(1,CONTROL,4'd1);
                    1:access(1,DIRECTION,4'd7);
                    2:access(1,DATA,4'd1);
                    default:access(1,DATA,4'd5);
                endcase
                step<=step+1'b1;
                if(step==3)begin step<=0;index<=7;stage<=COMMAND;end
            end
            COMMAND:begin
                // Command bits go out most significant first: SCK low twice,
                // then high, with the bit on SIO.
                access(1,DATA,{2'b01,command[index[2:0]],step==2});
                step<=step==2 ? 3'd0 : step+1'b1;
                if(step==2)begin
                    if(index==0)stage<=TURN;
                    else index<=index-1'b1;
                end
            end
            TURN:begin access(1,DIRECTION,4'd5);index<=0;step<=0;stage<=BITS;end
            BITS:begin
                // Data comes back least significant bit first.
                access(step!=3,DATA,{3'b010,step==2});
                step<=step==3 ? 3'd0 : step+1'b1;
                if(step==3)begin
                    if(index==data_bits)stage<=CLOSE;
                    else index<=index+1'b1;
                end
            end
            CLOSE:begin
                access(1,DATA,4'd1);
                step<=step+1'b1;
                if(step==1)begin
                    step<=0;
                    if(datetime)stage<=FINISH;
                    else begin status<=shift[55:48];datetime<=1;stage<=OPEN;end
                end
            end
            FINISH:begin
                access(1,step==0 ? DIRECTION : CONTROL,4'd0);
                step<=step+1'b1;
                if(step==1)stage<=CHECK;
            end
            default:begin
                busy<=0;done<=1;stage<=IDLE;
                // Bit 7 of the status is set after the battery has run out.
                valid<=!status[7] && bcd_ok(shift[7:0],8'h00,8'h99) && bcd_ok(shift[15:8],8'h01,8'h12) &&
                    bcd_ok(shift[23:16],8'h01,8'h31) && shift[31:24]<=8'h06 && bcd_ok(hour,8'h00,8'h23) &&
                    bcd_ok(shift[47:40],8'h00,8'h59) && bcd_ok(shift[55:48] & 8'h7f,8'h00,8'h59);
            end
        endcase
    end
endmodule

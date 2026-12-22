// Read a Play Cartridge game's S-3511 clock once, between the ROM copy and the
// save import, so the emulated clock starts from the cartridge's own time.
// It only reads: the chip is sent its status and date/time read commands, as
// Pokemon Emerald does (pokeemerald siirtc.c), and its time is never set.
// The GPIO registers are left as after power-on (data, direction, control 0).
// `valid` holds only for a powered chip with a well-formed date and time.
module gba_gamepak_clock_read (
    input wire clk,reset,start,
    output reg busy=0,
    output reg done=0,
    output reg valid=0,
    // {second,minute,hour (24 h),5'd0,weekday,day,month,year}, BCD, and the
    // status byte as the emulated clock keeps it.
    output reg [55:0] calendar=0,
    output reg [7:0] control=0,
    // gba_gamepak_native_bus
    output reg bus_request=0,
    output reg bus_write=0,
    output reg [26:0] bus_address=0,
    output reg [31:0] bus_wdata=0,
    input wire bus_ready,bus_response,
    output wire bus_consume,
    input wire [31:0] bus_rdata
);
    localparam [7:0] READ_STATUS=8'h63,READ_DATETIME=8'h65;
    localparam [26:0] DATA=27'h0c4,DIRECTION=27'h0c6,CONTROL=27'h0c8;
    // GPIO data bits: 0 SCK, 1 SIO, 2 CS.
    localparam IDLE=0,OPEN=1,COMMAND=2,TURN=3,BITS=4,CLOSE=5,FINISH=6,CHECK=7;
    reg [2:0] stage=IDLE;
    reg [2:0] step=0;
    reg [5:0] index=0;
    reg datetime=0;
    reg [7:0] status=0;
    reg [55:0] shift=0;
    reg waiting=0;
    assign bus_consume=waiting && !bus_request;
    function automatic bcd_ok(input [7:0] value,input [7:0] low,high);
        bcd_ok=value[3:0]<10 && value[7:4]<10 && value>=low && value<=high;
    endfunction
    // The emulated clock keeps hours in 24-hour form. In 12-hour mode bit 7
    // is PM; in 24-hour mode it is set from noon and is not part of the hour.
    wire [7:0] hour_raw=shift[39:32];
    wire [7:0] hour_base=(hour_raw & 8'h3f)==8'h12 && !status[6] ? 8'h00 : hour_raw & 8'h3f;
    wire [7:0] hour=status[6] || !hour_raw[7] ? hour_base :
        (hour_base[3:0]>=8 ? hour_base+8'h18 : hour_base+8'h12);
    wire [7:0] command=datetime ? READ_DATETIME : READ_STATUS;
    wire [5:0] data_bits=datetime ? 6'd55 : 6'd7;
    task automatic put(input [26:0] address,input [3:0] value);
        begin bus_request<=1;bus_write<=1;bus_address<=address;bus_wdata<={28'd0,value};waiting<=1;end
    endtask
    always @(posedge clk) begin
        done<=0;
        if(reset)begin
            busy<=0;valid<=0;stage<=IDLE;bus_request<=0;waiting<=0;
        end else if(waiting)begin
            // One bus access at a time: wait for its response, then go on.
            if(bus_request && bus_ready)bus_request<=0;
            if(!bus_request && bus_response)waiting<=0;
        end else case(stage)
            IDLE:if(start)begin
                busy<=1;valid<=0;datetime<=0;step<=0;stage<=OPEN;
            end
            OPEN:begin
                // Enable reads, drive all three pins, then select the chip.
                case(step)
                    0:put(CONTROL,4'd1);
                    1:put(DIRECTION,4'd7);
                    2:put(DATA,4'd1);
                    default:put(DATA,4'd5);
                endcase
                step<=step+1'b1;
                if(step==3)begin step<=0;index<=7;stage<=COMMAND;end
            end
            COMMAND:begin
                // Command bits go out most significant first: SCK low twice,
                // then high, with the bit on SIO.
                put(DATA,{2'b01,command[index[2:0]],step==2});
                step<=step==2 ? 3'd0 : step+1'b1;
                if(step==2)begin
                    if(index==0)stage<=TURN;
                    else index<=index-1'b1;
                end
            end
            TURN:begin put(DIRECTION,4'd5);index<=0;step<=0;stage<=BITS;end
            BITS:begin
                // Data comes back least significant bit first.
                if(step<3)put(DATA,{3'b010,step==2});
                else begin bus_request<=1;bus_write<=0;bus_address<=DATA;waiting<=1;end
                step<=step==3 ? 3'd0 : step+1'b1;
                if(step==3)begin
                    if(index==data_bits)stage<=CLOSE;
                    else index<=index+1'b1;
                end
            end
            CLOSE:begin
                put(DATA,4'd1);
                step<=step+1'b1;
                if(step==1)begin
                    step<=0;
                    if(datetime)stage<=FINISH;
                    else begin status<=shift[55:48];datetime<=1;stage<=OPEN;end
                end
            end
            FINISH:begin
                put(step==0 ? DIRECTION : CONTROL,4'd0);
                step<=step+1'b1;
                if(step==1)stage<=CHECK;
            end
            default:begin
                busy<=0;done<=1;stage<=IDLE;
                calendar<={shift[55:48] & 8'h7f,shift[47:40],hour,5'd0,shift[26:24],shift[23:0]};
                control<=status & 8'h6a;
                // Bit 7 of the status is set after the battery has run out.
                valid<=!status[7] && bcd_ok(shift[7:0],8'h00,8'h99) && bcd_ok(shift[15:8],8'h01,8'h12) &&
                    bcd_ok(shift[23:16],8'h01,8'h31) && shift[31:24]<=8'h06 && bcd_ok(hour,8'h00,8'h23) &&
                    bcd_ok(shift[47:40],8'h00,8'h59) && bcd_ok(shift[55:48] & 8'h7f,8'h00,8'h59);
            end
        endcase
        // Shift each sampled SIO bit in at the top, as the chip sends it.
        if(waiting && !bus_request && bus_response && !bus_write)shift<={bus_rdata[1],shift[55:1]};
    end
endmodule

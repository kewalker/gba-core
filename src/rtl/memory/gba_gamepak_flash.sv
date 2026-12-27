// Byte-wide Game Pak save bus. AD holds the 16-bit byte address; the high
// address bank carries data. The ROM select stays inactive for every command.
//
// BANKED (128 KiB Flash): the top address bit selects one of two 64 KiB
// banks. Before an access to a large chip in a different bank, the engine
// issues the bank command (AA@5555, 55@2AAA, B0@5555, bank@0000). The bank is
// re-established at the start of every enabled pass. Small chips never see it.
//
// ROM_BANK: reproduction boards that answer BF5B, BF4B or BF6D take the bank as
// a halfword write to ROM address 0x1000000 (0x09000000 on the GBA) instead.
// The address is latched by /CS1 first, then the bank goes out on AD.
// IDENTIFY needs no bank and sends no bank command, so the caller can learn
// the chip before it chooses the method.
//
// IDENTIFY follows the game library (FLASH1M_V103 ReadFlashId): it waits
// ID_DELAY_CYCLES after entering ID mode before reading the ID, leaves with
// F0 written twice, and waits again. A Sanyo LE26FV10N1TS read sooner can
// return a wrong ID, and the save was then treated as an unsupported chip.
//
// Some reproduction cartridges hold SRAM although the ROM names a Flash chip,
// and Flash commands are plain data writes there. Before the first command of
// a pass the engine keeps the bytes at 5555 and 2AAA, sends the harmless reset
// (AA, 55, F0) and reads both again. SRAM returns F0 and 55: both bytes are put
// back, no command is sent, reads continue, and IDENTIFY reports ID 0, which
// callers treat as an unsupported chip.
//
// Atmel AT29LV512 (ID 3D1F) has no erase: it writes whole 128-byte pages. The
// caller programs all 128 bytes of a page in order. The first sends the unlock
// (AA, 55, A0), the rest follow it directly, and the last waits
// ID_DELAY_CYCLES (about 10 ms, the write cycle) before it is polled. A read
// sooner could fall in the time the chip still accepts bytes for the page.
module gba_gamepak_flash #(
    parameter integer GUARD_CYCLES=20,
    parameter integer ACCESS_CYCLES=20,
    parameter integer POLL_LIMIT=1048575,
    // The library's 20,000-iteration delay, about 10 ms; 74.25 MHz clocks.
    parameter integer ID_DELAY_CYCLES=742500,
    parameter bit LATCH_REQUEST=1,
    parameter bit LINEAR_SAVE=0,
    parameter bit BANKED=0,
    parameter integer ADDRESS_BITS=16
)(
    input wire clk,enable,request,
    input wire linear_save,
    input wire large_chip,
    input wire rom_bank,
    input wire [1:0] operation,
    input wire [ADDRESS_BITS-1:0] address,
    input wire [7:0] write_data,data_in,
    output wire ready,
    output reg done=0,
    output reg error=0,
    output reg [7:0] read_data=0,
    output reg [15:0] chip_id=0,
    output reg [15:0] pin_address=0,
    output reg [7:0] pin_data=0,
    output wire address_drive,data_drive,cs1_n,cs2_n,rd_n,wr_n
);
    localparam READ=0, IDENTIFY=1, PROGRAM=2, ERASE=3;
    localparam IDLE=0, DECODE=1, SETUP=2, ACCESS=3, HOLD=4, RELEASE=5, RESULT=6, PAUSE=7;
    initial if(ID_DELAY_CYCLES>POLL_LIMIT)$error("ID delay exceeds the poll counter");
    localparam integer MAX_WAIT=GUARD_CYCLES>ACCESS_CYCLES ? GUARD_CYCLES : ACCESS_CYCLES;
    reg [2:0] phase=IDLE;
    reg [$clog2(MAX_WAIT+1)-1:0] ticks;
    reg [$clog2(POLL_LIMIT+1)-1:0] polls;
    reg [1:0] job;
    reg [2:0] step;
    reg [ADDRESS_BITS-1:0] held_address;
    reg [7:0] held_data,sample;
    wire [ADDRESS_BITS-1:0] full_address=LATCH_REQUEST ? held_address : address;
    // Within a bank, the chip sees the low address bits only.
    wire [15:0] job_address=BANKED ? 16'(full_address[ADDRESS_BITS-2:0]) : 16'(full_address);
    wire target_bank=BANKED && full_address[ADDRESS_BITS-1];
    reg bank=0,bank_known=0,banking=0;
    wire [7:0] job_data=LATCH_REQUEST ? held_data : write_data;
    wire linear=LINEAR_SAVE && linear_save;
    reg writing=0,compare_poll;
    reg exit_again=0,pause_done=0;
    reg probing=0,probed=0,restoring=0,plain_sram=0,first_changed=0;
    reg [7:0] kept_5555,kept_2aaa;
    wire needs_bank=BANKED && large_chip && !plain_sram && operation!=IDENTIFY && (!bank_known || bank!=(BANKED && address[ADDRESS_BITS-1]));
    reg bus_active=0,read_strobe=0,write_strobe=0;
    // One select register each, so neither pin can glitch as a cycle starts.
    reg save_select=0,rom_select=0;
    wire rom_banking=BANKED && banking && rom_bank && !probing;
    wire rom_address_step=rom_banking && step==0;
    reg previous_toggle;
    reg [7:0] manufacturer;
    // Known once IDENTIFY has run, which every commit does before it writes.
    wire paged=chip_id==16'h3d1f && !linear && !(BANKED && large_chip);
    assign ready=enable && phase==IDLE;
    assign address_drive=enable && bus_active;
    assign data_drive=address_drive && writing;
    assign cs1_n=!enable || !rom_select;
    assign cs2_n=!enable || !save_select;
    assign rd_n=!enable || !read_strobe;
    assign wr_n=!enable || !write_strobe;

    always @(posedge clk)begin
        done<=0;
        if(!enable)begin
            phase<=IDLE;error<=0;bus_active<=0;read_strobe<=0;write_strobe<=0;
            bank_known<=0;banking<=0;save_select<=0;rom_select<=0;
            probing<=0;probed<=0;restoring<=0;plain_sram<=0;
        end
        else case(phase)
            IDLE:if(request)begin
                job<=operation;held_address<=address;held_data<=write_data;
                step<=paged && operation==PROGRAM && address[6:0]!=0 ? 3'd3 : 3'd0;
                polls<=0;compare_poll<=0;error<=0;exit_again<=0;phase<=DECODE;
                banking<=needs_bank;
                probing<=!linear && !probed && (needs_bank || operation==IDENTIFY);
                if(plain_sram && operation==IDENTIFY)begin chip_id<=0;done<=1;phase<=IDLE;end
            end
            DECODE:begin
                pin_address<=job_address;pin_data<=job_data;writing<=0;
                if(probing)begin
                    writing<=restoring || (step>=2 && step<=4);
                    pin_address<=step==1 || step==3 || step==6 ? 16'h2aaa : 16'h5555;
                    pin_data<=restoring ? (step==0 ? kept_5555 : kept_2aaa) :
                        step==2 ? 8'haa : step==3 ? 8'h55 : 8'hf0;
                end
                else if(rom_banking)begin
                    writing<=1;pin_data<=8'h80;
                    pin_address<=step==0 ? 16'd0 : {15'd0,target_bank};
                end
                else if(BANKED && banking)begin
                    writing<=1;
                    case(step)
                        0:begin pin_address<=16'h5555;pin_data<=8'haa;end
                        1:begin pin_address<=16'h2aaa;pin_data<=8'h55;end
                        2:begin pin_address<=16'h5555;pin_data<=8'hb0;end
                        default:begin pin_address<=16'h0000;pin_data<={7'd0,target_bank};end
                    endcase
                end
                else if(linear)writing<=job==PROGRAM && step==0;
                else if(job!=READ)case(step)
                    0:begin pin_address<=16'h5555;pin_data<=8'haa;writing<=1;end
                    1:begin pin_address<=16'h2aaa;pin_data<=8'h55;writing<=1;end
                    2:begin
                        pin_address<=16'h5555;writing<=1;
                        pin_data<=job==IDENTIFY ? 8'h90 : job==PROGRAM ? 8'ha0 : 8'h80;
                    end
                    3:case(job)
                        IDENTIFY:pin_address<=0;
                        PROGRAM:writing<=1;
                        default:begin pin_address<=16'h5555;pin_data<=8'haa;writing<=1;end
                    endcase
                    4:case(job)
                        IDENTIFY:pin_address<=1;
                        ERASE:begin pin_address<=16'h2aaa;pin_data<=8'h55;writing<=1;end
                        default:begin end
                    endcase
                    5:begin
                        writing<=1;
                        if(job==IDENTIFY)begin pin_address<=16'h5555;pin_data<=8'haa;end
                        else pin_data<=8'h30;
                    end
                    6:if(job==IDENTIFY)begin pin_address<=16'h2aaa;pin_data<=8'h55;writing<=1;end
                    7:begin pin_address<=16'h5555;pin_data<=8'hf0;writing<=1;end
                endcase
                bus_active<=1;save_select<=!rom_banking;ticks<=GUARD_CYCLES-1;phase<=SETUP;
            end
            SETUP:if(ticks!=0)ticks<=ticks-1'b1;
                else begin
                    read_strobe<=!writing;write_strobe<=writing && !rom_address_step;
                    if(rom_banking)rom_select<=1;
                    ticks<=ACCESS_CYCLES-1;phase<=ACCESS;
                end
            ACCESS:if(ticks!=0)ticks<=ticks-1'b1;
                else begin
                    read_strobe<=0;write_strobe<=0;sample<=data_in;
                    ticks<=GUARD_CYCLES-1;phase<=HOLD;
                end
            HOLD:if(ticks!=0)ticks<=ticks-1'b1;
                else begin
                    // The ROM bus stays selected from its address to its data.
                    if(!rom_address_step)begin bus_active<=0;save_select<=0;rom_select<=0;end
                    ticks<=GUARD_CYCLES-1;phase<=RELEASE;
                end
            RELEASE:if(ticks!=0)ticks<=ticks-1'b1;else phase<=RESULT;
            RESULT:begin
                phase<=DECODE;
                if(probing)begin
                    step<=step+1'b1;
                    if(restoring)begin
                        if(step==1)begin
                            step<=0;probing<=0;restoring<=0;probed<=1;plain_sram<=1;banking<=0;
                            if(job==IDENTIFY)begin chip_id<=0;phase<=IDLE;done<=1;end
                        end
                    end else case(step)
                        0:kept_5555<=sample;
                        1:kept_2aaa<=sample;
                        // An Atmel chip needs its write cycle time after a reset.
                        4:begin polls<=0;pause_done<=0;phase<=PAUSE;end
                        5:first_changed<=sample==8'hf0;
                        6:begin
                            step<=0;
                            if(first_changed && sample==8'h55 && {kept_5555,kept_2aaa}!=16'hf055)restoring<=1;
                            else begin probing<=0;probed<=1;polls<=0;end
                        end
                        default:begin end
                    endcase
                end
                else if(BANKED && banking)begin
                    if(step==(rom_bank ? 3'd1 : 3'd3))begin step<=0;banking<=0;bank<=target_bank;bank_known<=1;end
                    else step<=step+1'b1;
                end
                else if(job==READ)begin read_data<=sample;phase<=IDLE;done<=1;end
                else if(linear)begin
                    if(job!=PROGRAM || !writing)begin
                        phase<=IDLE;done<=1;error<=job!=PROGRAM || sample!=job_data;
                    end else step<=1;
                end
                else if(job==IDENTIFY)begin
                    step<=step+1'b1;
                    if(step==3)manufacturer<=sample;
                    if(step==4)chip_id<={sample,manufacturer};
                    // Wait in ID mode before the ID is read.
                    if(step==2)begin polls<=0;pause_done<=0;phase<=PAUSE;end
                    // Leave with F0 twice, then wait before the next command.
                    if(step==7)begin
                        step<=7;exit_again<=1;
                        if(exit_again)begin polls<=0;pause_done<=1;phase<=PAUSE;end
                    end
                end else if(writing)begin
                    step<=step+1'b1;
                    if(paged && step==3)begin
                        if(full_address[6:0]!=7'h7f)begin phase<=IDLE;done<=1;end
                        else begin polls<=0;pause_done<=0;phase<=PAUSE;end
                    end
                end
                else if(compare_poll && previous_toggle==sample[6] &&
                    (job==ERASE ? sample==8'hff : sample==job_data))begin
                    phase<=IDLE;done<=1;
                end else if(polls==POLL_LIMIT)begin
                    phase<=IDLE;done<=1;error<=1;
                end else begin
                    polls<=polls+1'b1;previous_toggle<=sample[6];compare_poll<=1;
                end
            end
            PAUSE:if(polls!=ID_DELAY_CYCLES)polls<=polls+1'b1;
                else if(pause_done)begin phase<=IDLE;done<=1;end
                else phase<=DECODE;
            default:phase<=IDLE;
        endcase
    end
endmodule

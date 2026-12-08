`timescale 1ns/1ps
// Fast-forward palette replay in the memory map: an HBlank DMA gradient into
// a palette word is tracked (address, shadow value, valid halves), and while
// the replay draws, the BG, second BG, OBJ and backdrop lookups of the
// recorded word take the recorded value. The tracked word is released after
// a frame without visible-line writes.
module gba_ff_palette_replay_tb;
    reg clk=0,reset=1,req=0,write=0;
    reg [31:0] addr=0,wdata=0;
    reg [8:0] bg_addr=0,obj_addr=0,second_addr=0;
    reg [41:0] drawn=0;
    reg replaying=0;
    wire ready;
    wire [15:0] bg_data,obj_data,second_data,backdrop;
    wire [41:0] live;
    always #5 clk=~clk;
    gba_memory_map #(.NATIVE_TIMING(1)) dut(.clk,.reset,.render_clk(clk),.bios_load_clk(clk),
        .req,.write,.addr,.wdata,.size(2'b10),.ready,
        .bios_load_write(1'b0),.bios_load_addr(12'd0),.bios_load_wdata(32'd0),
        .cart_ready(1'b0),.cart_rdata(32'd0),.ewram_ready(1'b0),.ewram_rdata(32'd0),.controller_keys(10'h3ff),
        .ppu_bg_palette_read_addr(bg_addr),.ppu_bg_palette_rdata(bg_data),
        .ppu_obj_palette_read_addr(obj_addr),.ppu_obj_palette_rdata(obj_data),
        .ppu_second_palette_read_addr(second_addr),.ppu_second_palette_rdata(second_data),
        .ppu_backdrop_color(backdrop),
        .ff_palette_live(live),.ff_palette_drawn(drawn),.ff_palette_replaying(replaying));
    task store(input [31:0] a,d);
        @(negedge clk);addr=a;wdata=d;write=1;req=1;
        do @(posedge clk);while(!ready);
        @(negedge clk);req=0;write=0;
    endtask
    // Present all three lookup addresses and wait out the RAM pipeline.
    task look(input [8:0] bg,obj,second);
        @(negedge clk);bg_addr=bg;obj_addr=obj;second_addr=second;
        repeat(5) @(negedge clk);
    endtask
    task expect16(input [15:0] got,want,input [8*24-1:0] what);
        if(got!==want) $fatal(1,"%0s: %h, expected %h",what,got,want);
    endtask
    integer i,checks=0,frame_ends=0;
    always @(posedge clk) if(!reset && dut.vblank_trigger) frame_ends=frame_ends+1;
    initial begin
        repeat(3) @(negedge clk);reset=0;
        for(i=0;i<240;i=i+1) store(32'h03000200+4*i,{16'h4000+16'(i),16'h1000+16'(i)});
        store(32'h05000000,32'h00005555);  // backdrop word
        store(32'h05000204,32'h33334444);  // OBJ palette word 129
        // Let any word these setup writes claimed be released first.
        i=frame_ends;
        wait(frame_ends==i+2);@(negedge clk);
        if(live[41:40]!==2'b00) $fatal(1,"setup palette write still tracked: %h",live);
        // HBlank DMA0: IWRAM table -> palette word 1, word, repeat, fixed destination.
        store(32'h040000b0,32'h03000200);
        store(32'h040000b4,32'h05000004);
        store(32'h040000b8,32'ha6400001);
        for(i=0;i<20;i=i+1) begin
            wait(dut.dma_active);wait(!dut.dma_active);@(negedge clk);
            // The tracked word follows the gradient word exactly.
            if(live!=={2'b11,8'd1,dut.palette_storage.mem[1]})
                $fatal(1,"tracked word %h after HBlank DMA %0d, palette word 1 %h",live,i,dut.palette_storage.mem[1]);
            checks=checks+1;
        end
        // Mid-line: replay off shows the RAM; replay on shows the record.
        wait(dut.dma_active);wait(!dut.dma_active);@(negedge clk);
        drawn={2'b11,8'd1,32'hbeefcafe};
        look(9'd4,9'd4,9'd4);
        expect16(bg_data,dut.palette_storage.mem[1][15:0],"live BG low half");
        expect16(second_data,dut.palette_storage.mem[1][15:0],"live second BG low half");
        expect16(obj_data,16'h4444,"live OBJ low half");
        replaying=1;
        look(9'd4,9'd4,9'd4);
        expect16(bg_data,16'hcafe,"replayed BG low half");
        expect16(second_data,16'hcafe,"replayed second BG low half");
        expect16(obj_data,16'h4444,"OBJ word 129 is not the record");
        look(9'd6,9'd6,9'd6);
        expect16(bg_data,16'hbeef,"replayed BG high half");
        expect16(second_data,16'hbeef,"replayed second BG high half");
        expect16(obj_data,16'h3333,"OBJ word 129 high half is not the record");
        // Only the valid half is replaced.
        drawn={2'b10,8'd1,32'hbeefcafe};
        look(9'd4,9'd4,9'd4);
        expect16(bg_data,dut.palette_storage.mem[1][15:0],"invalid low half stays live");
        look(9'd6,9'd6,9'd6);
        expect16(bg_data,16'hbeef,"valid high half replayed");
        // An OBJ palette record replaces OBJ lookups only.
        drawn={2'b11,8'd129,32'h12345678};
        look(9'd4,9'd4,9'd4);
        expect16(obj_data,16'h5678,"replayed OBJ low half");
        expect16(bg_data,dut.palette_storage.mem[1][15:0],"BG word 1 is not the OBJ record");
        // Backdrop (palette entry 0).
        drawn={2'b01,8'd0,32'h00007777};
        @(negedge clk);
        expect16(backdrop,16'h7777,"replayed backdrop");
        replaying=0;
        @(negedge clk);
        expect16(backdrop,16'h5555,"live backdrop");
        look(9'd4,9'd4,9'd4);
        expect16(bg_data,dut.palette_storage.mem[1][15:0],"live BG after replay");
        checks=checks+1;
        // Stop the gradient: the word is released after a frame without
        // visible-line writes to it.
        store(32'h040000b8,32'h0);
        i=frame_ends;
        wait(frame_ends==i+2);@(negedge clk);
        if(live[41:40]!==2'b00) $fatal(1,"tracked word not released after a frame without writes: %h",live);
        $display("PASS: fast-forward palette replay, %0d gradient lines tracked, BG/second/OBJ/backdrop overrides, release after an idle frame",checks);
        $finish;
    end
    initial begin #80000000;$fatal(1,"fast-forward palette replay timeout");end
endmodule

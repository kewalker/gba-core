`timescale 1ns/1ps
// A guest raster runs faster than scanout, setting per-line affine values
// that freeze in its VBlank. While accelerated, every visible scanout line
// must see the values of its own line number; at 1x the live values pass.
// While the replayed values are drawn they change only in horizontal blank.
// With the real clocks, a guest that rewrites every line each frame never
// writes an entry within 2 ns of a read of that entry, and still records
// every line exactly once per guest frame with that line's values. These
// checks record at the line start (RECORD_DOT=0); the write window does not
// depend on where in the line the record falls.
// A register written just after each line starts (a VCount IRQ split) shows
// on that line when recording mid-line (RECORD_DOT=120), and on the next
// line when recording at the line start (negative control).
module gba_ff_raster_replay_tb;
    reg cpu_clk=0,video_clk=0,reset=1,clocks=1;
    initial while(clocks) #3 cpu_clk=~cpu_clk;   // asynchronous to the raster clock
    initial while(clocks) #10 video_clk=~video_clk;

    // Scanout: 308 dots x 228 lines, one dot per raster clock.
    reg [8:0] x=0; reg [7:0] y=0;
    always @(posedge video_clk) if(!reset) begin
        if(x==307) begin x<=0; y<=y==227 ? 8'd0 : y+1'b1; end else x<=x+1'b1;
    end

    // Guest: a line every GUEST_LINE cpu clocks; values tag {frame,line}.
    integer guest_line_clocks=0;
    integer GUEST_LINE=1000;
    reg [7:0] guest_line=0,frame=0;
    reg [27:0] bg2x=0,bg2y=0,bg3x=0,bg3y=0;
    reg [15:0] bg2pa=0,bg2pc=0,bg3pa=0,bg3pc=0;
    reg accelerated=0;
    reg [7:0] next,f;
    always @(posedge cpu_clk) if(!reset) begin
        if(guest_line_clocks>=GUEST_LINE-1) begin
            guest_line_clocks<=0;
            guest_line<=guest_line==227 ? 8'd0 : guest_line+1'b1;
            if(guest_line==227) frame<=frame+1'b1;
            // HBlank DMA and reference steps: values change only for the
            // visible lines; VBlank keeps the last line's values.
            if(guest_line==227 || guest_line<159) begin
                next=guest_line==227 ? 8'd0 : guest_line+1'b1;
                f=guest_line==227 ? frame+1'b1 : frame;
                bg2x<={12'h2a0,f,next}; bg2y<={12'h2b0,f,next};
                bg3x<={12'h3a0,f,next}; bg3y<={12'h3b0,f,next};
                bg2pa<={f,next}; bg2pc<={f,next}^16'h5555;
                bg3pa<={f,next}^16'h00ff; bg3pc<={f,next}^16'hff00;
            end
        end else guest_line_clocks<=guest_line_clocks+1;
    end
    // The guest's dot in its line, and a register written LATE_DOT dots into
    // each visible line with that line's number, as an IRQ handler would.
    localparam integer LATE_DOT=20;
    wire [8:0] guest_dot=9'(guest_line_clocks*308/GUEST_LINE);
    reg [15:0] late_value=0;
    always @(posedge cpu_clk) if(!reset && guest_line<160 && guest_dot==LATE_DOT)
        late_value<={frame,guest_line};

    wire [27:0] o2x,o2y,o3x,o3y; wire [15:0] o2pa,o2pc,o3pa,o3pc;
    gba_ff_raster_replay #(.WIDTH(176),.RECORD_DOT(0)) dut(.cpu_clk,.cpu_reset(reset),.guest_position({guest_line,9'd0}),.accelerated,
        .live({bg2x,bg2y,bg3x,bg3y,bg2pa,bg2pc,bg3pa,bg3pc}),
        .video_clk,.video_reset(reset),.host_position({y,x}),
        .drawn({o2x,o2y,o3x,o3y,o2pa,o2pc,o3pa,o3pc}));
    wire [15:0] late_mid,late_start;
    gba_ff_raster_replay #(.WIDTH(16)) late_mid_dut(.cpu_clk,.cpu_reset(reset),.guest_position({guest_line,guest_dot}),
        .accelerated,.live(late_value),.video_clk,.video_reset(reset),.host_position({y,x}),.drawn(late_mid));
    gba_ff_raster_replay #(.WIDTH(16),.RECORD_DOT(0)) late_start_dut(.cpu_clk,.cpu_reset(reset),.guest_position({guest_line,guest_dot}),
        .accelerated,.live(late_value),.video_clk,.video_reset(reset),.host_position({y,x}),.drawn(late_start));

    // Check visible pixels: every output field belongs to line y, one frame.
    integer errors=0,checked=0,live_errors=0,live_wrong=0,midline=0;
    reg checking=0;
    always @(posedge video_clk) if(checking && x<240 && y<160) begin
        checked=checked+1;
        if(bg2x[7:0]!==y) live_wrong=live_wrong+1; // what the live registers would show
        if(o2x[7:0]!==y || o2y[7:0]!==y || o3x[7:0]!==y || o3y[7:0]!==y ||
           o2pa[7:0]!==y || (o2pc^16'h5555)!=={o2pa} || (o3pa^16'h00ff)!=={o2pa} ||
           (o3pc^16'hff00)!=={o2pa} || o2x[15:8]!==o2pa[15:8] || o3y[15:8]!==o2pa[15:8] ||
           o2x[27:16]!==12'h2a0 || o2y[27:16]!==12'h2b0 || o3x[27:16]!==12'h3a0 || o3y[27:16]!==12'h3b0) begin
            if(errors<5) $display("mismatch at line %0d dot %0d: bg2x %h pa %h",y,x,o2x,o2pa);
            errors=errors+1;
        end
    end
    integer late_mid_wrong=0,late_start_wrong=0;
    always @(posedge video_clk) if(checking && x<240 && y<160) begin
        if(late_mid[7:0]!==y) begin
            if(late_mid_wrong<5) $display("mid-line record: line %0d dot %0d shows line %0d",y,x,late_mid[7:0]);
            late_mid_wrong=late_mid_wrong+1;
        end
        if(late_start[7:0]!==y) late_start_wrong=late_start_wrong+1;
    end
    // At 1x the outputs are the live registers, whatever the raster says.
    always @(posedge video_clk) if(!accelerated && !reset && dut.use_replay==0) begin
        if(o2x!==bg2x || o3pc!==bg3pc) live_errors=live_errors+1;
    end
    // Replayed values never change while a visible pixel is drawn.
    reg [175:0] drawn_previous=0;
    always @(posedge video_clk) begin
        if(!reset && dut.use_replay && x<240 && y<160 && {o2x,o2y,o3x,o3y,o2pa,o2pc,o3pa,o3pc}!==drawn_previous) begin
            if(midline<5) $display("replayed values changed at line %0d dot %0d",y,x);
            midline=midline+1;
        end
        drawn_previous<={o2x,o2y,o3x,o3y,o2pa,o2pc,o3pa,o3pc};
    end
    task automatic run_frames(input integer n);
        repeat(n*228*308) @(posedge video_clk);
    endtask

    // Real clocks, from one PLL: guest 61.44 MHz with its first edge
    // 6.573 ns after the raster's, raster 12.288 MHz with the PPU's
    // 128/375 dot enable. Four guests share them: three run free at 1.6x,
    // 1.9x and 3.66x (Max, a 20.1 us line), and one is locked to scanout
    // with each line start swept across the guest clock edges around the
    // read of its entry. Every guest records new values every frame.
    localparam integer REAL_GUESTS=4,REAL_FRAMES=102,SETTLE_FRAMES=2;
    localparam realtime NEAR=2.0;
    // At 61.44 MHz the guest clock is exactly five raster clocks with a
    // 6.573 ns phase, so its edges never come within 2 ns of a read: a
    // line start counts as at a read within one guest clock of it.
    localparam realtime NEAR_START=16.5;
    reg real_clocks=0,real_cpu_clk=0,real_video_clk=0,real_reset=1,real_accelerated=1;
    initial begin
        wait(real_clocks);
        forever begin real_video_clk=1; #40.69; real_video_clk=0; #40.69; end
    end
    initial begin
        wait(real_clocks); #6.573;
        forever begin real_cpu_clk=1; #8.138; real_cpu_clk=0; #8.138; end
    end
    reg [8:0] real_phase=0,rx=0; reg [7:0] ry=0;
    integer real_frames=0;
    wire real_advance=real_phase>=9'd247;
    always @(posedge real_video_clk) if(!real_reset) begin
        real_phase<=real_advance ? real_phase-9'd247 : real_phase+9'd128;
        if(real_advance) begin
            if(rx==307) begin
                rx<=0;
                if(ry==227) begin ry<=0; real_frames=real_frames+1; end else ry<=ry+1'b1;
            end else rx<=rx+1'b1;
        end
    end
    wire real_checking=real_frames>=SETTLE_FRAMES;
    integer real_midline[0:REAL_GUESTS-1],real_wrong[0:REAL_GUESTS-1],collisions[0:REAL_GUESTS-1],
        unrecorded[0:REAL_GUESTS-1],miscounted[0:REAL_GUESTS-1],near[0:REAL_GUESTS-1],
        postponed[0:REAL_GUESTS-1],guest_frames[0:REAL_GUESTS-1],live_lines[0:REAL_GUESTS-1];
    genvar g;
    generate for(g=0;g<REAL_GUESTS;g=g+1) begin : real_guest
        reg [7:0] line=0; reg [15:0] frame=0;
        wire [31:0] live={frame,line,8'ha5};
        wire [31:0] drawn;
        wire advance;
        gba_ff_raster_replay #(.WIDTH(32),.RECORD_DOT(0)) dut(.cpu_clk(real_cpu_clk),.cpu_reset(real_reset),.guest_position({line,9'd0}),
            .accelerated(real_accelerated),.live,
            .video_clk(real_video_clk),.video_reset(real_reset),.host_position({ry,rx}),.drawn);
        if(g<3) begin : free
            localparam integer LINE=g==0 ? 2820 : g==1 ? 2375 : 1232;
            integer count=0;
            assign advance=count==LINE-1;
            always @(posedge real_cpu_clk) if(!real_reset) count<=advance ? 0 : count+1;
        end else begin : locked
            // Line L starts a swept number of guest clocks after scanout
            // reaches dot REPLAY_DOT-1 of line L-1: from before its read
            // to well after it, landing on every guest edge around it.
            wire [7:0] upcoming=line==227 ? 8'd0 : line+1'b1;
            reg armed=0; integer delay=0;
            assign advance=armed && delay==0;
            always @(posedge real_cpu_clk) if(!real_reset) begin
                if(!armed) begin
                    if(ry==(upcoming==0 ? 8'd227 : upcoming-1'b1) && rx==253) begin
                        armed<=1; delay<=(integer'(upcoming)+7*integer'(frame))%24;
                    end
                end else if(delay!=0) delay<=delay-1;
                else armed<=0;
            end
        end
        // Guest side: count each entry's writes and check its record as the
        // guest leaves the line, and every record as it leaves line 159. The
        // guest leaves reset on line 0 without a line start, so its first
        // frame is not checked.
        integer writes[0:255],e;
        realtime last_read[0:255],last_write[0:255],last_start[0:255];
        initial for(e=0;e<256;e=e+1) begin writes[e]=0; last_read[e]=-1.0e9; last_write[e]=-1.0e9; last_start[e]=-1.0e9; end
        initial begin
            real_midline[g]=0; real_wrong[g]=0; collisions[g]=0; unrecorded[g]=0; miscounted[g]=0;
            near[g]=0; postponed[g]=0; guest_frames[g]=0; live_lines[g]=0;
        end
        always @(posedge real_cpu_clk) if(!real_reset) begin
            if(dut.write_enable) begin
                if($realtime-last_read[line]<NEAR) collisions[g]=collisions[g]+1;
                last_write[line]=$realtime;
                writes[line]=writes[line]+1;
            end
            if(dut.line_start && line<160) begin
                if($realtime-last_read[line]<NEAR_START) near[g]=near[g]+1;
                last_start[line]=$realtime;
                if(!dut.write_enable) postponed[g]=postponed[g]+1;
            end
            if(advance) begin
                if(guest_frames[g]!=0) begin
                    if(line<160 && dut.lines[line]!==live) unrecorded[g]=unrecorded[g]+1;
                    if(line==159) for(e=0;e<160;e=e+1)
                        if(dut.lines[e]!=={frame,8'(e),8'ha5}) unrecorded[g]=unrecorded[g]+1;
                end
                if(line==227) begin
                    for(e=0;e<256;e=e+1) begin
                        if(guest_frames[g]!=0 && writes[e]!=(e<160 ? 1 : 0)) miscounted[g]=miscounted[g]+1;
                        writes[e]=0;
                    end
                    guest_frames[g]=guest_frames[g]+1;
                    frame<=frame+1'b1;
                end
                line<=line==227 ? 8'd0 : line+1'b1;
            end
        end
        // Raster side: the one read of each line, and what is drawn.
        reg [31:0] drawn_previous=0;
        always @(posedge real_video_clk) if(!real_reset) begin
            if(dut.read_enable) begin
                if($realtime-last_write[dut.next_line]<NEAR) collisions[g]=collisions[g]+1;
                if($realtime-last_start[dut.next_line]<NEAR_START) near[g]=near[g]+1;
                last_read[dut.next_line]=$realtime;
            end
            if(dut.use_replay && rx<240 && ry<160) begin
                if(drawn!==drawn_previous) real_midline[g]=real_midline[g]+1;
                if(real_checking && (drawn[15:8]!==ry || drawn[7:0]!==8'ha5)) real_wrong[g]=real_wrong[g]+1;
            end
            if(!dut.use_replay && rx==0 && ry<160) live_lines[g]=live_lines[g]+1;
            drawn_previous<=drawn;
        end
    end endgenerate
    // Every failed expectation is reported; $finish ends the run only after
    // this time step, so the result line is chosen once at the end.
    integer k;
    reg real_failed=0;
    task automatic real_expect(input bit ok,input string what);
        if(!ok) begin $display("FAIL: real clocks, %s",what); real_failed=1; end
    endtask

    initial begin
        repeat(5) @(posedge video_clk); reset=0;
        // 1x: passthrough. Then 2x (154 raster clocks a line) and 1.5x.
        GUEST_LINE=1000; run_frames(2);
        if(live_errors) begin $display("FAIL: 1x passthrough %0d",live_errors); $finish; end
        accelerated=1; GUEST_LINE=308*20/6/2; run_frames(1);
        checking=1; run_frames(4); checking=0;
        if(errors||checked==0) begin $display("FAIL: 2x replay errors %0d of %0d",errors,checked); $finish; end
        GUEST_LINE=308*20/6*2/3; run_frames(1);
        checking=1; run_frames(4); checking=0;
        if(errors) begin $display("FAIL: 1.5x replay errors %0d of %0d",errors,checked); $finish; end
        // Release: back to live values at a line boundary.
        accelerated=0; run_frames(1);
        if(dut.use_replay!==0) begin $display("FAIL: replay still selected"); $finish; end
        // Negative control: the live registers alone would have shown wrong rows.
        if(live_wrong==0) begin $display("FAIL: negative control saw no live errors"); $finish; end
        if(midline) begin $display("FAIL: replayed values changed during %0d visible pixels",midline); $finish; end
        if(late_mid_wrong) begin $display("FAIL: mid-line record showed another line on %0d pixels",late_mid_wrong); $finish; end
        if(late_start_wrong==0) begin $display("FAIL: negative control: line-start record showed no stale lines"); $finish; end

        // Real clocks. Fast-forward drops partway down one frame and comes
        // back partway down the next.
        clocks=0; real_clocks=1;
        repeat(5) @(posedge real_video_clk); real_reset=0;
        wait(real_frames==40 && ry==80 && rx==100); @(posedge real_cpu_clk); real_accelerated<=0;
        wait(real_frames==41 && ry==30 && rx==17); @(posedge real_cpu_clk); real_accelerated<=1;
        wait(real_frames==REAL_FRAMES);
        for(k=0;k<REAL_GUESTS;k=k+1) begin
            real_expect(real_midline[k]==0,$sformatf("guest %0d: replayed values changed during %0d visible pixels",k,real_midline[k]));
            real_expect(real_wrong[k]==0,$sformatf("guest %0d: %0d replayed pixels from another line",k,real_wrong[k]));
            real_expect(collisions[k]==0,$sformatf("guest %0d: %0d writes within 2 ns of a read of the same entry",k,collisions[k]));
            real_expect(unrecorded[k]==0,$sformatf("guest %0d: %0d records missing as the guest left a line",k,unrecorded[k]));
            real_expect(miscounted[k]==0,$sformatf("guest %0d: %0d entries not written exactly once in a guest frame",k,miscounted[k]));
            real_expect(guest_frames[k]>=REAL_FRAMES-1 && live_lines[k]!=0,
                $sformatf("guest %0d ran %0d frames, %0d live lines",k,guest_frames[k],live_lines[k]));
        end
        real_expect(near[3]!=0 && postponed[3]!=0,
            $sformatf("the locked guest started %0d lines at a read and postponed %0d",near[3],postponed[3]));
        if(!real_failed)
            $display("PASS: ff raster replay, %0d visible pixels checked; live registers wrong on %0d; line-start record stale on %0d; real clocks %0d frames, guest frames %0d/%0d/%0d/%0d, line starts at a read %0d, postponed %0d/%0d/%0d/%0d",
                checked,live_wrong,late_start_wrong,REAL_FRAMES,guest_frames[0],guest_frames[1],guest_frames[2],guest_frames[3],
                near[3],postponed[0],postponed[1],postponed[2],postponed[3]);
        $finish;
    end
endmodule

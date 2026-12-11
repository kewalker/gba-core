// Fast-forward raster replay of per-line display registers.
//
// The affine references (BG2X/Y, BG3X/Y) step on the guest's own line count,
// and HBlank DMA or IRQs rewrite display registers per guest line (affine
// matrices, scroll, windows, blending, layer control), but the PPU draws
// Pocket scanout lines from the live registers. At 1x the two rasters are locked.
// During fast-forward the guest runs ahead and spends part of each scanout
// frame in its own VBlank, where the references stop stepping, so many
// scanout lines repeat one row (perspective maps such as FF IV's world map).
//
// Record each guest line's display state at guest dot RECORD_DOT of that
// line, and while accelerated give scanout line y the state recorded for
// guest line y. At 1x a register write lands mid-line and shows from that
// pixel on, so a game that changes a register just after a line starts (a
// VCount IRQ split, or an HBlank IRQ handler that runs past HBlank) shows the
// new value on most of that line. Recording at the line start would draw the
// whole line with the old value: a stray line at the split, on the same rows
// every frame (Final Fantasy Tactics Advance menus). Recording mid-line, before
// HBlank (dot 252) where HBlank DMA and IRQs write the next line's values,
// gives the line the value that covers most of it at 1x. The affine references
// step in HBlank, so they are the same anywhere in the visible line.
// RECORD_DOT=0 records at the line start.
// Palette, VRAM and OAM are memory and are not replayed. At 1x
// the live registers pass straight through, unchanged.
//
// The write side runs on the guest execution clock, the read side on the
// raster clock. The PPU reads the RAM's registered output directly, with no
// fabric copy. The RAM is read once per scanout line, at dot REPLAY_DOT, just
// after the guest HBlank edge (dot 252) where the live values step at 1x, and
// its output holds that record until the next line's read: each scanout line
// shows the record read in the preceding HBlank, so like the live registers
// the replayed values change only in HBlank. A newer guest frame's record for
// a line already being drawn shows from the next displayed frame.
//
// The write side never writes an entry while it is being sampled. The raster
// side holds sampling from the dot before the read to the dot after it; each
// dot lasts at least two raster clocks (native timing), so the guest sees the
// window open before the read. A record due while the guest sees sampling
// waits for the window to close and then records the registers as they
// stand. That is under a microsecond (a few guest dots), and a guest line
// takes at least 1232 execution clocks (20.1 us), so the record still lands
// well before HBlank on its own line.
module gba_ff_raster_replay #(parameter integer WIDTH=176, parameter integer REPLAY_DOT=254,
    parameter integer RECORD_DOT=120) (
    input wire cpu_clk,cpu_reset,
    input wire [16:0] guest_position, // {line, dot}, cpu_clk
    input wire accelerated, // cpu_clk: fast-forward or its release realignment
    input wire [WIDTH-1:0] live, // cpu_clk registers
    input wire video_clk,video_reset,
    input wire [16:0] host_position, // {line, dot}, video_clk
    output wire [WIDTH-1:0] drawn,
    output wire replaying // video_clk: drawn comes from the record
);

    // One entry per visible guest line, written once the guest reaches
    // RECORD_DOT on that line, or when the sampling window closes if it is
    // open then: the frame reload and the previous line's step have landed.
    (* ramstyle = "M10K, no_rw_check" *) reg [WIDTH-1:0] lines[0:255];
    wire [7:0] guest_line=guest_position[16:9];
    wire [8:0] guest_dot=guest_position[8:0];
    reg [7:0] guest_line_previous=0;
    wire line_start=guest_line!=guest_line_previous;
    // The raster side's sampling window, seen three stages late. A record
    // due inside it waits, unrecorded, until it closes.
    reg sampling=0;
    (* preserve, dont_merge, altera_attribute="-name AUTO_SHIFT_REGISTER_RECOGNITION OFF; -name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [2:0] sampling_sync=0;
    // This guest line's entry is written. The guest leaves reset on line 0
    // without a line start, so that line is not recorded in its first frame.
    reg recorded=1;
    wire write_due=!cpu_reset && (line_start || !recorded) && guest_dot>=9'(RECORD_DOT) && guest_line<8'd160;
    wire write_enable=write_due && !sampling_sync[2];
    always @(posedge cpu_clk) begin
        guest_line_previous<=cpu_reset ? 8'd0 : guest_line;
        sampling_sync<={sampling_sync[1:0],sampling};
        if(cpu_reset) recorded<=1;
        else if(line_start) recorded<=write_enable;
        else if(write_enable) recorded<=1;
        if(write_enable)
            lines[guest_line]<=live;
    end

    wire [7:0] host_line=host_position[16:9];
    wire [8:0] host_dot=host_position[8:0];
    // The PPU's next line, the one this line's HBlank prepares.
    wire [7:0] next_line=host_line>=8'd227 ? 8'd0 : host_line+1'b1;
    // One read per line, on the first clock of dot REPLAY_DOT. The RAM output
    // holds it until the next line's read.
    reg read_done=0;
    wire read_enable=host_dot==9'(REPLAY_DOT) && !read_done;
    reg [WIDTH-1:0] read_data;
    reg accelerated_cpu=0;
    always @(posedge cpu_clk) accelerated_cpu<=cpu_reset ? 1'b0 : accelerated;
    (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [1:0] accelerated_sync;
    reg use_replay;
    always @(posedge video_clk) begin
        if(read_enable) read_data<=lines[next_line];
        read_done<=host_dot==9'(REPLAY_DOT);
        // Registered, so it rises a clock into the dot before the read and
        // falls a clock into the dot after it.
        sampling<=host_dot>=9'(REPLAY_DOT-1) && host_dot<=9'(REPLAY_DOT);
        if(video_reset) begin
            accelerated_sync<=0;use_replay<=0;
        end else begin
            accelerated_sync<={accelerated_sync[0],accelerated_cpu};
            // Switch sources in HBlank, once the next line's entry is out.
            if(host_dot==9'(REPLAY_DOT+2)) use_replay<=accelerated_sync[1];
        end
    end
    assign drawn=use_replay ? read_data : live;
    assign replaying=use_replay;
endmodule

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
// Record each guest line's display state at the start of that line, and
// while accelerated give scanout line y the state recorded for guest line y.
// Palette, VRAM and OAM are memory and are not replayed. At 1x
// the live registers pass straight through, unchanged.
//
// The write side runs on the guest execution clock, the read side on the
// raster clock. The PPU reads the RAM's registered output directly, with no
// fabric copy: the read address moves to the next line at dot REPLAY_DOT,
// just after the guest HBlank edge (dot 252) where the live values step at
// 1x, so like the live registers the replayed values change in HBlank. If the
// guest rewrites the entry being drawn, the rest of that line shows the same
// line of the newer guest frame; a write in the very clock of a read can
// corrupt that one read.
module gba_ff_raster_replay #(parameter integer WIDTH=176, parameter integer REPLAY_DOT=254) (
    input wire cpu_clk,cpu_reset,
    input wire [7:0] guest_line,
    input wire accelerated, // cpu_clk: fast-forward or its release realignment
    input wire [WIDTH-1:0] live, // cpu_clk registers
    input wire video_clk,video_reset,
    input wire [16:0] host_position, // {line, dot}, video_clk
    output wire [WIDTH-1:0] drawn,
    output wire replaying // video_clk: drawn comes from the record
);

    // One entry per visible guest line, written as the line begins: the
    // frame reload and the previous line's step have landed by then.
    (* ramstyle = "M10K, no_rw_check" *) reg [WIDTH-1:0] lines[0:255];
    reg [7:0] guest_line_previous=0;
    always @(posedge cpu_clk) begin
        guest_line_previous<=cpu_reset ? 8'd0 : guest_line;
        if(!cpu_reset && guest_line!=guest_line_previous && guest_line<8'd160)
            lines[guest_line]<=live;
    end

    wire [7:0] host_line=host_position[16:9];
    wire [8:0] host_dot=host_position[8:0];
    // From REPLAY_DOT on, the PPU's next line is the one to prepare.
    wire [7:0] read_line=host_dot>=9'(REPLAY_DOT) ? (host_line>=8'd227 ? 8'd0 : host_line+1'b1) : host_line;
    reg [WIDTH-1:0] read_data;
    reg accelerated_cpu=0;
    always @(posedge cpu_clk) accelerated_cpu<=cpu_reset ? 1'b0 : accelerated;
    (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg [1:0] accelerated_sync;
    reg use_replay;
    always @(posedge video_clk) begin
        read_data<=lines[read_line];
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

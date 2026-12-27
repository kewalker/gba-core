// Minimal GBA DMA controller. Four channels expose the standard register
// layout at 040000B0-040000DF and can copy internal memory in 16/32-bit units.
module gba_dma (
    input  logic        clk,
    input  logic        reset,
`ifdef GBK_SAVESTATE
    input wire state_request,state_hold,state_write,
`ifdef GBK_STATE_SERIAL
    input wire state_shift,state_restore,
`endif
    input wire [5:0] state_addr,
    input wire [31:0] state_wdata,
    output wire state_quiescent,state_valid,
    output reg [31:0] state_rdata,
`endif
    input wire cpu_lock,
    input  logic        vblank_trigger, hblank_trigger,
    input wire [1:0] fifo_request,
    input  logic        cfg_req,
    // High only for a write to a DMA register (it implies cfg_req), so the
    // read request's address decode stays off the counters' and latches' paths.
    input  logic        cfg_write,
    input  logic [31:0] cfg_addr,
    input  logic [31:0] cfg_wdata,
    input  logic [1:0]  cfg_size,
    output logic [31:0] cfg_rdata,
    output logic        cfg_ready,
    output logic        active,
    output logic        dma_req,
    output logic        dma_write,
    output logic [1:0]  dma_size,
    output logic [31:0] dma_addr,
    output logic [31:0] dma_wdata,
    input  logic [31:0] dma_rdata,
    input  logic        dma_ready,
    output logic [3:0]  completion_irq,
    output logic [31:0] debug_source, debug_destination, debug_status
);
    logic [31:0] source[0:3], dest[0:3];
    // SAD is a programming latch, separate from the advancing transfer
    // address. Sound drivers stop/re-enable DMA to restart their ring buffer
    // without rewriting SAD. Repeat triggers keep the current address.
    // SAD, DAD and the CNT_L reload are programming latches, read for one
    // channel at a time: the CPU's register channel while idle (register
    // writes and enables happen only then), the active channel while
    // transferring (repeat reloads), and the state channel while frozen.
    // They live in small LUT RAMs with one shared read address instead of
    // 288 flops with per-bit load/ring logic and per-port read muxes. RAM
    // has no reset, so an entry reads zero until it is first written.
    (* ramstyle = "MLAB, no_rw_check" *) logic [27:0] latch_source[0:3];
    (* ramstyle = "MLAB, no_rw_check" *) logic [27:0] latch_dest[0:3];
    (* ramstyle = "MLAB, no_rw_check" *) logic [15:0] latch_reload[0:3];
    logic [3:0] source_written, dest_written, reload_written;
    wire [1:0] latch_channel;
    wire [27:0] programmed_source_q, programmed_dest_q;
    wire [15:0] reload_count_q;
    logic [15:0] count[0:3], control[0:3];
    logic [1:0]  channel;
    logic [1:0]  state;
    logic [31:0] transfer_data;
    // Pending includes the running block and suspended blocks. Repeated
    // blanking triggers coalesce while a block is already pending/running.
    logic [3:0] pending, trigger_requests;
    logic [2:0] fifo_remaining[0:1];
    wire sound_transfer = (channel==1 || channel==2) && control[channel][13:12]==2'b11;
    wire [2:0] sound_remaining = fifo_remaining[channel[1]];
    wire [3:0] enabled = {control[3][15],control[2][15],control[1][15],control[0][15]};
    wire [3:0] eligible = (pending | trigger_requests) & enabled;
    integer triggered_channel;
    integer following_channel;
    integer i;

    localparam ST_IDLE = 2'd0, ST_READ = 2'd1, ST_WRITE = 2'd2;
`ifdef GBK_SAVESTATE
    wire state_draining=state_request===1'b1;
    wire state_frozen=state_hold===1'b1;
    // Finish the current block/burst, then stop launching queued channels.
    // Give the interrupt controller a clock to latch a completion pulse.
    assign state_quiescent=!reset && state_draining && state==ST_IDLE && completion_irq==0;
    assign state_valid=state_quiescent && state_frozen && state_addr<34;
    wire [1:0] state_channel=state_addr[4:3];
`ifdef GBK_STATE_SERIAL
    // Each saved word is a ring of its own flops (LSB first). The register
    // sequencer rotates it exactly its width, so a read leaves it unchanged
    // and a write shifts the image word in. Only bit 0 leaves the block.
    reg state_bit;
    always @*begin
        state_bit=0;
        if(state_addr<32)case(state_addr[2:0])
            0:state_bit=source[state_channel][0];
            1:state_bit=dest[state_channel][0];
            2:state_bit=programmed_source_q[0];
            3:state_bit=programmed_dest_q[0];
            4:state_bit=count[state_channel][0];
            5:state_bit=reload_count_q[0];
            default:state_bit=0;
        endcase
        else state_bit=state_addr==32 ? pending[0] : channel[0];
        state_rdata={31'd0,state_valid && state_bit};
    end
    wire state_in=state_restore ? state_wdata[0] : state_bit;
`else
    always @*begin
        state_rdata=0;
        if(state_valid)begin
            if(state_addr<32)case(state_addr[2:0])
                0:state_rdata=source[state_channel];
                1:state_rdata=dest[state_channel];
                2:state_rdata={4'd0,programmed_source_q};
                3:state_rdata={4'd0,programmed_dest_q};
                4:state_rdata={control[state_channel],count[state_channel]};
                5:state_rdata={16'd0,reload_count_q};
                default:state_rdata=0;
            endcase
            else if(state_addr==32)state_rdata={22'd0,fifo_remaining[1],fifo_remaining[0],pending};
            else state_rdata={30'd0,channel};
        end
    end
`endif
`endif
    wire hit = (cfg_addr[31:8] == 24'h040000) &&
               (cfg_addr[15:0] >= 16'h00B0) && (cfg_addr[15:0] <= 16'h00DF);
    wire [7:0] cfg_byte_offset = cfg_addr[7:0] - 8'hB0;
    // Each channel spans three aligned words. Decode those ranges instead
    // of synthesizing byte-address division and remainder by twelve.
    wire [3:0] cfg_word_index = cfg_byte_offset[5:2];
    wire [1:0] cfg_channel = cfg_word_index >= 9 ? 2'd3 :
                            cfg_word_index >= 6 ? 2'd2 :
                            cfg_word_index >= 3 ? 2'd1 : 2'd0;
    // Subtracting 3*channel modulo four is adding channel modulo four.
    wire [1:0] cfg_local_word = cfg_byte_offset[3:2] + cfg_channel;
    wire [3:0] cfg_offset = {cfg_local_word,cfg_byte_offset[1:0]};
    wire [31:0] unit_bytes = (sound_transfer || control[channel][10]) ? 32'd4 : 32'd2;

    function automatic [15:0] merge_cfg16(
        input logic [15:0] old_value,
        input logic [31:0] write_value,
        input logic [1:0] write_size,
        input logic        high_byte
    );
        begin
            case (write_size)
                2'b00: merge_cfg16 = high_byte
                    ? {write_value[7:0], old_value[7:0]}
                    : {old_value[15:8], write_value[7:0]};
                default: merge_cfg16 = write_value[15:0];
            endcase
        end
    endfunction

    function automatic [31:0] merge_cfg32(
        input logic [31:0] old_value,write_value,
        input logic [1:0] write_size,offset
    );
        logic [31:0] mask;
        begin
            mask=write_size==0 ? (32'hff << (offset*8)) :
                 write_size==1 ? (32'hffff << (offset[1]*16)) : 32'hffffffff;
            merge_cfg32=(old_value & ~mask) |
                ((write_size==2 ? write_value : write_value << (write_size==0 ? offset*8 : offset[1]*16)) & mask);
        end
    endfunction
    wire [15:0] control_mask = cfg_channel==3 ? 16'hffe0 : 16'hf7e0;
    wire [15:0] cfg_control_value = (cfg_offset[1] ?
        merge_cfg16(control[cfg_channel],cfg_wdata,cfg_size,cfg_addr[0]) : cfg_wdata[31:16]) & control_mask;
    wire cfg_control_write = cfg_offset[1] || cfg_size==2;
    wire cfg_enable_rise = cfg_control_value[15] && !control[cfg_channel][15];
    wire cfg_word_transfer = cfg_control_value[10] ||
        ((cfg_channel==1 || cfg_channel==2) && cfg_control_value[13:12]==3);
    wire [31:0] cfg_alignment = cfg_word_transfer ? 32'hfffffffc : 32'hfffffffe;
    wire [31:0] cfg_source_mask = cfg_channel==0 ? 32'h07fffffe : 32'h0ffffffe;
    wire [31:0] cfg_dest_mask = cfg_channel==3 ? 32'h0ffffffe : 32'h07fffffe;
    wire [31:0] cfg_source_value = merge_cfg32({4'd0,programmed_source_q},cfg_wdata,cfg_size,cfg_offset[1:0]) & cfg_source_mask;
    wire [31:0] cfg_dest_value = merge_cfg32({4'd0,programmed_dest_q},cfg_wdata,cfg_size,cfg_offset[1:0]) & cfg_dest_mask;
    // DMA0..2 have 14-bit lengths; DMA3 has a 16-bit length. Zero is
    // the maximum length, represented by modular decrement rather than
    // another counter bit. Completion occurs only when the old value is 1.
    wire [15:0] count_mask = cfg_channel == 2'd3 ? 16'hffff : 16'h3fff;
    wire [15:0] cfg_count_value = merge_cfg16(reload_count_q,
        cfg_wdata, cfg_size, cfg_addr[0]) & count_mask;

    // Programming latch port. The three users never overlap: register writes
    // and enables are taken only while idle, repeat reloads only while
    // transferring, and the state ring only while frozen and quiescent.
`ifdef GBK_SAVESTATE
    wire latch_state_window = state_frozen && state_quiescent;
    assign latch_channel = latch_state_window ? state_channel : state==ST_IDLE ? cfg_channel : channel;
`else
    wire latch_state_window = 1'b0;
    assign latch_channel = state==ST_IDLE ? cfg_channel : channel;
`endif
    assign programmed_source_q = source_written[latch_channel] ? latch_source[latch_channel] : 28'd0;
    assign programmed_dest_q = dest_written[latch_channel] ? latch_dest[latch_channel] : 28'd0;
    assign reload_count_q = reload_written[latch_channel] ? latch_reload[latch_channel] : 16'd0;
    // Register writes (only while idle, as before).
    wire cfg_latch_write = !reset && !latch_state_window && cfg_write && hit && state == ST_IDLE;
    logic source_we, dest_we, reload_we;
    logic [27:0] source_wdata, dest_wdata;
    logic [15:0] reload_wdata;
    always_comb begin
        source_we = cfg_latch_write && cfg_offset < 4;
        dest_we = cfg_latch_write && cfg_offset >= 4 && cfg_offset < 8;
        reload_we = cfg_latch_write && cfg_offset >= 8 && !cfg_offset[1];
        source_wdata = cfg_source_value[27:0];
        dest_wdata = cfg_dest_value[27:0];
        reload_wdata = cfg_count_value;
`ifdef GBK_SAVESTATE
        if (!reset && latch_state_window && state_valid && state_addr < 32) begin
`ifdef GBK_STATE_SERIAL
            // Rotate the addressed word one bit through the ring.
            source_we = state_shift && state_addr[2:0] == 2;
            dest_we = state_shift && state_addr[2:0] == 3;
            reload_we = state_shift && state_addr[2:0] == 5;
            source_wdata = {state_in, programmed_source_q[27:1]};
            dest_wdata = {state_in, programmed_dest_q[27:1]};
            reload_wdata = {state_in, reload_count_q[15:1]};
`else
            source_we = state_write && state_addr[2:0] == 2;
            dest_we = state_write && state_addr[2:0] == 3;
            reload_we = state_write && state_addr[2:0] == 5;
            source_wdata = state_wdata[27:0];
            dest_wdata = state_wdata[27:0];
            reload_wdata = state_wdata[15:0];
`endif
        end
`endif
    end
    always_ff @(posedge clk) begin
        if (source_we) latch_source[latch_channel] <= source_wdata;
        if (dest_we) latch_dest[latch_channel] <= dest_wdata;
        if (reload_we) latch_reload[latch_channel] <= reload_wdata;
    end
    always_ff @(posedge clk) begin
        if (reset) begin
            source_written <= 0; dest_written <= 0; reload_written <= 0;
        end else begin
            if (source_we) source_written[latch_channel] <= 1'b1;
            if (dest_we) dest_written[latch_channel] <= 1'b1;
            if (reload_we) reload_written[latch_channel] <= 1'b1;
        end
    end

    assign active = state != ST_IDLE;
    assign cfg_ready = !cfg_req || !hit || state==ST_IDLE;
    assign dma_req = (state == ST_READ) || (state == ST_WRITE);
    assign dma_write = state == ST_WRITE;
    assign dma_size = (sound_transfer || control[channel][10]) ? 2'b10 : 2'b01;
    // The active address (source while reading, destination while writing)
    // is a register, so the memory map decodes it without the channel and
    // state selection. Only bits 1:0 carry the unit alignment.
    logic [31:0] addr_q;
    wire word_unit = sound_transfer || control[channel][10];
    assign dma_addr = {addr_q[31:2], word_unit ? 1'b0 : addr_q[1], 1'b0};
    assign dma_wdata = transfer_data;
    assign debug_source = source[channel];
    assign debug_destination = dest[channel];
    assign debug_status = {8'b0,count[channel],channel,state,dma_req,dma_write,2'b0};

    always_comb begin
        trigger_requests = 0;
        for (integer n=3;n>=0;n=n-1)
            if (control[n][15] &&
                ((control[n][13:12] == 2'b01 && vblank_trigger) ||
                 (control[n][13:12] == 2'b10 && hblank_trigger) ||
                 ((n==1 || n==2) && control[n][13:12]==2'b11 &&
                   ((dest[n]==32'h040000a0 && fifo_request[0] === 1'b1) ||
                    (dest[n]==32'h040000a4 && fifo_request[1] === 1'b1)))))
                trigger_requests[n] = 1'b1;
    end
    always_comb begin
        triggered_channel = -1;
        following_channel = -1;
        for (integer n=3;n>=0;n=n-1)
            if (eligible[n]) begin
                triggered_channel = n;
                if (n!=channel) following_channel = n;
            end
        // FIFO requests remain levels, sampled again after each four-word
        // burst. Do not queue a stale extra burst while that burst is busy.
    end

`ifdef GBK_SAVESTATE
    wire start_allowed = !state_draining;
`else
    wire start_allowed = 1'b1;
`endif
    // Next active address, mirroring the transitions below. Candidates come
    // from registers; dma_ready selects last.
    // The cartridge counts its own address up during a burst, so a ROM source
    // increments whatever CNT_H asks for.
    wire source_in_rom = source[channel][27] && source[channel][26:25]!=2'b11;
    wire [1:0] source_control = source_in_rom ? 2'b00 : control[channel][8:7];
    wire [31:0] source_stepped = source_control==2'b01 ? source[channel] - unit_bytes :
        source_control==2'b10 ? source[channel] : source[channel] + unit_bytes;
    wire write_done = sound_transfer ? sound_remaining==1 : count[channel]==16'd1;
    // Channel read next after a completed write (when the DMA stays busy).
    wire [1:0] write_next_channel = write_done ? following_channel[1:0] :
        (triggered_channel>=0 && triggered_channel<channel && start_allowed) ? triggered_channel[1:0] : channel;
    wire [31:0] write_next_addr = write_next_channel==channel ? source_stepped : source[write_next_channel];
    wire [31:0] ready_addr = state==ST_READ ? dest[channel] : write_next_addr;
    // Starts from idle: an immediate-mode enable edge, else a trigger.
    wire cfg_start = cfg_write && hit && cfg_offset>=8 && cfg_control_write && cfg_enable_rise &&
        cfg_control_value[13:12]==0;
    wire [1:0] cfg_start_channel = triggered_channel>=0 && triggered_channel<cfg_channel ? triggered_channel[1:0] : cfg_channel;
    wire [31:0] cfg_start_addr = cfg_start_channel==cfg_channel ?
        ({4'd0,programmed_source_q} & cfg_alignment) : source[cfg_start_channel];
    wire cfg_access = cfg_write && hit;
    logic [31:0] addr_next;
    always_comb begin
        addr_next = addr_q;
        if (reset) addr_next = 32'd0;
        else if (state != ST_IDLE) begin
            if (dma_ready) addr_next = ready_addr;
        end else if (cfg_access) begin
            if (cfg_start) addr_next = cfg_start_addr;
        end else if (triggered_channel >= 0)
            addr_next = source[triggered_channel[1:0]];
    end
    always_ff @(posedge clk) addr_q <= addr_next;
`ifdef GBK_SIM
    always @(posedge clk) if (reset===1'b0 && state!=ST_IDLE &&
        addr_q!==(state==ST_READ ? source[channel] : dest[channel]))
        $fatal(1,"registered DMA address %h differs from channel %0d %s %h",addr_q,channel,
            state==ST_READ ? "source" : "dest",state==ST_READ ? source[channel] : dest[channel]);
`endif

    always_comb begin
        cfg_rdata = 32'b0;
        if (hit) begin
            case ({cfg_offset[3:2],2'b00})
                // SAD/DAD are write-only; use the core's unmapped-read
                // fallback instead of exposing internal advancing pointers.
                // CNT_L reads zero, even while a transfer is counting down.
                4'h8: cfg_rdata = {control[cfg_channel], 16'd0};
                default: cfg_rdata = 32'b0;
            endcase
        end
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            state <= ST_IDLE;
            channel <= 0;
            transfer_data <= 0;
            completion_irq <= 0;
            pending<=0;
            fifo_remaining[0]<=0;fifo_remaining[1]<=0;
            for (i = 0; i < 4; i = i + 1) begin
                source[i] <= 0;
                dest[i] <= 0;
                count[i] <= 0;
                control[i] <= 0;
            end
`ifdef GBK_SAVESTATE
        end else if(state_frozen && state_quiescent)begin
`ifdef GBK_STATE_SERIAL
            if(state_shift && state_valid)begin
                if(state_addr<32)case(state_addr[2:0])
                    0:source[state_channel]<={state_in,source[state_channel][31:1]};
                    1:dest[state_channel]<={state_in,dest[state_channel][31:1]};
                    // Words 2, 3 and 5 (programming latches) rotate in the
                    // latch RAMs; see the latch port above.
                    4:{control[state_channel],count[state_channel]}<={state_in,control[state_channel],count[state_channel][15:1]};
                    default:begin end
                endcase
                else if(state_addr==32)
                    {fifo_remaining[1],fifo_remaining[0],pending}<={state_in,fifo_remaining[1],fifo_remaining[0],pending[3:1]};
                else channel<={state_in,channel[1]};
            end
`else
            if(state_write && state_valid)begin
                if(state_addr<32)case(state_addr[2:0])
                    0:source[state_channel]<=state_wdata;
                    1:dest[state_channel]<=state_wdata;
                    // Words 2, 3 and 5 are written through the latch port.
                    4:begin control[state_channel]<=state_wdata[31:16];count[state_channel]<=state_wdata[15:0];end
                    default:begin end
                endcase
                else if(state_addr==32)begin
                    pending<=state_wdata[3:0];fifo_remaining[0]<=state_wdata[6:4];fifo_remaining[1]<=state_wdata[9:7];
                end else channel<=state_wdata[1:0];
            end
`endif
`endif
        end else begin
            completion_irq <= 0;
            pending <= (pending | trigger_requests) & enabled;
            for (integer n=1;n<=2;n=n+1)
                if (trigger_requests[n] && !pending[n]) fifo_remaining[n-1]<=4;
            if (cfg_write && hit && state == ST_IDLE) begin
                // Programming latches are separate from live addresses and
                // count. Capture all three only on the Enable 0->1 edge.
                // SAD, DAD and the CNT_L reload are written through the
                // latch port above.
                if (cfg_offset >= 8) begin
                    if(cfg_control_write) begin
                        control[cfg_channel] <= cfg_control_value;
                        if(!cfg_control_value[15]) pending[cfg_channel]<=0;
                        if(cfg_enable_rise) begin
                            source[cfg_channel] <= {4'd0,programmed_source_q} & cfg_alignment;
                            dest[cfg_channel] <= {4'd0,programmed_dest_q} & cfg_alignment;
                            count[cfg_channel] <= cfg_offset[1] ? reload_count_q : cfg_count_value;
                            if(cfg_control_value[13:12]==0) begin
                                channel <= triggered_channel>=0 && triggered_channel<cfg_channel ? triggered_channel[1:0] : cfg_channel;
                                pending[cfg_channel]<=1;
`ifdef GBK_SAVESTATE
                                if(!state_draining)
`endif
                                state <= ST_READ;
                            end
                        end
                    end
                end
            end else if (state == ST_READ && dma_ready) begin
                pending[channel] <= 1;
                transfer_data <= dma_size == 2'b01 ? (dma_rdata & 32'h0000ffff) : dma_rdata;
                state <= ST_WRITE;
            end else if (state == ST_WRITE && dma_ready) begin
                // CNT_H[8:7] controls source stepping. In particular, BIOS
                // boot uses 8500h (32-bit, fixed source) to fill VRAM from
                // one word; incrementing here turns the fill into stray reads.
                source[channel] <= source_stepped;
                // CNT_H[6:5] controls destination stepping. Mode 3 increments
                // during a transfer; reload applies only to repeated DMA.
                if(!sound_transfer) case (control[channel][6:5])
                    2'b01: dest[channel] <= dest[channel] - unit_bytes;
                    2'b10: dest[channel] <= dest[channel];
                    default: dest[channel] <= dest[channel] + unit_bytes;
                endcase
                if(sound_transfer) begin
                    if(sound_remaining==1) begin
                        completion_irq[channel] <= control[channel][14];
                        if(!control[channel][9]) control[channel][15]<=0;
                        pending[channel]<=0;
                        fifo_remaining[channel[1]]<=0;
                        if(following_channel>=0
`ifdef GBK_SAVESTATE
                            && !state_draining
`endif
                        ) begin
                            channel<=following_channel[1:0];state<=ST_READ;
                        end else state<=ST_IDLE;
                    end else begin
                        fifo_remaining[channel[1]]<=sound_remaining-1'b1;
                        if(triggered_channel>=0 && triggered_channel<channel
`ifdef GBK_SAVESTATE
                            && !state_draining
`endif
                        ) channel<=triggered_channel[1:0];
                        state<=ST_READ;
                    end
                end else if (count[channel] == 16'd1) begin
                    completion_irq[channel] <= control[channel][14];
                    count[channel] <= 0;
                    if (control[channel][9] && control[channel][13:12] != 0) begin
                        count[channel] <= reload_count_q;
                        if (control[channel][6:5] == 2'b11)
                            dest[channel] <= {4'd0,programmed_dest_q} &
                                (control[channel][10] ? 32'hfffffffc : 32'hfffffffe);
                    end else control[channel][15] <= 1'b0;
                    pending[channel]<=0;
                    if(following_channel>=0
`ifdef GBK_SAVESTATE
                        && !state_draining
`endif
                    ) begin
                        channel<=following_channel[1:0];state<=ST_READ;
                    end else state<=ST_IDLE;
                end else begin
                    count[channel] <= (count[channel] - 16'd1) &
                        (channel == 2'd3 ? 16'hffff : 16'h3fff);
                    // Preempt only after the destination accepted this unit.
                    // A completed write retires the old memory transaction,
                    // just as it does before the next unit of the same DMA.
                    // Keep the bus owned without adding an arbitration bubble.
                    if(triggered_channel>=0 && triggered_channel<channel
`ifdef GBK_SAVESTATE
                        && !state_draining
`endif
                    ) channel<=triggered_channel[1:0];
                    state <= ST_READ;
                end
            end else if (state == ST_IDLE) begin
                if (triggered_channel >= 0 && cpu_lock!==1'b1
`ifdef GBK_SAVESTATE
                    && !state_draining
`endif
                ) begin
                    channel <= triggered_channel[1:0];
                    state <= ST_READ;
                end else state<=ST_IDLE;
            end
        end
    end
endmodule

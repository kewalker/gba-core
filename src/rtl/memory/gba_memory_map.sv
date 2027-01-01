// Initial GBA memory map. This keeps the regions explicit so wait states,
// byte lanes, and cartridge/save devices can be added without changing the
// CPU-facing bus contract.
module gba_memory_map #(
`ifdef GBK_SAVESTATE
    parameter bit STATE_CPU_LOOKUP=0,
`endif
    parameter bit RTC_PERSISTENCE=0,
    parameter bit EEPROM=0,
    parameter bit EXTERNAL_SAVE=0,
    parameter logic EXTERNAL_EWRAM = 1'b0,
    parameter logic RENDER_SCHEDULER = 1'b0,
    parameter logic NATIVE_TIMING = 1'b0,
    parameter logic BLOCK_OAM = 1'b0,
    parameter integer IWRAM_CACHE_WORDS=64,
    parameter bit FAST_CPU=0,
    parameter bit EARLY_CART_RESPONSE=0,
    parameter bit EARLY_EWRAM_RESPONSE=0
) (
    input  logic clk,
    input  logic reset,
`ifdef GBK_SAVESTATE
    // One execution-domain serial state bus, shared by existing peripherals.
    input wire state_dma_request,state_hold,state_reg_write,
    input wire [31:0] state_cpu_lookup_addr,
    input wire state_cpu_lookup_idle,
    input wire [15:0] state_reg_addr,
    input wire [31:0] state_reg_wdata,
`ifdef GBK_STATE_SERIAL
    input wire [1:0] state_reg_shift,
`endif
    output wire state_dma_quiescent,state_transactions_idle,
    output reg state_reg_valid,
    output reg [31:0] state_reg_rdata,
    input wire state_save_raw_access,state_save_raw_eeprom,
`ifdef GBK_GAMEPAK_SERIAL_IMPORT
    input wire cart_eeprom_import,
`endif
    output wire state_save_raw_idle,state_save_raw_done,
`endif
    input wire stopped,postflg,
    input wire cpu_bus_lock,
    input wire cart_rtc,rtc_host_toggle,rtc_host_valid,
    input wire [31:0] rtc_host_date,rtc_host_time,
    input wire [31:0] rtc_host_epoch,
    input wire cart_clock_toggle,
    input wire [63:0] cart_clock_time,
    input wire rtc_persistence_request,
    input wire [1:0] rtc_persistence_operation,
    input wire [97:0] rtc_persistence_payload,
    output wire rtc_persistence_acknowledge,
    output wire [97:0] rtc_persistence_reply,
    input wire [3:0] link_pins_in,
    output wire [3:0] link_pins_out,link_pins_dir,
    output wire stop_wake,
    output wire [16:0] display_position,
    output wire signed [15:0] audio_left, audio_right,
    input wire gba_tick,dma_timing_allow,
    // A registered CPU I/O write lands this clock; the scheduler postpones
    // its guest tick to keep the write before that tick.
    output wire io_tick_hold,
    input wire io_synced, // unconnected in benches without a scheduler
    output wire irq_soon,
    output wire dma_timing_active,dma_timing_access,dma_timing_write,
    output wire [31:0] dma_timing_addr,
    output wire [1:0] dma_timing_size,
    output reg [15:0] timing_waitcnt,
    input  logic render_clk,
    input  logic bios_load_clk, bios_load_reset,
    input  logic bios_load_write,
    input  logic [11:0] bios_load_addr,
    input  logic [31:0] bios_load_wdata,
    input  logic save_load_write,
    input wire save_sram, save_flash512,
    input wire save_eeprom, cart_large,
    // Address bits of a mirrored cartridge ROM (0: no mirroring). A Game Pak
    // ignores the address lines above its ROM, so a 1 MiB ROM repeats
    // through the whole ROM space; Classic NES Series games rely on it.
    input wire [4:0] cart_rom_bits,
    output wire save_eeprom_large,
`ifdef GBK_GAMEPAK_EEPROM_WRITEBACK
    output wire [1:0] save_eeprom_width,  // {6-bit seen, 14-bit seen} from the game
    output wire save_eeprom_commit,       // toggles once per committed game write
`endif
    input  logic [14:0] save_load_addr,
    input  logic [31:0] save_load_wdata,
    output wire [31:0] save_load_rdata,
    input wire save_export_lock,
    output wire save_export_locked,
`ifdef GBK_GAMEPAK_AUTO_WRITEBACK
    output wire guest_save_written,
`endif
    input wire save_load_read,
    output wire save_load_valid, save_boot_ready, save_fault,
    output wire [16:0] save_mem_a,
    inout wire [15:0] save_mem_dq,
    output wire save_mem_oe_n, save_mem_we_n, save_mem_ub_n, save_mem_lb_n,
    input  logic        req,
    input  logic        write,
    input  logic [1:0]  size,
    input  logic [31:0] addr,
    input  logic [31:0] wdata,
    output logic [31:0] rdata,
    output logic        ready,
    output logic        cart_req,
    output logic [31:0] cart_addr,
`ifdef GBK_GAMEPAK_NATIVE_BUS
    input wire native_cart,
    output logic cart_write,
    output logic [1:0] cart_size,
    output logic [31:0] cart_wdata,
`endif
    output logic        cart_streaming,
    input  logic [31:0] cart_rdata,
    input  logic        cart_ready,
    // The aligned 8 bytes around cart_rdata; tie the valid low without them.
    input wire [63:0]   cart_line,
    input wire          cart_line_valid,
    // The CPU compares its next fetch with the kept line itself.
    output wire [31:3]  cpu_line_tag,
    input wire          cpu_line_match,
    output logic        ppu_vram_write,
    output logic [15:0] ppu_vram_addr,
    output logic [15:0] ppu_vram_wdata,
    input  logic [15:0] ppu_vram_read_addr,
    output logic [15:0] ppu_vram_rdata,
    output logic [15:0] ppu_vram_debug0,
    input  logic [15:0] ppu_bg_map_read_addr,
    output logic [15:0] ppu_bg_map_rdata,
    input  logic [15:0] ppu_bg_tile_read_addr,
    output logic [15:0] ppu_bg_tile_rdata,
    input  logic [15:0] ppu_bg1_map_read_addr,
    output logic [15:0] ppu_bg1_map_rdata,
    input  logic [15:0] ppu_bg1_tile_read_addr,
    output logic [15:0] ppu_bg1_tile_rdata,
    input  logic [15:0] ppu_bg2_map_read_addr,
    output logic [15:0] ppu_bg2_map_rdata,
    input  logic [15:0] ppu_bg2_tile_read_addr,
    output logic [15:0] ppu_bg2_tile_rdata,
    input  logic [15:0] ppu_bg3_map_read_addr,
    output logic [15:0] ppu_bg3_map_rdata,
    input  logic [15:0] ppu_bg3_tile_read_addr,
    output logic [15:0] ppu_bg3_tile_rdata,
    output logic [15:0] debug_bg3_tile_raw,
    input  logic [16:0] ppu_obj_tile_read_addr,
    output logic [15:0] ppu_obj_tile_rdata,
    output wire [31:0] ppu_obj_tile_word,
    output wire [15:0] ppu_obj_tile_word_addr,
    output wire ppu_obj_tile_word_valid,
    input logic [50:0] ppu_obj_window_extra_read_addr,
    output logic [47:0] ppu_obj_window_extra_read_data,
    output logic [8191:0] ppu_oam_data_flat,
    input wire [6:0] ppu_oam_read_addr,
    output wire [63:0] ppu_oam_read_data,
    input  logic [8:0]  ppu_palette_read_addr,
    output logic [15:0] ppu_palette_rdata,
    input  logic [8:0]  ppu_bg_palette_read_addr,
    output logic [15:0] ppu_bg_palette_rdata,
    output logic [15:0] ppu_backdrop_color,
    input  logic [8:0]  ppu_obj_palette_read_addr,
    output logic [15:0] ppu_obj_palette_rdata,
    output logic [15:0] ppu_dispcnt,
    output logic [15:0] ppu_mosaic,
    output logic [15:0] ppu_bg0cnt,
    output logic [8:0]  ppu_bg0hofs,
    output logic [8:0]  ppu_bg0vofs,
    output logic [15:0] ppu_bg1cnt,
    output logic [8:0]  ppu_bg1hofs,
    output logic [8:0]  ppu_bg1vofs,
    output logic [15:0] ppu_bg2cnt,
    output logic [8:0]  ppu_bg2hofs,
    output logic [8:0]  ppu_bg2vofs,
    output logic [15:0] ppu_bg3cnt,
    output logic [8:0]  ppu_bg3hofs,
    output logic [8:0]  ppu_bg3vofs,
    output logic [15:0] ppu_bg3pa,
    output logic [15:0] ppu_bg3pb,
    output logic [15:0] ppu_bg3pc,
    output logic [15:0] ppu_bg3pd,
    output logic [15:0] ppu_bg2pa, ppu_bg2pb, ppu_bg2pc, ppu_bg2pd,
    output logic [27:0] ppu_bg2x, ppu_bg2y,
    output logic [27:0] ppu_bg3x,
    output logic [27:0] ppu_bg3y,
    output logic [15:0] ppu_win0h,
    output logic [15:0] ppu_win1h,
    output logic [15:0] ppu_win0v,
    output logic [15:0] ppu_win1v,
    output logic [15:0] ppu_winin,
    output logic [15:0] ppu_winout,
    output logic [15:0] ppu_bldcnt, ppu_bldalpha, ppu_bldy,
    input wire [8:0] ppu_second_palette_read_addr,
    output wire [15:0] ppu_second_palette_rdata,
    // Fast-forward palette replay: the tracked palette word (execution
    // clock) and the replayed record to draw with (raster side), as
    // {high valid, low valid, word address, value}.
    output wire [41:0] ff_palette_live,
    input wire [41:0] ff_palette_drawn,
    input wire ff_palette_replaying,
    input  logic        ewram_ready,
    input  logic [31:0] ewram_rdata,
    output logic        ewram_req,
    output logic        ewram_write,
    output logic [31:0] ewram_addr,
    output logic [31:0] ewram_wdata,
    output logic [1:0]  ewram_size,
    input  logic [9:0]  controller_keys,
    output logic [15:0] debug_sound_bias,
    output logic [31:0] debug_irq_vector_write_data,
    output logic [15:0] debug_irq_vector_write_status,
    output logic [95:0] debug_runtime_memory,
    output logic [31:0] debug_probe_pending_addr,
    output logic [12:0] debug_probe_iwram_index,
    output logic [31:0] debug_probe_iwram_rdata,
    output logic [4:0]  debug_probe_memory_state,
    output logic [31:0] debug_bios_word_12c,
    output logic        irq,
    output wire         halt_wake,
    output logic [31:0] debug_dma_source, debug_dma_destination, debug_dma_status
);

`ifdef GBK_SIM
    localparam integer EWRAM_WORDS = EXTERNAL_EWRAM ? 1 : 1024;
    localparam integer IWRAM_WORDS = 1024;
    localparam integer VRAM_WORDS  = 1024;
`else
    localparam integer EWRAM_WORDS = EXTERNAL_EWRAM ? 1 : 65536;
    localparam integer IWRAM_WORDS = 8192;
    localparam integer VRAM_WORDS  = 24576;
`endif
    logic [31:0] ewram [0:EWRAM_WORDS-1]; // 256 KiB
`ifndef GBK_POCKET
    (* ramstyle = "M20K, no_rw_check" *) logic [31:0] iwram [0:IWRAM_WORDS-1];  // 32 KiB
`endif
`ifndef GBK_POCKET
    logic [31:0] vram  [0:VRAM_WORDS-1];   // 96 KiB
`endif
`ifndef GBK_POCKET
    (* ramstyle = "M20K, no_rw_check" *) logic [31:0] pal   [0:255];
`endif
    localparam integer OAM_WORDS = 256;
    (* ramstyle = "M20K, no_rw_check" *) logic [31:0] oam [0:OAM_WORDS-1];
    wire [31:0] oam_cpu_rdata;
    // DMA destination strobes are qualified by the same completion signal
    // that advances the controller. Keep this declaration ahead of the
    // physical RAM/I/O port decodes below.
    logic dma_ready_signal;
    wire oam_dma_access=dma_active && dma_req && dma_ready_signal && dma_addr[31:24]==8'h07;
    wire [7:0] oam_cpu_addr=dma_active && dma_req && dma_addr[31:24]==8'h07 ? dma_addr[9:2] :
        read_state!=0 && pending_addr[31:24]==8'h07 ? pending_addr[9:2] : addr[9:2];
    wire oam_cpu_write=oam_dma_access ? dma_write : req && write && hit_oam && !dma_active && size!=2'b00; // bytes are ignored
    wire [31:0] oam_cpu_wdata=oam_dma_access ? align_store_data(dma_wdata,dma_size,dma_addr[1:0]) : align_store_data(wdata,size,addr[1:0]);
    wire [3:0] oam_cpu_byteena=oam_dma_access ?
        (dma_size==0 ? 4'b0001<<dma_addr[1:0] : dma_size==1 ? 4'b0011<<{dma_addr[1],1'b0} : 4'b1111) :
        (size==0 ? 4'b0001<<addr[1:0] : size==1 ? 4'b0011<<{addr[1],1'b0} : 4'b1111);
    generate if(BLOCK_OAM) begin : block_oam
        gba_oam_ram storage(.cpu_clk(clk),.cpu_write(oam_cpu_write),.cpu_addr(oam_cpu_addr),
            .cpu_wdata(oam_cpu_wdata),.cpu_byteena(oam_cpu_byteena),.cpu_rdata(oam_cpu_rdata),
            .render_clk,.render_addr(ppu_oam_read_addr),.render_data(ppu_oam_read_data));
    end else begin : flat_oam
        assign oam_cpu_rdata=0;assign ppu_oam_read_data=0;
    end endgenerate
    logic [31:0] bios_rdata;
    logic [27:0] bg2_programmed_x,bg2_programmed_y,bg3_programmed_x,bg3_programmed_y;
    // Internal affine references for BG2 and mode-2 BG3. Each advances by
    // PB/PD at every visible HBlank and reloads from its programmed register
    // on a BG*X/BG*Y write (even of the same value) and at the frame start.
    // Per-line DMA or IRQ writes (perspective effects) therefore replace the
    // reference; the PPU must not add PB/PD times the line number on top.
    //
    // A write reloads on the following clock from the programmed register,
    // which has merged the bytes by then. Each reference is one adder,
    // (reload ? programmed : reference) + (step ? PB/PD : 0), whose inputs fit
    // the LUTs ahead of the carry chain; no second byte-merge path. A write
    // just before an HBlank edge still receives that line's step.
    //
    // Memories keep the 194-word image. BG2's references are image words
    // 24/25; BG3's reload from BG3X/BG3Y as the configuration words restore.
    logic [3:0] affine_reload=0; // {BG3Y,BG3X,BG2Y,BG2X}
    wire frame_reference_reload=display_line_end && vcount==227;
    wire affine_line_step=display_hblank_edge && vcount<160;
    wire bg2_step=affine_line_step && ppu_dispcnt[2:0]!=0 && ppu_dispcnt[10];
    wire bg3_step=affine_line_step && ppu_dispcnt[2:0]==2 && ppu_dispcnt[11];
`ifdef GBK_SAVESTATE
    wire reference_running=!state_frozen;
`else
    wire reference_running=1'b1;
`endif
    function automatic [27:0] next_reference(input [27:0] reference,programmed,
        input [15:0] delta,input reload,step);
        next_reference=(reload ? programmed : reference)+(step ? {{12{delta[15]}},delta} : 28'd0);
    endfunction
    wire [3:0] reference_load=affine_reload|{4{reference_running && frame_reference_reload}};
    always_ff @(posedge clk) begin
        affine_reload<=reset ? 4'd0 : {4{display_io_write}} & {
            display_io_addr[15:2]==14'h000f,display_io_addr[15:2]==14'h000e,
            display_io_addr[15:2]==14'h000b,display_io_addr[15:2]==14'h000a};
        if(reset) begin ppu_bg2x<=0;ppu_bg2y<=0;end
`ifdef GBK_SAVESTATE
        else if(state_frozen)begin
            if(state_reg_write && state_reg_addr==16'h0618)ppu_bg2x<=state_reg_wdata[27:0];
            if(state_reg_write && state_reg_addr==16'h0619)ppu_bg2y<=state_reg_wdata[27:0];
        end
`endif
        else begin
            if(reference_load[0] || bg2_step)
                ppu_bg2x<=next_reference(ppu_bg2x,bg2_programmed_x,ppu_bg2pb,reference_load[0],bg2_step);
            if(reference_load[1] || bg2_step)
                ppu_bg2y<=next_reference(ppu_bg2y,bg2_programmed_y,ppu_bg2pd,reference_load[1],bg2_step);
        end
        if(reset) begin ppu_bg3x<=0;ppu_bg3y<=0;end
        else begin
            if(reference_load[2] || (reference_running && bg3_step))
                ppu_bg3x<=next_reference(ppu_bg3x,bg3_programmed_x,ppu_bg3pb,reference_load[2],reference_running && bg3_step);
            if(reference_load[3] || (reference_running && bg3_step))
                ppu_bg3y<=next_reference(ppu_bg3y,bg3_programmed_y,ppu_bg3pd,reference_load[3],reference_running && bg3_step);
        end
    end
    logic [31:0] response_rdata;
    // Cartridge ready/data are already settled in this clock domain. Complete
    // a CPU-owned read directly, without copying through two response stages.
    // A retained response still handles a read delayed by arbitration.
    wire cart_cpu_fast_ready=EARLY_CART_RESPONSE && read_state==4'd2 &&
        (cart_cpu_response_valid || (cart_port_busy && !cart_owner_dma && cart_ready));
    wire [31:0] cart_cpu_fast_data=cart_cpu_response_valid ? cart_response_data : cart_rdata;
    // The ROM cache's last answer to the CPU, 8 bytes, stays on cart_line until
    // the port takes another request. Code mostly runs straight on, so most
    // fetches are answered from it in their own clock instead of making the
    // trip to the cache again. ROM does not change while the guest runs. The
    // two lines that hold GPIO registers are never kept.
    reg rom_line_valid=0;
    reg [31:3] rom_line_tag;
    // Only instruction fetches use it, and never while state is copied: the
    // address is then not the CPU's.
    wire rom_line_hit=!reset && !dma_active && req && !write && read_state==4'd0 &&
`ifdef GBK_SAVESTATE
        iwram_lookup_enabled &&
`endif
        rom_line_valid && cpu_line_match===1'b1;
    assign cpu_line_tag=rom_line_tag;
`ifdef GBK_SIM
    always @(posedge clk) if(reset===1'b0 && rom_line_hit===1'b1 && addr[31:3]!==rom_line_tag)
        $fatal(1,"kept ROM line answered %h but holds %h",addr,{rom_line_tag,3'd0});
`endif
    // Offer the word before the address is compared: with no read under way
    // nothing else answers a ROM address, and the CPU takes it only on ready.
    wire rom_line_select=rom_line_valid && read_state==4'd0;
    wire [31:0] rom_line_word=addr[2] ? cart_line[63:32] : cart_line[31:0];
    always_ff @(posedge clk)
        if(reset) rom_line_valid<=0;
        else if(cart_port_busy) begin
            rom_line_valid<=EARLY_CART_RESPONSE && cart_line_valid===1'b1 && cart_ready && !cart_owner_dma &&
                read_state==4'd2 && !dma_active && !cart_cpu_response_valid && pending_addr[24:4]!=21'h0c;
            rom_line_tag<=pending_addr[31:3];
        end
    // EWRAM also returns registered data. Only the CPU-owned read may use
    // this completion; DMA responses and stores keep their existing path.
    wire ewram_cpu_fast_ready=EARLY_EWRAM_RESPONSE && EXTERNAL_EWRAM &&
        read_state==4'd4 && (ewram_cpu_response_valid ||
        (ewram_port_busy && !ewram_owner_dma && !ewram_write && ewram_ready));
    wire [31:0] ewram_cpu_fast_data=ewram_cpu_response_valid ? ewram_response_data : ewram_rdata;
`ifdef GBK_POCKET
    assign rdata=
`ifdef GBK_GAMEPAK_NATIVE_BUS
        native_cpu_response_valid ? native_cpu_response_data :
`endif
        iwram_cache_read ? iwram_cache_data[iwram_cache_index] :
        eeprom_cpu_read ? eeprom_word :
        cart_cpu_fast_ready ? cart_cpu_fast_data :
        ewram_cpu_fast_ready ? ewram_cpu_fast_data : rom_line_select ? rom_line_word : response_rdata;
`else
    assign rdata=
`ifdef GBK_GAMEPAK_NATIVE_BUS
        native_cpu_response_valid ? native_cpu_response_data :
`endif
        eeprom_cpu_read ? eeprom_word : cart_cpu_fast_ready ? cart_cpu_fast_data :
        ewram_cpu_fast_ready ? ewram_cpu_fast_data : rom_line_select ? rom_line_word : response_rdata;
`endif
    logic [3:0]  read_state;
    logic [31:0] pending_addr;
    // Present a new CPU fetch to the registered BIOS address port on the
    // request edge, then hold that address for the entire pending read.
    wire [11:0] bios_ram_addr = (read_state == 4'd0)
        ? addr[13:2] : pending_addr[13:2];
    assign debug_probe_pending_addr = pending_addr;
    assign debug_probe_memory_state = {dma_active, read_state};
    logic [31:0] timer_rdata;
    logic        timer_ready;
    logic [31:0] interrupt_rdata;
    logic        interrupt_ready;
    logic        vblank_irq;
    logic hblank_irq, vcount_irq;
    wire vblank_trigger = display_line_end && vcount == 8'd159;
    logic vcount_match_previous;
    logic [3:0]  timer_irq;
    wire [3:0] dma_completion_irq;
    wire [3:0] timer_overflow;
    wire [1:0] audio_fifo_request;
    wire [31:0] apu_rdata;
    logic [31:0] dma_cfg_rdata;
    logic [31:0] dma_mem_rdata;
    logic        dma_cfg_ready;
    logic        dma_active;
    logic        dma_req;
    wire dma_engine_req;
    assign dma_req=dma_engine_req && (!FAST_CPU || dma_timing_allow);
    assign dma_timing_active=dma_active;
    assign dma_timing_access=dma_req && dma_ready_signal;
    assign dma_timing_write=dma_write;
    assign dma_timing_addr=dma_addr;
    assign dma_timing_size=dma_size;
    logic        dma_write;
    logic [1:0]  dma_size;
    logic [31:0] dma_addr;
    logic [31:0] dma_wdata;
    logic ewram_port_busy, ewram_owner_dma;
    // Retain physically completed CPU stores while DMA uses the port. The
    // held CPU request must acknowledge that completion rather than replay.
    logic ewram_cpu_write_complete;
    logic ewram_cpu_response_valid, ewram_dma_response_valid;
    logic [31:0] ewram_response_data;
    logic cart_port_busy, cart_owner_dma;
    logic cart_cpu_response_valid, cart_dma_response_valid;
`ifdef GBK_GAMEPAK_NATIVE_BUS
    wire native_cpu_access=native_cart && addr[31:27]==5'd1;
    wire native_dma_access=native_cart && dma_addr[31:27]==5'd1;
    reg native_cpu_response_valid;
    reg [31:0] native_cpu_response_data;
`endif
`ifdef GBK_SAVESTATE
    assign state_transactions_idle=read_state==0 && !io_write_pending && timer_write_wait==0 && !cart_port_busy && !ewram_port_busy &&
        !cart_cpu_response_valid && !cart_dma_response_valid &&
`ifdef GBK_GAMEPAK_NATIVE_BUS
        !native_cpu_response_valid &&
`endif
        !ewram_cpu_response_valid && !ewram_dma_response_valid && !dma_active;
`endif
    logic [31:0] cart_response_data;
    logic [15:0] legacy_bg_map_rdata, legacy_bg_tile_rdata;
    logic [15:0] legacy_bg1_map_rdata, legacy_bg1_tile_rdata;
    logic [15:0] legacy_bg2_map_rdata, legacy_bg2_tile_rdata;
    logic [15:0] legacy_bg3_map_rdata, legacy_bg3_tile_rdata;
    logic [15:0] legacy_obj_tile_rdata;
    logic [15:0] ppu_vram_rdata_legacy;
    logic [169:0] render_addr_flat;
    logic [159:0] render_data_flat;
    logic [169:0] scheduled_addr_flat;
    logic [159:0] scheduled_data_flat;
    logic [14:0] render_cpu_addr;
    logic [31:0] render_cpu_wdata;
    logic [31:0] render_cpu_rdata;
    logic [1:0] dma_vram_wait;
    wire [31:0] dma_controller_status;
    assign debug_dma_status = dma_controller_status | {30'b0,cart_req,cart_ready};
    logic [3:0] render_cpu_byteena;
    logic render_cpu_write;
    // BIOS SWI 0x19 ramps this register between 0 and 0x0200.  Keeping it
    // live before the full APU exists prevents the BIOS from polling zero
    // forever after its first sound-bias write.
    logic [15:0] sound_bias;
    // GBA display timing is visible to software through DISPSTAT/VCOUNT.
    // Keep a GBA-rate 228-line counter beside the Pocket's 640-line output
    // timing so BIOS code and games see the conventional 0..227 scanlines.
    logic [10:0] display_dot;
    // Native GBA cycles / Pocket clock = 16.777216 / 12.288 = 512/375.
    // Advance one or two cycles without changing CPU/memory handshake clocks.
    logic [8:0] display_phase;
    wire guest_stopped=stopped===1'b1;
`ifdef GBK_SAVESTATE
    wire state_frozen=state_hold===1'b1;
`endif
    wire peripheral_tick=!guest_stopped && (!FAST_CPU || gba_tick)
`ifdef GBK_SAVESTATE
        && !state_frozen
`endif
    ;
    logic [15:0] keycnt;
    wire [9:0] selected_pressed=(~controller_keys) & keycnt[9:0];
    wire keypad_match=keycnt[15] ? selected_pressed==keycnt[9:0] : |selected_pressed;
    reg keypad_and_matched;
    reg [9:0] keypad_previous;
    wire keypad_irq=keycnt[14] && keypad_match &&
        (!keycnt[15] || !keypad_and_matched || keypad_previous!=controller_keys);
    always_ff @(posedge clk) begin
        if(reset) begin keypad_and_matched<=0;keypad_previous<=10'h3ff;end
`ifdef GBK_SAVESTATE
        else if(state_frozen)begin
            if(state_reg_write && state_reg_addr==16'h0502)begin
                keypad_previous<=state_reg_wdata[9:0];keypad_and_matched<=state_reg_wdata[10];
            end
        end
`endif
        else begin
            keypad_previous<=controller_keys;
            keypad_and_matched<=keycnt[14] && keycnt[15] && keypad_match;
        end
    end
    always_ff @(posedge clk) begin
        if(reset) keycnt<=0;
`ifdef GBK_SAVESTATE
        else if(state_frozen)begin
            if(state_reg_write && state_reg_addr==16'h0501)keycnt<=state_reg_wdata[15:0];
        end
`endif
        else if(display_io_write && display_io_addr[31:2]==(32'h04000130>>2))
            keycnt<=merge_io16(keycnt,io_aligned[31:16],io_byteena[3:2]) & 16'hc3ff;
    end
    wire [1:0] display_step =
`ifdef GBK_SAVESTATE
        state_frozen ? 2'd0 :
`endif
        guest_stopped ? 2'd0 : FAST_CPU ? {1'b0,gba_tick} : NATIVE_TIMING && display_phase >= 9'd238 ? 2'd2 : 2'd1;
    wire [11:0] display_next = {1'b0,display_dot} + display_step;
    localparam integer DISPLAY_LINE_CYCLES = NATIVE_TIMING ? 1232 : 898;
    // Match the reference core's 1008 visible + 224 blank cycle split.
    localparam integer DISPLAY_HBLANK_START = NATIVE_TIMING ? 1008 : 674;
    wire display_line_end = display_next >= DISPLAY_LINE_CYCLES;
    wire display_hblank_edge = display_dot < DISPLAY_HBLANK_START && display_next >= DISPLAY_HBLANK_START;
    logic [7:0] vcount;
    assign display_position={vcount,display_dot[10:2]};
    logic [15:0] dispstat_control;
    wire display_hblank = (display_dot >= DISPLAY_HBLANK_START);
    wire display_vblank = (vcount >= 8'd160);
    wire display_vcount_match = (vcount == dispstat_control[15:8]);
    wire [15:0] dispstat_value = {dispstat_control[15:3],
                                   display_vcount_match, display_hblank,
                                   display_vblank};
    assign debug_sound_bias = sound_bias;

    always_ff @(posedge clk) begin
        if (reset) begin
            display_dot <= 10'd0;
            display_phase <= 0;
            vcount <= 8'd0;
            dispstat_control <= 16'd0;
            vblank_irq <= 1'b0; hblank_irq <= 0; vcount_irq <= 0; vcount_match_previous <= 1;
`ifdef GBK_SAVESTATE
        end else if(state_frozen)begin
            if(state_reg_write)case(state_reg_addr)
                16'h0601:dispstat_control<=state_reg_wdata[15:0];
                16'h0616:begin display_dot<=state_reg_wdata[10:0];display_phase<=state_reg_wdata[19:11];vcount<=state_reg_wdata[27:20];end
                16'h0617:begin vblank_irq<=state_reg_wdata[0];hblank_irq<=state_reg_wdata[1];vcount_irq<=state_reg_wdata[2];vcount_match_previous<=state_reg_wdata[3];end
                default:begin end
            endcase
`endif
        end else begin
            vblank_irq <= vblank_trigger && dispstat_control[3];
            hblank_irq <= display_hblank_edge && dispstat_control[4];
            vcount_irq <= display_vcount_match && !vcount_match_previous && dispstat_control[5];
            vcount_match_previous <= display_vcount_match;
            if (NATIVE_TIMING && !FAST_CPU && !guest_stopped)
                display_phase <= display_phase >= 9'd238 ? display_phase - 9'd238 : display_phase + 9'd137;
            if (display_line_end) begin
                display_dot <= display_next - DISPLAY_LINE_CYCLES;
                // Hardware raises VBlank only on the 159 -> 160 edge.  IF
                // remains latched in the interrupt controller after this
                // one-clock event, matching the BIOS IntrWait contract.
                if (vcount == 8'd227)
                    vcount <= 8'd0;
                else
                    vcount <= vcount + 1'b1;
            end else begin
                display_dot <= display_next[10:0];
            end
            if (cpu_io_write_now && io_write_addr[15:1] == (16'h0004 >> 1)) begin
                case (io_write_size)
                    2'b00: if (io_write_addr[0]) dispstat_control[15:8] <= io_write_data[7:0];
                           else         dispstat_control[7:0]  <= io_write_data[7:0];
                    default: dispstat_control <= io_write_data[15:0];
                endcase
            end
        end
    end

    gba_bios_ram bios_storage (
        .load_clk(bios_load_clk), .load_write(bios_load_write),
        .load_addr(bios_load_addr), .load_wdata(bios_load_wdata),
        .cpu_clk(clk), .cpu_addr(bios_ram_addr),
        .cpu_rdata(bios_rdata),
        .debug_word_12c(debug_bios_word_12c)
    );
`ifdef GBK_POCKET
    logic [12:0] iwram_ram_addr;
    logic [31:0] iwram_ram_wdata;
    logic [3:0]  iwram_ram_byteena;
    logic        iwram_ram_write;
    logic [31:0] iwram_ram_rdata;
    reg [IWRAM_CACHE_WORDS-1:0] iwram_cache_valid;
    localparam IWRAM_CACHE_INDEX_BITS=$clog2(IWRAM_CACHE_WORDS);
    // The index already identifies the low physical word-address bits.
    // The hit check and the store invalidation read tags at different
    // indexes in the same clock. Two identical MLAB copies, always written
    // together, give each its own flow-through read port; a single array
    // with two read ports was built from registers and wide muxes instead.
    (* ramstyle="MLAB, no_rw_check" *) reg [12-IWRAM_CACHE_INDEX_BITS:0] iwram_cache_tag[0:IWRAM_CACHE_WORDS-1];
    (* ramstyle="MLAB, no_rw_check" *) reg [12-IWRAM_CACHE_INDEX_BITS:0] iwram_store_tag[0:IWRAM_CACHE_WORDS-1];
    // MLAB supports a flow-through read, preserving the one-clock hit path.
    // Fills occur in state 6, when no cache hit can consume read/write data.
    (* ramstyle="MLAB, no_rw_check" *) reg [31:0] iwram_cache_data[0:IWRAM_CACHE_WORDS-1];
`ifdef GBK_SAVESTATE
    // Normal CPU hits do not need the state copier's address overlay. State
    // reads use the existing physical RAM path while frozen; writes keep the
    // same invalidation/fill machinery. No guest cycle or memory port is added.
    wire [31:0] iwram_lookup_addr=STATE_CPU_LOOKUP ? state_cpu_lookup_addr : addr;
    wire iwram_lookup_enabled=!STATE_CPU_LOOKUP || (!state_frozen && state_cpu_lookup_idle);
    wire [5:0] iwram_cache_index=iwram_lookup_addr[7:2] & (IWRAM_CACHE_WORDS-1);
`else
    wire [5:0] iwram_cache_index=addr[7:2] & (IWRAM_CACHE_WORDS-1);
`endif
    wire [5:0] iwram_fill_index=pending_addr[7:2] & (IWRAM_CACHE_WORDS-1);
    wire [31:0] iwram_write_addr=dma_active ? dma_addr : addr;
    wire [5:0] iwram_write_index=iwram_write_addr[7:2] & (IWRAM_CACHE_WORDS-1);
    wire iwram_cache_hit=!reset && !dma_active && req && !write &&
`ifdef GBK_SAVESTATE
        iwram_lookup_enabled && iwram_lookup_addr[31:24]==8'h03 && read_state==0 && iwram_cache_valid[iwram_cache_index] &&
        iwram_cache_tag[iwram_cache_index]==iwram_lookup_addr[14:2+IWRAM_CACHE_INDEX_BITS];
`else
        addr[31:24]==8'h03 && read_state==0 && iwram_cache_valid[iwram_cache_index] &&
        iwram_cache_tag[iwram_cache_index]==addr[14:2+IWRAM_CACHE_INDEX_BITS];
`endif
    // Read-data selection for the hit path, without the tag compare. An
    // IWRAM read in read state 0 is ready exactly when it hits (no other
    // ready term applies there), and the read data is only used when ready.
    // Nothing uses it during a store, so whether this is one stays off the path.
    wire iwram_cache_read=
`ifdef GBK_SAVESTATE
        iwram_lookup_enabled && iwram_lookup_addr[31:24]==8'h03 && read_state==0;
`else
        addr[31:24]==8'h03 && read_state==0;
`endif
`ifdef GBK_SIM
    always @(posedge clk) if(reset===1'b0 && ready===1'b1 && write===1'b0 && iwram_cache_read===1'b1 && iwram_cache_hit!==1'b1)
        $fatal(1,"IWRAM read ready in read state 0 without a cache hit");
`endif
    // Physical tags handle every mirror. A store only invalidates a matching
    // word; unrelated data at the same index must not evict cached code.
    // DMA ownership suppresses all CPU hits, including a back-to-back hit.
    always_ff @(posedge clk) begin
        if(reset) iwram_cache_valid<=0;
        else if((dma_active && dma_req && dma_write && dma_ready_signal && dma_addr[31:24]==8'h03) ||
                (!dma_active && req && write && addr[31:24]==8'h03))
            begin
                if(iwram_store_tag[iwram_write_index]==iwram_write_addr[14:2+IWRAM_CACHE_INDEX_BITS])
                    iwram_cache_valid[iwram_write_index]<=0;
            end
        else if(!dma_active && read_state==6 && pending_addr[31:24]==8'h03) begin
            iwram_cache_valid[iwram_fill_index]<=1;
            iwram_cache_tag[iwram_fill_index]<=pending_addr[14:2+IWRAM_CACHE_INDEX_BITS];
            iwram_store_tag[iwram_fill_index]<=pending_addr[14:2+IWRAM_CACHE_INDEX_BITS];
            iwram_cache_data[iwram_fill_index]<=iwram_ram_rdata;
        end
    end
    logic [1:0] dma_local_read_wait;
    wire dma_read_registered_ram = !dma_write &&
        (dma_addr[31:24] == 8'h03 || dma_addr[31:24] == 8'h05 ||
         (BLOCK_OAM && dma_addr[31:24] == 8'h07));
    logic [7:0]  pal_ram_addr;
    logic [31:0] pal_ram_wdata;
    logic [31:0] pal_ram_rdata;
    logic [3:0]  pal_ram_byteena;
    logic        pal_ram_write;
    logic [31:0] pal_ppu_rdata;
    logic [31:0] pal_obj_ppu_rdata;
    logic [8:0] pal_bg_render_addr;
`endif

    wire hit_bios  = (addr[31:24] == 8'h00);
    wire hit_ewram = (addr[31:24] == 8'h02);
    wire hit_iwram = (addr[31:24] == 8'h03);
    wire hit_io    = (addr[31:24] == 8'h04);
    wire hit_timer = hit_io && (addr[15:0] >= 16'h0100) && (addr[15:0] <= 16'h010F);
    wire hit_interrupt = hit_io && ((addr[15:2] == (16'h0200 >> 2)) ||
                                    (addr[15:2] == (16'h0208 >> 2)));
    wire hit_dma = hit_io && (addr[15:0] >= 16'h00B0) && (addr[15:0] <= 16'h00DF);
    wire hit_pal   = (addr[31:24] == 8'h05);
    wire hit_vram  = (addr[31:24] == 8'h06);
    wire hit_oam   = (addr[31:24] == 8'h07);
    (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] eeprom_sync=0,large_rom_sync=0;
    (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [9:0] rom_bits_sync=0;
    reg [24:0] cart_rom_mask={25{1'b1}};
    wire [31:0] cart_offset=(dma_active ? dma_addr : addr) - 32'h08000000;
    always @(posedge clk) begin
        eeprom_sync<={eeprom_sync[0],save_eeprom===1'b1};
`ifdef GBK_SIM
        // Benches that leave the port unconnected see an unmirrored ROM.
        rom_bits_sync<={rom_bits_sync[4:0],(^cart_rom_bits)===1'bx ? 5'd0 : cart_rom_bits};
`else
        rom_bits_sync<={rom_bits_sync[4:0],cart_rom_bits};
`endif
        // Settled long before the game runs; registered off the address path.
        cart_rom_mask<=rom_bits_sync[9:5]==0 || rom_bits_sync[9:5]>=25 ? 25'h1ffffff :
            ~(25'h1ffffff << rom_bits_sync[9:5]);
        large_rom_sync<={large_rom_sync[0],cart_large===1'b1};
    end
    wire eeprom_selected=EEPROM && eeprom_sync[1]
`ifdef GBK_GAMEPAK_NATIVE_BUS
        && !native_cart
`endif
        ;
    function automatic eeprom_address(input [31:0] a);
        eeprom_address=a[31:24]==8'h0d && (!large_rom_sync[1] || a[23:8]==16'hffff);
    endfunction
    wire hit_eeprom=eeprom_selected && eeprom_address(addr);
    wire dma_hit_eeprom=eeprom_selected && eeprom_address(dma_addr);
    (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] rtc_enable_sync=0;
    always @(posedge clk)rtc_enable_sync<={rtc_enable_sync[0],cart_rtc===1'b1};
    wire gpio_read_enable,cartridge_irq,rtc_commanded;
    // A ROM that names Nintendo's clock library has a clock. So does one that
    // sends the clock chip a whole command: many ROM hacks drive it with code
    // of their own. The chip hears every write to its pins, but until then
    // reads and its interrupt stay hidden. The command is part of a Memory,
    // so a restored game keeps its clock.
    reg rtc_present=0;
    always @(posedge clk)rtc_present<=rtc_enable_sync[1] || rtc_commanded;
    wire [31:0] gpio_rdata;
    reg gpio_write_q=0;
    reg [31:0] gpio_addr_q=0,gpio_wdata_q=0;
    reg [1:0] gpio_size_q=0;
    wire gpio_address=addr[31:25]>=7'h04 && addr[31:25]<=7'h06 &&
`ifdef GBK_GAMEPAK_NATIVE_BUS
        !native_cart &&
`endif
        (addr[24:2]==23'h31 || addr[24:2]==23'h32);
    wire hit_gpio=rtc_present && gpio_address && (write || gpio_read_enable);
    gba_cartridge_rtc #(.RTC_PERSISTENCE(RTC_PERSISTENCE),.CLOCK_HZ(FAST_CPU ? 61440000 : 12288000)) rtc(
`ifdef GBK_SAVESTATE
        .state_hold,.state_write(state_reg_write && state_reg_addr>=16'h0a00 && state_reg_addr<=16'h0a03),
        .state_addr(state_reg_addr[1:0]),.state_wdata(state_reg_wdata),.state_valid(state_rtc_valid),.state_rdata(state_rtc_rdata),
`endif
        .clk,.reset,.host_toggle(rtc_host_toggle),.host_valid(rtc_host_valid),
        .host_date_bcd(rtc_host_date),.host_time_bcd(rtc_host_time),
        .host_epoch(rtc_host_epoch),.cart_toggle(cart_clock_toggle),.cart_time(cart_clock_time),.persistence_request(rtc_persistence_request),
        .persistence_operation(rtc_persistence_operation),.persistence_payload(rtc_persistence_payload),
        .persistence_acknowledge(rtc_persistence_acknowledge),.persistence_reply(rtc_persistence_reply),
        .bus_write(gpio_write_q),.addr(gpio_write_q ? gpio_addr_q : pending_addr),
        .wdata(gpio_wdata_q),.size(gpio_size_q),.rdata(gpio_rdata),.read_enable(gpio_read_enable),.commanded(rtc_commanded),.irq(cartridge_irq));
    // CPU writes to the cartridge GPIO (RTC pins) land one clock after the
    // request: the RTC is bit-banged by separate instructions, and its reads
    // use the registered pending address (read state 14), never in the
    // landing clock; the live request address is not needed.
    always_ff @(posedge clk) begin
        gpio_write_q<=!reset && req && write && gpio_address && !dma_active;
        gpio_addr_q<=addr;gpio_wdata_q<=wdata;gpio_size_q<=size;
    end
    wire hit_cart  = (addr[31:24] >= 8'h08) && (addr[31:24] <= 8'h0D) && !hit_eeprom && !hit_gpio
`ifdef GBK_GAMEPAK_NATIVE_BUS
        && !native_cart
`endif
        ;
    wire hit_flash = ((addr[31:24] == 8'h0e) || (addr[31:24] == 8'h0f))
`ifdef GBK_GAMEPAK_NATIVE_BUS
        && !native_cart
`endif
        ;
    wire [31:0] flash_rdata;
    wire flash_ready;
    // DMA 1-3 read the save chip through the CPU's port, a byte filling every
    // lane. The port is taken a clock after the CPU leaves it, and the byte is
    // held until the DMA's own cycle accepts it. DMA writes do not reach it.
    wire dma_save_read=dma_engine_req && !dma_write && dma_addr[31:25]==7'h07
`ifdef GBK_GAMEPAK_NATIVE_BUS
        && !native_cart
`endif
        ;
    reg dma_save_port=0,dma_save_valid=0;
    reg [7:0] dma_save_data;
    wire dma_save_request=dma_save_port && dma_save_read && !dma_save_valid;
    always_ff @(posedge clk) begin
        dma_save_port<=!reset && dma_save_read;
        if(reset || !dma_save_read || (dma_req && dma_save_valid)) dma_save_valid<=0;
        else if(dma_save_request && flash_ready) begin dma_save_valid<=1;dma_save_data<=flash_rdata[7:0];end
    end
    wire flash_req=dma_active ? dma_save_request : req && hit_flash && read_state != 4'd3;
    wire flash_write=write && !dma_save_port;
    wire [31:0] flash_addr=dma_save_port ? dma_addr : addr;
    wire [31:0] flash_load_rdata,eeprom_load_rdata;
`ifdef GBK_SAVESTATE
    wire state_raw_active=state_save_raw_access===1'b1;
    wire state_host_eeprom=state_raw_active ? state_save_raw_eeprom===1'b1 : EEPROM && save_eeprom===1'b1;
    wire state_flash_valid,state_eeprom_valid,state_flash_host_idle,state_flash_host_done,state_eeprom_host_idle,state_eeprom_host_done;
    wire [31:0] state_flash_rdata,state_eeprom_rdata;
    wire state_rtc_valid;
    wire [31:0] state_rtc_rdata;
    assign state_save_raw_idle=state_host_eeprom ? state_eeprom_host_idle : state_flash_host_idle;
    assign state_save_raw_done=state_host_eeprom ? state_eeprom_host_done : state_flash_host_done;
`endif
    wire flash_load_valid,flash_export_locked,eeprom_export_locked,eeprom_load_valid;
    wire eeprom_ready,eeprom_bit;
    wire eeprom_cpu_read=EEPROM && read_state==4'd13;
    wire [31:0] eeprom_word={15'd0,eeprom_bit,15'd0,eeprom_bit};
    wire eeprom_access=eeprom_selected && eeprom_ready &&
        (dma_active ? (dma_req && dma_hit_eeprom && dma_size==1) :
            (req && hit_eeprom && size==1 && (write || eeprom_cpu_read)));
`ifdef GBK_SAVESTATE
    assign save_load_rdata=state_host_eeprom ? eeprom_load_rdata : flash_load_rdata;
    assign save_load_valid=state_host_eeprom ? eeprom_load_valid : flash_load_valid;
`else
    assign save_load_rdata=(EEPROM && save_eeprom===1'b1) ? eeprom_load_rdata : flash_load_rdata;
    assign save_load_valid=(EEPROM && save_eeprom===1'b1) ? eeprom_load_valid : flash_load_valid;
`endif
    assign save_export_locked=(EEPROM && save_eeprom===1'b1) ? eeprom_export_locked : flash_export_locked;
    generate if(EEPROM) begin : serial_save
        gba_eeprom #(.PROGRAM_CYCLES(FAST_CPU ? 307200 : 61440)) device (
`ifdef GBK_SAVESTATE
            .state_hold,.state_write(state_reg_write && state_reg_addr>=16'h0910 && state_reg_addr<=16'h0913),
            .state_addr(state_reg_addr[1:0]),.state_wdata(state_reg_wdata),.state_valid(state_eeprom_valid),.state_rdata(state_eeprom_rdata),
            // Cartridge import uses the raw EEPROM port exclusively. Like
            // an ordinary save import it establishes capacity from addresses.
            .state_host_access(state_raw_active
`ifdef GBK_GAMEPAK_SERIAL_IMPORT
                && cart_eeprom_import!==1'b1
`endif
                ),.state_host_idle(state_eeprom_host_idle),.state_host_done(state_eeprom_host_done),
`endif
            .clk,.reset,.access(eeprom_access),.write(dma_active ? dma_write : write),
            .bit_in(dma_active ? dma_wdata[0] : wdata[0]),
            .dma_count(dma_active && dma_controller_status[7:6]==3 ? dma_controller_status[23:8] : 16'd0),
            .bit_out(eeprom_bit),.ready(eeprom_ready),
            .load_clk(bios_load_clk),.load_reset(bios_load_reset),
            // Import precedes type discovery on some asset orders. Mirror
            // host writes into both stores; only the selected one exports.
`ifdef GBK_SAVESTATE
            .load_write(save_load_write && (!state_raw_active || state_host_eeprom)),.load_read(save_load_read && state_host_eeprom),
`else
            .load_write(save_load_write),.load_read(save_load_read && save_eeprom===1'b1),
`endif
            .load_addr(save_load_addr),.load_wdata(save_load_wdata),.load_rdata(eeprom_load_rdata),.load_valid(eeprom_load_valid),
            .export_lock(save_export_lock),.export_locked(eeprom_export_locked),.capacity_large(save_eeprom_large)
`ifdef GBK_GAMEPAK_EEPROM_WRITEBACK
            ,.game_width(save_eeprom_width),.commit_toggle(save_eeprom_commit)
`endif
        );
    end else begin : no_serial_save
`ifdef GBK_SAVESTATE
        assign state_eeprom_valid=state_frozen && !reset;assign state_eeprom_rdata=0;
        assign state_eeprom_host_idle=0;assign state_eeprom_host_done=0;
`endif
        assign eeprom_bit=1;assign eeprom_ready=1;
        assign eeprom_load_rdata=32'hffffffff;assign eeprom_load_valid=0;
        assign eeprom_export_locked=0;assign save_eeprom_large=0;
`ifdef GBK_GAMEPAK_EEPROM_WRITEBACK
        assign save_eeprom_width=0;assign save_eeprom_commit=0;
`endif
    end endgenerate
    generate if(EXTERNAL_SAVE) begin : external_save
    gba_flash_sram flash (
`ifdef GBK_SAVESTATE
        .state_hold,.state_write(state_reg_write && state_reg_addr==16'h0900),
        .state_wdata(state_reg_wdata),.state_valid(state_flash_valid),.state_rdata(state_flash_rdata),
        .state_host_idle(state_flash_host_idle),.state_host_done(state_flash_host_done),
`endif
        .clk, .reset, .req(flash_req),
        .write(flash_write), .size, .save_sram, .save_flash512, .addr(flash_addr), .wdata, .rdata(flash_rdata), .ready(flash_ready),
`ifdef GBK_SAVESTATE
        .load_read(save_load_read && !state_host_eeprom),
`else
        .load_read(save_load_read && !(EEPROM && save_eeprom===1'b1)),
`endif
        .load_valid(flash_load_valid),.boot_ready(save_boot_ready),.fault(save_fault),
`ifdef GBK_GAMEPAK_AUTO_WRITEBACK
        .guest_save_written,
`endif
        .sram_a(save_mem_a),.sram_dq(save_mem_dq),.sram_oe_n(save_mem_oe_n),
        .sram_we_n(save_mem_we_n),.sram_ub_n(save_mem_ub_n),.sram_lb_n(save_mem_lb_n),
        .load_clk(bios_load_clk), .load_reset(bios_load_reset), .load_write(save_load_write === 1'b1
`ifdef GBK_SAVESTATE
            && (!state_raw_active || !state_host_eeprom)
`endif
        ),
        .load_addr(save_load_addr), .load_wdata(save_load_wdata),
        .load_rdata(flash_load_rdata), .export_lock(save_export_lock), .export_locked(flash_export_locked)
    );
    end else begin : internal_save
`ifdef GBK_GAMEPAK_AUTO_WRITEBACK
        assign guest_save_written=1'b0;
`endif
        assign save_boot_ready=1'b1;
        assign save_fault=1'b0;
        assign flash_load_valid=1'b0;
        assign save_mem_a=17'd0;
        assign save_mem_dq=16'bz;
        assign save_mem_oe_n=1'b1;
        assign save_mem_we_n=1'b1;
        assign save_mem_ub_n=1'b1;
        assign save_mem_lb_n=1'b1;
    gba_flash flash (
`ifdef GBK_SAVESTATE
        .state_hold,.state_write(state_reg_write && state_reg_addr==16'h0900),
        .state_wdata(state_reg_wdata),.state_valid(state_flash_valid),.state_rdata(state_flash_rdata),
        .state_host_read(save_load_read && !state_host_eeprom),.state_host_idle(state_flash_host_idle),.state_host_done(state_flash_host_done),
`endif
        .clk, .reset, .req(flash_req),
        .write(flash_write), .size, .save_sram, .save_flash512, .addr(flash_addr), .wdata, .rdata(flash_rdata), .ready(flash_ready),
        .load_clk(bios_load_clk), .load_write(save_load_write === 1'b1
`ifdef GBK_SAVESTATE
            && (!state_raw_active || !state_host_eeprom)
`endif
        ),
        .load_addr(save_load_addr), .load_wdata(save_load_wdata),
        .load_rdata(flash_load_rdata), .export_lock(save_export_lock), .export_locked(flash_export_locked)
    );
    end endgenerate


    // CPU and DMA display-register writes share byte-lane decoding. Games
    // use repeating HBlank DMA for per-scanline scroll/affine effects.
    always_ff @(posedge clk) begin
        if(reset) begin
            ppu_dispcnt <= 0;
            ppu_mosaic<=0;
            ppu_bg0cnt <= 0;
            ppu_bg0hofs <= 0;
            ppu_bg0vofs <= 0;
            ppu_bg1cnt <= 0;
            ppu_bg1hofs <= 0;
            ppu_bg1vofs <= 0;
            ppu_bg2cnt <= 0;
            ppu_bg2hofs <= 0;
            ppu_bg2vofs <= 0;
            ppu_bg3cnt <= 0;
            ppu_bg3hofs <= 0;
            ppu_bg3vofs <= 0;
            ppu_bg3pa <= 0;
            ppu_bg2pa<=0;ppu_bg2pb<=0;ppu_bg2pc<=0;ppu_bg2pd<=0;
            bg2_programmed_x<=0;bg2_programmed_y<=0;
            ppu_bg3pb <= 0;
            ppu_bg3pc <= 0;
            ppu_bg3pd <= 0;
            bg3_programmed_x<=0;bg3_programmed_y<=0;
            ppu_win0h <= 0;
            ppu_win1h <= 0;
            ppu_win0v <= 0;
            ppu_win1v <= 0;
            ppu_winin <= 0;
            ppu_winout <= 0;
            ppu_bldcnt <= 0;ppu_bldalpha <= 0;ppu_bldy <= 0;
            timing_waitcnt<=0;
            sound_bias <= 16'b0;
`ifdef GBK_SAVESTATE
        end else if(state_frozen && !state_ppu_config_write)begin
            if(state_reg_write && state_reg_addr==16'h0503)timing_waitcnt<=state_reg_wdata[15:0];
`endif
        end else if(display_io_write) begin
                case ({display_io_addr[15:2],2'b00})
                    16'h0000: begin
                        ppu_dispcnt <= merge_io16(ppu_dispcnt,io_aligned[15:0],io_byteena[1:0]);
                    end
                    16'h0008: begin
                        ppu_bg0cnt <= merge_io16(ppu_bg0cnt,io_aligned[15:0],io_byteena[1:0]);
                        ppu_bg1cnt <= merge_io16(ppu_bg1cnt,io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h000c: begin
                        ppu_bg2cnt <= merge_io16(ppu_bg2cnt,io_aligned[15:0],io_byteena[1:0]);
                        ppu_bg3cnt <= merge_io16(ppu_bg3cnt,io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h0010: begin
                        ppu_bg0hofs <= merge_io16({7'b0,ppu_bg0hofs},io_aligned[15:0],io_byteena[1:0]);
                        ppu_bg0vofs <= merge_io16({7'b0,ppu_bg0vofs},io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h0014: begin
                        ppu_bg1hofs <= merge_io16({7'b0,ppu_bg1hofs},io_aligned[15:0],io_byteena[1:0]);
                        ppu_bg1vofs <= merge_io16({7'b0,ppu_bg1vofs},io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h0018: begin
                        ppu_bg2hofs <= merge_io16({7'b0,ppu_bg2hofs},io_aligned[15:0],io_byteena[1:0]);
                        ppu_bg2vofs <= merge_io16({7'b0,ppu_bg2vofs},io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h001c: begin
                        ppu_bg3hofs <= merge_io16({7'b0,ppu_bg3hofs},io_aligned[15:0],io_byteena[1:0]);
                        ppu_bg3vofs <= merge_io16({7'b0,ppu_bg3vofs},io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h0020: begin
                        ppu_bg2pa <= merge_io16(ppu_bg2pa,io_aligned[15:0],io_byteena[1:0]);
                        ppu_bg2pb <= merge_io16(ppu_bg2pb,io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h0024: begin
                        ppu_bg2pc <= merge_io16(ppu_bg2pc,io_aligned[15:0],io_byteena[1:0]);
                        ppu_bg2pd <= merge_io16(ppu_bg2pd,io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h0028: begin
                        bg2_programmed_x[15:0] <= merge_io16(bg2_programmed_x[15:0],io_aligned[15:0],io_byteena[1:0]);
                        bg2_programmed_x[27:16] <= merge_io16({4'b0,bg2_programmed_x[27:16]},io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h002c: begin
                        bg2_programmed_y[15:0] <= merge_io16(bg2_programmed_y[15:0],io_aligned[15:0],io_byteena[1:0]);
                        bg2_programmed_y[27:16] <= merge_io16({4'b0,bg2_programmed_y[27:16]},io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h0030: begin
                        ppu_bg3pa <= merge_io16(ppu_bg3pa,io_aligned[15:0],io_byteena[1:0]);
                        ppu_bg3pb <= merge_io16(ppu_bg3pb,io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h0034: begin
                        ppu_bg3pc <= merge_io16(ppu_bg3pc,io_aligned[15:0],io_byteena[1:0]);
                        ppu_bg3pd <= merge_io16(ppu_bg3pd,io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h0038: begin
                        bg3_programmed_x[15:0] <= merge_io16(bg3_programmed_x[15:0],io_aligned[15:0],io_byteena[1:0]);
                        bg3_programmed_x[27:16] <= merge_io16({4'b0,bg3_programmed_x[27:16]},io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h003c: begin
                        bg3_programmed_y[15:0] <= merge_io16(bg3_programmed_y[15:0],io_aligned[15:0],io_byteena[1:0]);
                        bg3_programmed_y[27:16] <= merge_io16({4'b0,bg3_programmed_y[27:16]},io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h0040: begin
                        ppu_win0h <= merge_io16(ppu_win0h,io_aligned[15:0],io_byteena[1:0]);
                        ppu_win1h <= merge_io16(ppu_win1h,io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h0044: begin
                        ppu_win0v <= merge_io16(ppu_win0v,io_aligned[15:0],io_byteena[1:0]);
                        ppu_win1v <= merge_io16(ppu_win1v,io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h0048: begin
                        ppu_winin <= merge_io16(ppu_winin,io_aligned[15:0],io_byteena[1:0]);
                        ppu_winout <= merge_io16(ppu_winout,io_aligned[31:16],io_byteena[3:2]);
                    end
                    16'h004c: ppu_mosaic<=merge_io16(ppu_mosaic,io_aligned[15:0],io_byteena[1:0]);
                    16'h0050: begin
                        ppu_bldcnt <= merge_io16(ppu_bldcnt,io_aligned[15:0],io_byteena[1:0]) & 16'h3fff;
                        ppu_bldalpha <= merge_io16(ppu_bldalpha,io_aligned[31:16],io_byteena[3:2]) & 16'h1f1f;
                    end
                    16'h0054: ppu_bldy <= merge_io16(ppu_bldy,io_aligned[15:0],io_byteena[1:0]) & 16'h001f;
                    16'h0204: timing_waitcnt<=merge_io16(timing_waitcnt,io_aligned[15:0],io_byteena[1:0]) & 16'h5fff;
                    16'h0088: begin
                        sound_bias <= merge_io16(sound_bias,io_aligned[15:0],io_byteena[1:0]);
                    end
                    default: begin end
                endcase
        end
    end

    // Return the containing aligned word. The CPU selects byte/halfword lanes.
    // Reads of the display registers come from this copy of what was written,
    // not from the registers themselves: those sit beside the graphics logic,
    // and a wide read mux to all of them is costly. All reset to zero, which
    // the copy does while reset is held (the host holds it for milliseconds).
    // The block RAM's output is one clock behind its address; state 15 waits.
    (* ramstyle="M10K, no_rw_check" *) reg [3:0][7:0] display_copy[0:31];
`ifdef GBK_SIM
    initial for(integer n=0;n<32;n=n+1)display_copy[n]=0;
`endif
    reg [4:0] display_copy_clear=0;
    reg [31:0] display_copy_q;
    wire [4:0] display_copy_read=display_copy_addr[6:2];
    wire display_copy_write=display_io_write && display_io_addr[15:7]==0;
    // Written a clock after the registers: a read's address is at least two
    // clocks behind the write it follows.
    reg [4:0] display_copy_index;
    reg [3:0] display_copy_lanes=0;
    reg [31:0] display_copy_data;
    always_ff @(posedge clk) begin
        display_copy_clear<=display_copy_clear+1'b1;
        display_copy_index<=reset ? display_copy_clear : display_io_addr[6:2];
        display_copy_lanes<=reset ? 4'hf : display_copy_write ? io_byteena : 4'h0;
        display_copy_data<=reset ? 32'd0 : io_aligned;
        if(display_copy_lanes[0])display_copy[display_copy_index][0]<=display_copy_data[7:0];
        if(display_copy_lanes[1])display_copy[display_copy_index][1]<=display_copy_data[15:8];
        if(display_copy_lanes[2])display_copy[display_copy_index][2]<=display_copy_data[23:16];
        if(display_copy_lanes[3])display_copy[display_copy_index][3]<=display_copy_data[31:24];
        display_copy_q<=display_copy[display_copy_read];
        display_copy_q_read<=display_copy_read;
    end
    // Bits that do not exist read as zero.
    reg [4:0] display_copy_q_read;
    reg [31:0] display_copy_mask;
    always_comb case(display_copy_q_read)
        5'h00,5'h13:display_copy_mask=32'h0000ffff;
        5'h02:display_copy_mask=32'hdfffdfff; // bit 13 exists only in BG2CNT and BG3CNT
        5'h04,5'h05,5'h06,5'h07:display_copy_mask=32'h01ff01ff;
        5'h0a,5'h0b,5'h0e,5'h0f:display_copy_mask=32'h0fffffff;
        5'h12:display_copy_mask=32'h3f3f3f3f;
        5'h14:display_copy_mask=32'h1f1f3fff;
        5'h15:display_copy_mask=32'h0000001f;
        default:display_copy_mask=32'hffffffff;
    endcase
    wire [31:0] display_copy_word=display_copy_q & display_copy_mask;
`ifdef GBK_SIM
    // The copy must equal the registers after a reset long enough to clear it.
    integer display_copy_cleared=0;
    always @(negedge clk) begin
        if(reset)display_copy_cleared<=display_copy_cleared+1;
        else if(display_copy_cleared<34)display_copy_cleared<=0;
        if(!reset && display_copy_cleared>=34 && display_copy_lanes==0 && (
            (display_copy[0]&32'hffff)!=={16'd0,ppu_dispcnt} || display_copy[2]!=={ppu_bg1cnt,ppu_bg0cnt} || display_copy[3]!=={ppu_bg3cnt,ppu_bg2cnt} ||
            (display_copy[4]&32'h01ff01ff)!=={7'd0,ppu_bg0vofs,7'd0,ppu_bg0hofs} || (display_copy[5]&32'h01ff01ff)!=={7'd0,ppu_bg1vofs,7'd0,ppu_bg1hofs} ||
            (display_copy[6]&32'h01ff01ff)!=={7'd0,ppu_bg2vofs,7'd0,ppu_bg2hofs} || (display_copy[7]&32'h01ff01ff)!=={7'd0,ppu_bg3vofs,7'd0,ppu_bg3hofs} ||
            display_copy[8]!=={ppu_bg2pb,ppu_bg2pa} || display_copy[9]!=={ppu_bg2pd,ppu_bg2pc} ||
            (display_copy[10]&32'h0fffffff)!=={4'd0,bg2_programmed_x} || (display_copy[11]&32'h0fffffff)!=={4'd0,bg2_programmed_y} ||
            display_copy[12]!=={ppu_bg3pb,ppu_bg3pa} || display_copy[13]!=={ppu_bg3pd,ppu_bg3pc} ||
            (display_copy[14]&32'h0fffffff)!=={4'd0,bg3_programmed_x} || (display_copy[15]&32'h0fffffff)!=={4'd0,bg3_programmed_y} ||
            display_copy[16]!=={ppu_win1h,ppu_win0h} || display_copy[17]!=={ppu_win1v,ppu_win0v} || display_copy[18]!=={ppu_winout,ppu_winin} ||
            (display_copy[19]&32'hffff)!=={16'd0,ppu_mosaic} || (display_copy[20]&32'h1f1f3fff)!=={ppu_bldalpha,ppu_bldcnt} || (display_copy[21]&32'h1f)!=={27'd0,ppu_bldy[4:0]}))
            $fatal(1,"The display register copy differs from the registers");
    end
`endif
    function automatic [31:0] io_word(input [31:0] a);
        begin
            case ({a[15:2],2'b00})
                16'h0000: io_word=display_copy_word;
                16'h0004: io_word={8'b0,vcount,dispstat_value};
                // MOSAIC (4C) and BLDY (54) are write-only.
                16'h0008,16'h000c,16'h0010,16'h0014,16'h0018,16'h001c,
                16'h0020,16'h0024,16'h0028,16'h002c,16'h0030,16'h0034,
                16'h0038,16'h003c,16'h0040,16'h0044,16'h0048,16'h0050: io_word=display_copy_word;
                16'h0204: io_word={16'd0,timing_waitcnt};
                16'h0060,16'h0064,16'h0068,16'h006c,
                16'h0070,16'h0074,16'h0078,16'h007c,
                16'h0080,16'h0084,16'h0090,16'h0094,16'h0098,16'h009c: io_word=apu_rdata;
                16'h0088: io_word={16'b0,sound_bias};
                16'h0130: io_word={keycnt,6'd0,controller_keys};
                16'h0120,16'h0124,16'h0128,16'h0134,16'h0140,16'h0150,16'h0154,16'h0158:io_word=serial_rdata;
                16'h0300: io_word={31'd0,postflg===1'b1};
                16'h0200,16'h0208: io_word=interrupt_rdata;
                default: if(a[15:0]>=16'h0100 && a[15:0]<=16'h010f) io_word=timer_rdata;
                         else if(a[15:0]>=16'h00b0 && a[15:0]<=16'h00df) io_word=dma_cfg_rdata;
                         else io_word=0;
            endcase
        end
    endfunction
    // Clock raise step 2a: a CPU I/O register write is captured here and
    // performed on the next clock, so the requester's address and data reach
    // the registers through one register stage. It is acknowledged when it is
    // performed; the CPU holds a write until then, and the held copy is not
    // captured twice. DMA cannot start while a CPU I/O write is captured or
    // pending, so CPU and DMA writes keep their original order.
    wire cpu_io_write_request=!dma_active && req && write && hit_io;
    // Step 2b: DMA writes to I/O use the same register. They still reach only
    // the shared display/sound/serial write path, as before.
    // The DMA sees ready only on clocks its timing budget allows (dma_req).
    // A registered DMA write lands on the clock after capture; if the budget
    // is closed then, the write has happened but the DMA has not seen it, and
    // reissuing it would write the FIFO or display register twice (sound DMA
    // overfilled its FIFO and dropped words). Remember the landed write and
    // acknowledge it on the next allowed clock instead.
    reg dma_io_write_landed;
    wire dma_io_write_request=dma_active && dma_req && dma_write && dma_addr[31:24]==8'h04 && !dma_io_write_landed;
    reg io_write_pending,io_write_from_dma;
    reg [31:0] io_write_addr,io_write_data;
    reg [1:0] io_write_size;
    wire io_write_now=io_write_pending && (io_write_from_dma ? dma_active : !dma_active);
    wire cpu_io_write_now=io_write_now && !io_write_from_dma;
    // Address selection for the timer/interrupt/DMA ports, from registers
    // only: a CPU read is never captured while a CPU write is pending (DMA
    // resets the read; a landing write precedes the next capture).
    wire cpu_io_write_sel=io_write_pending && !io_write_from_dma;
    // A pending write always lands on the next clock (DMA cannot start while a
    // CPU write is pending, and a DMA write holds DMA active), so the pending
    // register itself is the hold, without the DMA ownership term.
    assign io_tick_hold=io_write_pending;
    always_ff @(posedge clk) begin
        if(reset) io_write_pending<=0;
        else if(io_write_now) io_write_pending<=0;
        else if(!io_write_pending && cpu_io_write_request && io_synced!==1'b0 && timer_write_wait==0) begin
            io_write_pending<=1;io_write_from_dma<=0;io_write_addr<=addr;io_write_data<=wdata;io_write_size<=size;
        end else if(!io_write_pending && dma_io_write_request) begin
            io_write_pending<=1;io_write_from_dma<=1;io_write_addr<=dma_addr;io_write_data<=dma_wdata;io_write_size<=dma_size;
        end
    end
    always_ff @(posedge clk) begin
        if(reset || dma_req) dma_io_write_landed<=0;
        else if(io_write_now && io_write_from_dma) dma_io_write_landed<=1;
    end
    // Timer registers change two cycles after the write. The registered
    // write keeps its value until the next one, which cannot be captured
    // before this one is done.
    reg [1:0] timer_write_wait;
    wire timer_write_now=timer_write_wait!=0 && ((timer_write_wait==1 && peripheral_tick) || cpu_io_write_request);
    always_ff @(posedge clk) begin
        if(reset || timer_write_now) timer_write_wait<=0;
        else if(io_write_timer) timer_write_wait<=2;
        else if(timer_write_wait!=0 && peripheral_tick) timer_write_wait<=timer_write_wait-1'b1;
    end
    wire io_write_timer=cpu_io_write_now && io_write_addr[15:0]>=16'h0100 && io_write_addr[15:0]<=16'h010F;
    wire io_write_interrupt=cpu_io_write_now && ((io_write_addr[15:2]==(16'h0200 >> 2)) ||
        (io_write_addr[15:2]==(16'h0208 >> 2)));
    wire io_write_dma=cpu_io_write_now && io_write_addr[15:0]>=16'h00B0 && io_write_addr[15:0]<=16'h00DF;
    // Merge each register locally. Feeding a shared readback mux into every
    // write port wastes logic and routing on the nearly full Pocket FPGA.
`ifdef GBK_SAVESTATE
    wire state_ppu_access=state_frozen && state_reg_addr[15:8]==6 && state_reg_addr[7:0]<26;
    // Registered for the read word's address selection: the register access
    // machine settles at least a clock after an address change, and a CPU
    // read is not captured in the clock after the hold ends.
    reg state_ppu_read_q=0;
    always_ff @(posedge clk) state_ppu_read_q<=!reset && state_ppu_access;
    // The display copy's output follows its address by a clock.
    reg [7:0] state_ppu_settled=8'hff;
    always_ff @(posedge clk) state_ppu_settled<=!reset && state_ppu_access && state_ppu_read_q ? state_reg_addr[7:0] : 8'hff;
    wire state_ppu_config_write=state_ppu_access && state_reg_write && state_reg_addr[7:0]<22 && state_reg_addr[7:0]!=1;
    wire [31:0] display_copy_addr=state_ppu_read_q ? state_ppu_io_addr : pending_addr;
    wire [31:0] state_ppu_io_addr={16'h0400,6'd0,state_reg_addr[7:0],2'd0};
    // Reuse the ordinary I/O read mux and write merge/decode. Only hidden
    // timing/reference state needs dedicated access, not a second PPU bank.
`ifdef GBK_LINK_MULTIPLAYER
    // always_comb includes globals read inside io_word in its sensitivity.
    // A continuous function call can stay stale in event-driven simulation
    // when only a peripheral changes (e.g. polling Busy or clearing IF).
    logic [31:0] shared_io_word;
    always_comb shared_io_word=io_word(state_ppu_read_q ? state_ppu_io_addr : pending_addr);
`else
    wire [31:0] shared_io_word=io_word(state_ppu_read_q ? state_ppu_io_addr : pending_addr);
`endif
    wire [31:0] display_io_addr=state_ppu_config_write ? state_ppu_io_addr : io_write_addr;
    wire [31:0] display_io_data=state_ppu_config_write ? state_reg_wdata : io_write_data;
    wire [1:0] display_io_size=state_ppu_config_write ? 2'd2 : io_write_size;
    wire display_io_write=state_ppu_config_write || io_write_now;
`else
    wire [31:0] display_copy_addr=pending_addr;
    wire [31:0] display_io_addr=io_write_addr;
    wire [31:0] display_io_data=io_write_data;
    wire [1:0] display_io_size=io_write_size;
    wire display_io_write=io_write_now;
`endif
    wire [31:0] io_aligned = align_store_data(display_io_data,display_io_size,display_io_addr[1:0]);
    wire [3:0] io_byteena = display_io_size==0 ? (4'b0001 << display_io_addr[1:0]) :
        display_io_size==1 ? (display_io_addr[1] ? 4'b1100 : 4'b0011) : 4'b1111;
    wire [31:0] serial_rdata;
    wire serial_irq;
    gba_serial #(.FIXED_CABLE_CLOCK(FAST_CPU)) serial(
        .clk,.reset,.cycle_enable(peripheral_tick),.stopped(guest_stopped),
`ifdef GBK_SAVESTATE
        .state_prepare(state_dma_request),.state_hold(state_hold),
        .state_write(state_reg_write && state_reg_addr[15:8]==8 && state_reg_addr[7:0]<10),
`ifdef GBK_STATE_SERIAL
        .state_shift(state_reg_shift[0] && state_reg_addr[15:8]==8 && state_reg_addr[7:0]<10),.state_restore(state_reg_shift[1]),
`endif
        .state_addr(state_reg_addr[3:0]),.state_wdata(state_reg_wdata),.state_valid(state_serial_valid),.state_rdata(state_serial_rdata),
`endif
        .access(display_io_write || (read_state==1 && pending_addr[31:16]==16'h0400)),
        .write(display_io_write),.addr(display_io_write ? display_io_addr : pending_addr),
        .wdata(display_io_data),.size(display_io_size),.rdata(serial_rdata),.irq(serial_irq),
        .pins_in(link_pins_in),.pins_out(link_pins_out),.pins_dir(link_pins_dir));
    wire signed [15:0] guest_audio_left,guest_audio_right;
    assign audio_left=guest_stopped ? 16'sd0 : guest_audio_left;
    assign audio_right=guest_stopped ? 16'sd0 : guest_audio_right;
    gba_apu #(.CYCLE_ENABLE(1)) apu(.clk,.reset,.cycle_enable(peripheral_tick),.timer_overflow(timer_overflow[1:0]),
`ifdef GBK_SAVESTATE
        .state_hold,.state_write(state_reg_write && state_reg_addr[15:8]==7 && state_reg_addr[7:0]<64),
`ifdef GBK_STATE_SERIAL
        .state_shift(state_reg_shift[0] && state_reg_addr[15:8]==7 && state_reg_addr[7:0]<64),.state_restore(state_reg_shift[1]),
`endif
        .state_addr(state_reg_addr[5:0]),.state_wdata(state_reg_wdata),.state_valid(state_apu_valid),.state_rdata(state_apu_rdata),
`endif
        // Writes use the registered write's address; CPU reads select their
        // data at pending_addr, as the serial port and the timer, interrupt
        // and DMA registers do (a wave RAM read waits in read state 15).
        .bus_write(display_io_write),.addr(display_io_write ? display_io_addr : pending_addr),.wdata(display_io_data),
        .size(display_io_size),.rdata(apu_rdata),.fifo_request(audio_fifo_request),
        .audio_left(guest_audio_left),.audio_right(guest_audio_right));
    function automatic [15:0] merge_io16(input [15:0] old_value,new_value,input [1:0] lanes);
        merge_io16 = {lanes[1] ? new_value[15:8] : old_value[15:8],
                      lanes[0] ? new_value[7:0] : old_value[7:0]};
    endfunction

    // CPU stores arrive as a 32-bit value plus a transfer size.  Keep the
    // untouched lanes intact for byte and halfword accesses; this matters for
    // packed palette entries, VRAM pixels, and Thumb STRB/STRH instructions.
    function automatic [31:0] merge_store(
        input [31:0] old_word,
        input [31:0] new_word,
        input [1:0]  store_size,
        input [1:0]  byte_addr
    );
        begin
            case (store_size)
                2'b00: begin
                    case (byte_addr)
                        2'b00: merge_store = {old_word[31:8], new_word[7:0]};
                        2'b01: merge_store = {old_word[31:16], new_word[7:0], old_word[7:0]};
                        2'b10: merge_store = {old_word[31:24], new_word[7:0], old_word[15:0]};
                        default: merge_store = {new_word[7:0], old_word[23:0]};
                    endcase
                end
                2'b01: begin
                    merge_store = byte_addr[1]
                        ? {new_word[15:0], old_word[15:0]}
                        : {old_word[31:16], new_word[15:0]};
                end
                default: merge_store = new_word;
            endcase
        end
    endfunction

    // The CPU and DMA present narrow stores right-justified. Physical
    // byte-enable RAMs instead consume data in the selected byte lanes.
    function automatic [31:0] align_store_data(
        input [31:0] source,
        input [1:0] store_size,
        input [1:0] byte_addr
    );
        begin
            case (store_size)
                2'b00: align_store_data = {24'b0, source[7:0]} << (byte_addr * 8);
                2'b01: align_store_data = {16'b0, source[15:0]} << (byte_addr[1] * 16);
                default: align_store_data = source;
            endcase
        end
    endfunction
    // Palette and VRAM are 16 bits wide: a CPU byte store there writes the
    // byte to both halves of its halfword, except in sprite VRAM, where it
    // is ignored (from 0x14000 in the bitmap modes, 0x10000 otherwise).
    wire [31:0] video_store_data = size==2'b00 ? {4{wdata[7:0]}} : align_store_data(wdata,size,addr[1:0]);
    wire [3:0] video_store_byteena = size[1] ? 4'b1111 : addr[1] ? 4'b1100 : 4'b0011;
    wire video_byte_ignored = size==2'b00 && addr[16] &&
        (addr[15] || addr[14] || ppu_dispcnt[2:0]<3'd3);

    // 0=idle, 1=internal RAM read, 2=cartridge read, 3=data ready,
    // 4=external EWRAM read, 5/6=registered internal RAM read.
    assign ready = !dma_active && (
`ifdef GBK_GAMEPAK_NATIVE_BUS
                   native_cpu_access ? (req && native_cpu_response_valid) :
`endif
                   cart_cpu_fast_ready || ewram_cpu_fast_ready || rom_line_hit ||
`ifdef GBK_POCKET
                   iwram_cache_hit ||
`endif
                   (read_state == 3'd3) ||
                   (eeprom_cpu_read && eeprom_ready) ||
                   (req && write && hit_eeprom && eeprom_ready) ||
                   (req && write && !hit_io && !hit_flash && !hit_eeprom && !(EXTERNAL_EWRAM && hit_ewram)) ||
                   (req && write && hit_io && cpu_io_write_now) ||
                   (req && write && hit_flash && flash_ready) ||
                   (EXTERNAL_EWRAM && req && write && hit_ewram && ewram_cpu_write_complete));
    // A delayed cartridge response belongs to the latched request, even
    // when a blanking-triggered DMA starts before that response arrives.
    assign cart_req = cart_port_busy && !cart_cpu_response_valid && !cart_dma_response_valid;
    always_ff @(posedge clk) begin
        if (reset) begin
            cart_port_busy <= 0;
            cart_owner_dma <= 0;
            cart_cpu_response_valid <= 0;
            cart_dma_response_valid <= 0;
            cart_response_data <= 0;
            cart_addr <= 0;
            cart_streaming <= 0;
`ifdef GBK_GAMEPAK_NATIVE_BUS
            cart_write<=0;cart_size<=0;cart_wdata<=0;
            native_cpu_response_valid<=0;native_cpu_response_data<=0;
`endif
        end else begin
`ifdef GBK_GAMEPAK_NATIVE_BUS
            if(!native_cart || (!dma_active && native_cpu_access && req && native_cpu_response_valid))
                native_cpu_response_valid<=0;
`endif
            if (dma_active || (cart_cpu_response_valid && read_state == 4'd2))
                cart_cpu_response_valid <= 0;
            if (cart_dma_response_valid && dma_req)
                cart_dma_response_valid <= 0;
            if (cart_port_busy && cart_ready) begin
                cart_port_busy <= 0;
                cart_response_data <= cart_rdata;
                if (cart_owner_dma) cart_dma_response_valid <= 1;
`ifdef GBK_GAMEPAK_NATIVE_BUS
                else if(native_cart)begin
                    // Side-effecting reads and all stores must retire once,
                    // even if DMA starts while the physical bus is busy.
                    native_cpu_response_valid<=1;
                    native_cpu_response_data<=cart_rdata;
                end
`endif
                else if (!dma_active && !cart_cpu_fast_ready) cart_cpu_response_valid <= 1;
            end else if (!cart_port_busy && !cart_cpu_response_valid && !cart_dma_response_valid) begin
                // The idle port follows the candidate address; a request
                // below latches it by setting busy (no decode on the load).
                cart_addr <= {cart_offset[31:25],cart_offset[24:0] & cart_rom_mask};
`ifdef GBK_GAMEPAK_NATIVE_BUS
                if(native_cart)begin
                    if(dma_active && dma_req && native_dma_access)begin
                        cart_port_busy<=1;cart_owner_dma<=1;
                        cart_addr<={5'd0,dma_addr[26:0]};cart_write<=dma_write;
                        cart_size<=dma_size;cart_wdata<=dma_wdata;cart_streaming<=0;
                    end else if(!dma_active && req && native_cpu_access && !native_cpu_response_valid)begin
                        cart_port_busy<=1;cart_owner_dma<=0;
                        cart_addr<={5'd0,addr[26:0]};cart_write<=write;
                        cart_size<=size;cart_wdata<=wdata;cart_streaming<=0;
                    end
                end else
`endif
                if (dma_active && dma_req && !dma_write &&
                    dma_addr[31:24] >= 8'h08 && dma_addr[31:24] <= 8'h0d && !dma_hit_eeprom) begin
                    cart_port_busy <= 1;
                    cart_owner_dma <= 1;
                    // Graphics DMA streams should not displace CPU ROM code.
                    // Latch the hint with the address until this owner retires.
                    cart_streaming <= debug_dma_destination[31:24] == 8'h06;
                end else if (!dma_active && req && !write && hit_cart && read_state != 4'd3 && !rom_line_hit) begin
                    cart_port_busy <= 1;
                    cart_owner_dma <= 0;
                    cart_streaming <= 0;
                end
            end
        end
    end
    assign ppu_vram_write = req && write && hit_vram && !dma_active;
    assign ppu_vram_addr = {addr[16:2], addr[1]};
    assign ppu_vram_wdata = addr[1] ? wdata[31:16] : wdata[15:0];
    assign render_cpu_write = RENDER_SCHEDULER &&
        ((!dma_active && req && write && hit_vram && !video_byte_ignored) ||
         (dma_active && dma_req && dma_write && dma_ready_signal && dma_addr[31:24] == 8'h06));
    // A stalled CPU request can remain asserted throughout DMA. It must
    // never write the address selected for a DMA read (or a pending read).
    wire [14:0] render_cpu_word = (dma_active && dma_req && dma_addr[31:24] == 8'h06)
        ? dma_addr[16:2] :
        ((RENDER_SCHEDULER && (read_state == 3'd5 || read_state == 3'd6) &&
          pending_addr[31:24] == 8'h06) ? pending_addr[16:2] : addr[16:2]);
    // The last 32 KiB of each 128 KiB repeats the sprite area before it.
    assign render_cpu_addr = {render_cpu_word[14],render_cpu_word[13] && !render_cpu_word[14],render_cpu_word[12:0]};
    assign render_cpu_wdata = (dma_active && dma_req && dma_write && dma_addr[31:24] == 8'h06)
        ? align_store_data(dma_wdata, dma_size, dma_addr[1:0])
        : video_store_data;
    assign render_cpu_byteena = (dma_active && dma_req && dma_write && dma_addr[31:24] == 8'h06)
        ? ((dma_size == 2'b00) ? (4'b0001 << dma_addr[1:0]) :
           (dma_size == 2'b01) ? (dma_addr[1] ? 4'b1100 : 4'b0011) : 4'b1111)
        : video_store_byteena;
`ifdef GBK_POCKET
    assign iwram_ram_addr = (dma_req && dma_addr[31:24] == 8'h03)
        ? dma_addr[14:2]
        : ((read_state == 3'd5 || read_state == 3'd6 || read_state == 4'd9 ||
            read_state == 4'd10 || read_state == 4'd11) &&
           pending_addr[31:24] == 8'h03)
          ? pending_addr[14:2] : addr[14:2];
    assign iwram_ram_wdata = (dma_req && dma_addr[31:24] == 8'h03)
        ? align_store_data(dma_wdata, dma_size, dma_addr[1:0])
        : align_store_data(wdata, size, addr[1:0]);
    assign iwram_ram_byteena = (dma_req && dma_addr[31:24] == 8'h03)
        ? ((dma_size == 2'b00) ? (4'b0001 << dma_addr[1:0]) :
           (dma_size == 2'b01) ? (dma_addr[1] ? 4'b1100 : 4'b0011) : 4'b1111)
        : ((size == 2'b00) ? (4'b0001 << addr[1:0]) :
           (size == 2'b01) ? (addr[1] ? 4'b1100 : 4'b0011) : 4'b1111);
    assign iwram_ram_write = (req && write && hit_iwram && !dma_active) ||
                             (dma_req && dma_write && dma_ready_signal && dma_addr[31:24] == 8'h03);
    gba_pocket_iwram iwram_storage (
        .clk, .write(iwram_ram_write), .addr(iwram_ram_addr),
        .wdata(iwram_ram_wdata), .byteena(iwram_ram_byteena),
        .rdata(iwram_ram_rdata)
    );
    assign debug_probe_iwram_index = iwram_ram_addr;
    assign debug_probe_iwram_rdata = iwram_ram_rdata;
    // Trace the physical IWRAM write port, including DMA and byte lanes.
    // The BIOS IRQ vector lives in the final word at 03FFFFFC.
    always_ff @(posedge clk) begin
        if (reset) begin
            debug_irq_vector_write_data <= 32'b0;
            debug_irq_vector_write_status <= 16'b0;
        end else if (iwram_ram_write && iwram_ram_addr == 13'h1FFF) begin
            debug_irq_vector_write_data <= iwram_ram_wdata;
            debug_irq_vector_write_status <= {
                debug_irq_vector_write_status[15:5] + 11'd1,
                dma_req && dma_addr[31:24] == 8'h03,
                iwram_ram_byteena
            };
        end
    end
    assign pal_ram_addr = dma_active && dma_req && dma_addr[31:24] == 8'h05
        ? dma_addr[9:2]
        : (read_state == 4'd7 || read_state == 4'd8) ? pending_addr[9:2] : addr[9:2];
    assign pal_ram_wdata = dma_active
        ? align_store_data(dma_wdata, dma_size, dma_addr[1:0])
        : video_store_data;
    assign pal_ram_byteena = dma_active
        ? ((dma_size == 2'b00) ? (4'b0001 << dma_addr[1:0]) :
           (dma_size == 2'b01) ? (dma_addr[1] ? 4'b1100 : 4'b0011) : 4'b1111)
        : video_store_byteena;
    assign pal_ram_write = dma_active
        ? (dma_req && dma_write && dma_ready_signal && dma_addr[31:24] == 8'h05)
        : (req && write && hit_pal);
    // Mirror palette entry zero for the final mode-2 window mux. Both
    // CPU and DMA byte enables follow the physical palette write port.
    logic [15:0] backdrop_live;
    always_ff @(posedge clk) begin
        if (reset) backdrop_live <= 0;
        else if (pal_ram_write && pal_ram_addr == 0) begin
            if (pal_ram_byteena[0]) backdrop_live[7:0] <= pal_ram_wdata[7:0];
            if (pal_ram_byteena[1]) backdrop_live[15:8] <= pal_ram_wdata[15:8];
        end
    end
    // Fast-forward palette replay. Games draw gradients by rewriting a
    // palette word in every visible line's HBlank (HBlank DMA). During
    // fast-forward the guest's lines do not line up with scanout's, so the
    // live word shows other lines' colours in bands. Track one palette word
    // written in a visible line's HBlank, with a shadow of its bytes; the
    // replay records it with each guest line, and scanout draws that word
    // with the value recorded mid-way through its own guest line (before that
    // line's HBlank, so the value the previous HBlank wrote). It is released
    // after a frame without such writes to it. Known bytes mirror the
    // palette RAM exactly (same writes, same byte enables).
    logic ffp_valid,ffp_seen;
    logic [7:0] ffp_addr;
    logic [31:0] ffp_value;
    logic [3:0] ffp_known;
    wire ffp_hit=ffp_valid && pal_ram_addr==ffp_addr;
    wire ffp_line_write=!display_vblank && display_hblank;
    wire ffp_take=pal_ram_write && (ffp_hit || (!ffp_valid && ffp_line_write));
    wire ffp_frame_end=vblank_trigger;
    always_ff @(posedge clk) begin
        if (reset
`ifdef GBK_SAVESTATE
            || state_frozen
`endif
            ) begin
            ffp_valid <= 0; ffp_seen <= 0; ffp_known <= 0; ffp_addr <= 0; ffp_value <= 0;
        end else begin
            if (ffp_frame_end) begin
                ffp_seen <= 0;
                if (!ffp_seen) ffp_valid <= 0;
            end
            if (ffp_take) begin
                for (integer b = 0; b < 4; b = b + 1)
                    if (pal_ram_byteena[b]) ffp_value[b*8+:8] <= pal_ram_wdata[b*8+:8];
                ffp_known <= (ffp_hit ? ffp_known : 4'b0) | pal_ram_byteena;
                ffp_addr <= pal_ram_addr;
                ffp_valid <= 1;
                if (ffp_line_write && !ffp_frame_end) ffp_seen <= 1;
            end
        end
    end
    assign ff_palette_live={ffp_valid && &ffp_known[3:2],ffp_valid && &ffp_known[1:0],ffp_addr,ffp_value};
    wire ffp_on=ff_palette_replaying===1'b1;
    wire [7:0] ffp_draw_addr=ff_palette_drawn[39:32];
    wire [1:0] ffp_draw_halves=ff_palette_drawn[41:40];
    wire [31:0] ffp_draw_value=ff_palette_drawn[31:0];
    assign ppu_backdrop_color=ffp_on && ffp_draw_halves[0] && ffp_draw_addr==8'd0 ? ffp_draw_value[15:0] : backdrop_live;
    // Halves of a palette RAM word that take the replayed value.
    function automatic [1:0] ffp_match(input on,input [7:0] word,input [7:0] addr,input [1:0] halves);
        ffp_match=on && word==addr ? halves : 2'b00;
    endfunction
    function automatic [31:0] ffp_word(input [1:0] take,input [31:0] value,input [31:0] word);
        ffp_word={take[1] ? value[31:16] : word[31:16],take[0] ? value[15:0] : word[15:0]};
    endfunction
    assign pal_bg_render_addr = (ppu_dispcnt[2:0] == 3'd4)
        // Bitmap lookup is an entry index; the physical palette port uses
        // a byte offset, like the text BG lookup. Preserve index bit zero
        // as the halfword lane rather than dropping it into the byte lane.
        ? {ppu_palette_read_addr[7:0],1'b0} : ppu_bg_palette_read_addr;
    // VRAM scheduler data can change on every render clock. Register its
    // resolved palette address before the RAM's synchronous read port so the
    // BG/window priority chain does not have to reach a hard RAM in one
    // 133 MHz cycle. The next 12.288 MHz video pixel is over ten render
    // clocks away, leaving time for this stage and the RAM read.
    logic [8:0] pal_bg_render_addr_stage;
    logic [1:0] pal_bg_half_pipeline, pal_obj_half_pipeline;
    logic [6:0] pal_bg_word_stage0,pal_bg_word_stage1;
    logic [1:0] pal_bg_word_valid;
    // Mode 2 can change lanes immediately when the returned RAM word already
    // matches its request. Qualifying by the returned word tag preserves the
    // BIOS pixel deadline without combining a new lane with another word.
    wire pal_bg_half_select = ppu_dispcnt[2:0]==3'd2 && pal_bg_word_valid[1] &&
        pal_bg_word_stage1==pal_bg_render_addr[8:2]
        ? pal_bg_render_addr[1] : pal_bg_half_pipeline[1];
    wire render_reset;
    gba_reset_sync render_reset_sync(.clk(render_clk),.reset_in(reset),.reset_out(render_reset));
    always_ff @(posedge render_clk) begin
        if (render_reset) begin
            pal_bg_render_addr_stage <= 9'd0;
            pal_bg_half_pipeline <= 0;
            pal_obj_half_pipeline <= 0;
            pal_bg_word_stage0 <= 0;pal_bg_word_stage1 <= 0;pal_bg_word_valid <= 0;
        end else begin
            pal_bg_render_addr_stage <= pal_bg_render_addr;
            // Keep the halfword lane with the address through the RAM's
            // registered address and output. A live lane selects the wrong
            // colour whenever the next request changes bit 1.
            pal_bg_half_pipeline <= {pal_bg_half_pipeline[0],pal_bg_render_addr_stage[1]};
            pal_obj_half_pipeline <= {pal_obj_half_pipeline[0],ppu_obj_palette_read_addr[1]};
            pal_bg_word_stage0 <= pal_bg_render_addr_stage[8:2];
            pal_bg_word_stage1 <= pal_bg_word_stage0;
            pal_bg_word_valid <= {pal_bg_word_valid[0],1'b1};
        end
    end
    gba_pocket_palette palette_storage (
        .cpu_clk(clk), .cpu_write(pal_ram_write), .cpu_addr(pal_ram_addr),
        .cpu_wdata(pal_ram_wdata), .cpu_byteena(pal_ram_byteena),
        .cpu_rdata(pal_ram_rdata), .ppu_clk(render_clk),
        .ppu_addr({1'b0, pal_bg_render_addr_stage[8:2]}), .ppu_rdata(pal_ppu_rdata)
    );
    // Independent runner-up BG lookup for color blending. Every CPU/DMA
    // palette write reaches this copy too.
    wire [31:0] second_palette_word;
    reg [8:0] second_palette_addr;
    reg [1:0] second_palette_half;
    always @(posedge render_clk) begin
        if(render_reset) begin second_palette_addr<=0;second_palette_half<=0;end
        else begin
            second_palette_addr<=ppu_second_palette_read_addr;
            second_palette_half<={second_palette_half[0],second_palette_addr[1]};
        end
    end
    gba_pocket_palette second_palette_storage(
        .cpu_clk(clk),.cpu_write(pal_ram_write),.cpu_addr(pal_ram_addr),
        .cpu_wdata(pal_ram_wdata),.cpu_byteena(pal_ram_byteena),.cpu_rdata(),
        .ppu_clk(render_clk),.ppu_addr({1'b0,second_palette_addr[8:2]}),.ppu_rdata(second_palette_word));
    // A second copy supplies the OBJ palette without stealing the BG read
    // port. Both copies receive every CPU and DMA palette write.
    gba_pocket_palette obj_palette_storage (
        .cpu_clk(clk), .cpu_write(pal_ram_write), .cpu_addr(pal_ram_addr),
        .cpu_wdata(pal_ram_wdata), .cpu_byteena(pal_ram_byteena),
        .cpu_rdata(), .ppu_clk(render_clk),
        .ppu_addr({1'b1, ppu_obj_palette_read_addr[8:2]}),
        .ppu_rdata(pal_obj_ppu_rdata)
    );
    // Replay override flags, staged beside each RAM's registered address
    // and registered output, so the word and its flags arrive together.
    logic [1:0] ffp_bg_take_a,ffp_bg_take_b,ffp_second_take_a,ffp_second_take_b,ffp_obj_take_a,ffp_obj_take_b;
    always_ff @(posedge render_clk) begin
        if (render_reset) begin
            ffp_bg_take_a <= 0; ffp_bg_take_b <= 0;
            ffp_second_take_a <= 0; ffp_second_take_b <= 0;
            ffp_obj_take_a <= 0; ffp_obj_take_b <= 0;
        end else begin
            ffp_bg_take_a <= ffp_match(ffp_on,{1'b0,pal_bg_render_addr_stage[8:2]},ffp_draw_addr,ffp_draw_halves);
            ffp_second_take_a <= ffp_match(ffp_on,{1'b0,second_palette_addr[8:2]},ffp_draw_addr,ffp_draw_halves);
            ffp_obj_take_a <= ffp_match(ffp_on,{1'b1,ppu_obj_palette_read_addr[8:2]},ffp_draw_addr,ffp_draw_halves);
            ffp_bg_take_b <= ffp_bg_take_a;
            ffp_second_take_b <= ffp_second_take_a;
            ffp_obj_take_b <= ffp_obj_take_a;
        end
    end
    wire [31:0] pal_ppu_word=ffp_word(ffp_bg_take_b,ffp_draw_value,pal_ppu_rdata);
    wire [31:0] pal_obj_ppu_word=ffp_word(ffp_obj_take_b,ffp_draw_value,pal_obj_ppu_rdata);
    wire [31:0] second_palette_ppu_word=ffp_word(ffp_second_take_b,ffp_draw_value,second_palette_word);
    assign ppu_second_palette_rdata=second_palette_half[1] ? second_palette_ppu_word[31:16] : second_palette_ppu_word[15:0];
`ifdef GBK_SIM
    // The tracked word's known bytes equal the palette RAM's.
    always @(posedge clk) if (reset === 1'b0 && ffp_valid === 1'b1)
        for (integer b = 0; b < 4; b = b + 1)
            if (ffp_known[b] && palette_storage.mem[ffp_addr][b*8+:8] !== ffp_value[b*8+:8])
                $fatal(1, "fast-forward palette shadow byte %0d of word %0d is %h, palette RAM %h",
                    b, ffp_addr, ffp_value[b*8+:8], palette_storage.mem[ffp_addr][b*8+:8]);
`endif
`else
    assign debug_irq_vector_write_data = 32'b0;
    assign ppu_backdrop_color = pal[0][15:0];
    assign ff_palette_live = 42'd0;
    assign debug_irq_vector_write_status = 16'b0;
    assign debug_probe_iwram_index = 13'b0;
    assign debug_probe_iwram_rdata = 32'b0;
`endif
    always_ff @(posedge clk) begin
        if (reset) begin
            dma_vram_wait <= 2'b00;
`ifdef GBK_POCKET
            dma_local_read_wait <= 2'b00;
`endif
        end else begin
            // VRAM registers both its address and output. A single wait
            // bit acknowledges the preceding address's output. Restart the
            // two-clock delay for every read, including consecutive words.
            if (!RENDER_SCHEDULER || !dma_req || dma_write || dma_addr[31:24] != 8'h06)
                dma_vram_wait <= 2'b00;
            else
                dma_vram_wait <= {dma_vram_wait[0],1'b1};
`ifdef GBK_POCKET
            // Each DMA read needs a fresh address/output-register delay.
            // Shifting a zero through the old delay lets its high bit survive
            // the one-cycle write phase and acknowledge the next read early.
            if (!dma_req || !dma_read_registered_ram)
                dma_local_read_wait <= 2'b00;
            else
                dma_local_read_wait <= {dma_local_read_wait[0],1'b1};
`endif
        end
    end
`ifdef GBK_POCKET
`ifdef GBK_DMA_WORD_REUSE
    // DMA still performs every logical read and receives its normal guest
    // timing charge. Reuse only the physical, registered local-RAM word.
    // CPU writes cannot run while DMA owns the bus; matching DMA writes
    // invalidate even for partial lanes and mirrored addresses.
    reg dma_word_valid;
    reg [15:0] dma_word_tag;
    reg [31:0] dma_word_data;
    wire dma_word_eligible = dma_addr[31:24]==8'h03 ||
        (RENDER_SCHEDULER && dma_addr[31:24]==8'h06);
    wire [15:0] dma_word_address = dma_addr[31:24]==8'h03 ?
        {3'b000,dma_addr[14:2]} : {1'b1,dma_addr[16],dma_addr[15] && !dma_addr[16],dma_addr[14:2]};
    wire dma_word_hit = !reset && dma_active && dma_word_valid &&
        dma_req && !dma_write && dma_word_eligible && dma_word_address==dma_word_tag;
    always_ff @(posedge clk) begin
        // Quiescent state capture/restore happens after DMA releases the bus,
        // so this transient word is discarded before architectural capture.
        if(reset || !dma_active) dma_word_valid <= 1'b0;
        else if(dma_req && dma_write && dma_ready_signal && dma_word_eligible && dma_word_address==dma_word_tag)
            dma_word_valid <= 1'b0;
        else if(dma_req && !dma_write && dma_ready_signal && dma_word_eligible && !dma_word_hit) begin
            dma_word_valid <= 1'b1;
            dma_word_tag <= dma_word_address;
            // Preserve both lanes, including after an upper-halfword read.
            dma_word_data <= dma_addr[31:24]==8'h03 ? iwram_ram_rdata : render_cpu_rdata;
        end
    end
`endif
`endif
    always_comb begin
        dma_ready_signal = dma_req &&
            ((dma_addr[31:24] == 8'h02) || (dma_addr[31:24] == 8'h03) ||
             (dma_addr[31:24] == 8'h05) || (dma_addr[31:24] == 8'h06) ||
             (dma_addr[31:24] == 8'h07));
        // BIOS is read-only, but DMA writes must still finish. Aria's Soul
        // Set initializer zero-fills 0x00003200/0x00003300 with DMA3; waiting
        // for a BIOS write response here would hold the CPU indefinitely.
        // No BIOS write port is enabled by this acknowledgement.
        // The BIOS enables DMA1 for the Direct Sound FIFO during boot.  The
        // FIFO and display I/O writes complete in one accepted DMA cycle.
        // Share the BIOS/I/O decode (regions 00 and 04) to keep this path
        // small. The DMA controller separately gates ready with dma_req.
        if (dma_write && dma_addr[31:24] == 8'h00)
            dma_ready_signal = 1'b1;
        // I/O writes complete when the registered write is performed, or on
        // the first allowed clock after it landed while the budget was closed.
        if (dma_write && dma_addr[31:24] == 8'h04)
            dma_ready_signal = (io_write_now && io_write_from_dma) || dma_io_write_landed;
        // DMA cannot read BIOS or the unmapped region before EWRAM.
        // These reads still finish. Wario programs a null source while
        // installing a disabled HBlank callback during room setup.
        if (!dma_write && dma_addr[31:25] == 7'd0)
            dma_ready_signal = dma_req;
        if (!dma_write && dma_addr[31:24] >= 8'h08 && dma_addr[31:24] <= 8'h0d)
            dma_ready_signal = dma_req && cart_dma_response_valid;
        // Nothing answers a DMA write to ROM, or a DMA to the save and unused
        // regions. The transfer still finishes: waiting would hold the CPU
        // forever (mGBA suite, memory and DMA tests).
        if (dma_write ? dma_addr[31:24]==8'h01 || dma_addr[31:24]>=8'h08 : dma_addr[31:28]!=0)
            dma_ready_signal = dma_req;
        if(!dma_write && dma_addr[31:25]==7'h07) dma_ready_signal = dma_req && dma_save_valid;
        if(dma_hit_eeprom) dma_ready_signal=dma_req && eeprom_ready;
`ifdef GBK_GAMEPAK_NATIVE_BUS
        if(native_dma_access)dma_ready_signal=dma_req && cart_dma_response_valid;
`endif
        if (EXTERNAL_EWRAM && dma_addr[31:24] == 8'h02)
            dma_ready_signal = dma_req && ewram_dma_response_valid;
        if (RENDER_SCHEDULER && dma_addr[31:24] == 8'h06 && !dma_write)
            dma_ready_signal = dma_req && dma_vram_wait[1];
`ifdef GBK_POCKET
        if (dma_read_registered_ram)
            dma_ready_signal = dma_local_read_wait[1];
`ifdef GBK_DMA_WORD_REUSE
        if(dma_word_hit) dma_ready_signal = dma_req;
`endif
`endif
    end
`ifdef GBK_POCKET
    assign ppu_vram_debug0 = 16'd0;
`else
    assign ppu_vram_debug0 = vram[0][15:0];
`endif
    // Hold the physical transaction and its owner until completion. DMA can
    // preempt a CPU read, but cannot consume that read's delayed response.
    assign ewram_req = EXTERNAL_EWRAM && ewram_port_busy && !ewram_ready;
    always_ff @(posedge clk) begin
        if (reset) begin
            ewram_port_busy <= 0;
            ewram_owner_dma <= 0;
            ewram_cpu_response_valid <= 0;
            ewram_dma_response_valid <= 0;
            ewram_response_data <= 0;
            ewram_cpu_write_complete <= 0;
            ewram_addr <= 0;
            ewram_wdata <= 0;
            ewram_write <= 0;
            ewram_size <= 0;
        end else if (EXTERNAL_EWRAM) begin
            if (ewram_cpu_write_complete && !dma_active && req && write && hit_ewram)
                ewram_cpu_write_complete <= 0;
            if (dma_active || (ewram_cpu_response_valid &&
                ((req && write && hit_ewram) || read_state == 4'd4)))
                ewram_cpu_response_valid <= 0;
            if (ewram_dma_response_valid && dma_req)
                ewram_dma_response_valid <= 0;
            if (ewram_port_busy && ewram_ready) begin
                ewram_port_busy <= 0;
                ewram_response_data <= ewram_rdata;
                if (ewram_owner_dma) ewram_dma_response_valid <= 1;
                else if (ewram_write) ewram_cpu_write_complete <= 1;
                else if (!dma_active && !ewram_cpu_fast_ready) ewram_cpu_response_valid <= 1;
            end else if (!ewram_port_busy && !ewram_cpu_response_valid &&
                         !ewram_dma_response_valid && !ewram_ready) begin
                if (dma_active && dma_req && dma_addr[31:24] == 8'h02) begin
                    ewram_port_busy <= 1;
                    ewram_owner_dma <= 1;
                    ewram_addr <= dma_addr;
                    ewram_wdata <= dma_wdata;
                    ewram_write <= dma_write;
                    ewram_size <= dma_size;
                end else if (!dma_active && req && hit_ewram && read_state != 4'd3 &&
                             !ewram_cpu_write_complete) begin
                    ewram_port_busy <= 1;
                    ewram_owner_dma <= 0;
                    ewram_addr <= addr;
                    ewram_wdata <= wdata;
                    ewram_write <= write;
                    ewram_size <= size;
                end
            end
        end
    end

    gba_timers #(.CYCLE_ENABLE(1)) timers (
`ifdef GBK_SAVESTATE
        .state_hold,.state_write(state_reg_write && state_reg_addr[15:8]==3 && state_reg_addr[7:0]<9),
`ifdef GBK_STATE_SERIAL
        .state_shift(state_reg_shift[0] && state_reg_addr[15:8]==3 && state_reg_addr[7:0]<9),.state_restore(state_reg_shift[1]),
`endif
        .state_addr(state_reg_addr[3:0]),.state_wdata(state_reg_wdata),
        .state_valid(state_timer_valid),.state_rdata(state_timer_rdata),
`endif
        .clk, .reset,
        .cycle_enable(peripheral_tick),
        // A registered write selects its own request, so the live read
        // request does not reach the register write logic.
        .req(timer_write_now || (req && !write && hit_timer && !dma_active)), .write(timer_write_now),
        // Writes use the registered write; reads are sampled in read state
        // 1, when pending_addr holds the request address.
        .addr(timer_write_now ? io_write_addr : pending_addr), .wdata(io_write_data),
        .size(io_write_size), .rdata(timer_rdata), .ready(timer_ready), .irq(timer_irq),
        .overflow_pulse(timer_overflow),.irq_soon
    );

    logic [31:0] runtime_ie_if;
    logic runtime_ime;
    logic [31:0] runtime_bios_flags_seen;
    assign debug_runtime_memory = {runtime_bios_flags_seen,
        16'b0, vcount[7:0], 1'b0, dma_active, read_state, irq, runtime_ime,
        runtime_ie_if};
    // Record only flag values actually returned to the CPU, not speculative
    // RAM port values while DMA owns the port.
    always_ff @(posedge clk) begin
        if (reset) runtime_bios_flags_seen <= 0;
        else if (req && !write && ready && addr[31:24] == 8'h03 &&
                 addr[14:2] == 13'h1ffe)
            runtime_bios_flags_seen <= runtime_bios_flags_seen | rdata;
    end
    // The CPU sees an interrupt request three cycles after it is raised.
    wire irq_request;
    reg [2:0] irq_delay;
    always_ff @(posedge clk)
        if(reset || !irq_request) irq_delay<=0;
        else if(!FAST_CPU || gba_tick) irq_delay<={irq_delay[1:0],1'b1};
    assign irq=irq_request && irq_delay[2];
    gba_interrupts interrupts (
`ifdef GBK_SAVESTATE
        .state_hold,.state_write(state_reg_write && state_reg_addr[15:8]==4 && state_reg_addr[7:0]<2),
        .state_addr(state_reg_addr[0]),.state_wdata(state_reg_wdata),
        .state_valid(state_irq_valid),.state_rdata(state_irq_rdata),
`endif
        .clk, .reset,
        .req(cpu_io_write_now ? io_write_interrupt : (req && !write && hit_interrupt && !dma_active)), .write(cpu_io_write_now),
        .addr(cpu_io_write_sel ? io_write_addr : pending_addr), .wdata(io_write_data), .size(io_write_size),
        .debug_ie_if(runtime_ie_if), .debug_ime(runtime_ime),
        .vblank_irq, .hblank_irq, .vcount_irq, .timer_irq, .dma_irq(dma_completion_irq),
        .keypad_irq,.serial_irq,.gamepak_irq(cartridge_irq && rtc_present),.stop_wake,
        .rdata(interrupt_rdata), .ready(interrupt_ready), .irq(irq_request), .halt_wake(halt_wake)
    );

    gba_dma dma (
`ifdef GBK_SAVESTATE
        .state_request(state_dma_request),.state_hold,
        .state_write(state_reg_write && state_reg_addr[15:8]==2 && state_reg_addr[7:0]<34),
        .state_addr(state_reg_addr[5:0]),.state_wdata(state_reg_wdata),.state_quiescent(state_dma_quiescent),
`ifdef GBK_STATE_SERIAL
        .state_shift(state_reg_shift[0] && state_reg_addr[15:8]==2 && state_reg_addr[7:0]<34),.state_restore(state_reg_shift[1]),
`endif
        .state_valid(state_dma_valid),.state_rdata(state_dma_rdata),
`endif
        .cpu_lock((cpu_bus_lock===1'b1) || guest_stopped || io_write_pending || cpu_io_write_request),
        .fifo_request(guest_stopped ? 2'b0 : audio_fifo_request),
        .vblank_trigger(vblank_trigger),
        .hblank_trigger((NATIVE_TIMING ? display_hblank_edge : display_dot == 11'd674) && vcount < 160),
        .clk, .reset,
        .cfg_req(cpu_io_write_now ? io_write_dma : (req && !write && hit_dma)), .cfg_write(io_write_dma),
        .cfg_addr(cpu_io_write_sel ? io_write_addr : pending_addr),
        .cfg_wdata(io_write_data), .cfg_size(io_write_size), .cfg_rdata(dma_cfg_rdata), .cfg_ready(dma_cfg_ready),
        .active(dma_active), .dma_req(dma_engine_req), .dma_write, .dma_size, .dma_addr,
        // A ready peripheral cannot acknowledge a cycle suppressed by the
        // native timing budget. Otherwise DMA skips writes while req is low.
        .dma_wdata, .dma_rdata(dma_mem_rdata), .dma_ready(dma_ready_signal && dma_req),
        .completion_irq(dma_completion_irq),
        .debug_source(debug_dma_source), .debug_destination(debug_dma_destination),
        .debug_status(dma_controller_status)
    );
`ifdef GBK_SAVESTATE
    wire state_timer_valid,state_irq_valid,state_dma_valid,state_apu_valid,state_serial_valid;
    wire [31:0] state_timer_rdata,state_irq_rdata,state_dma_rdata,state_apu_rdata,state_serial_rdata;
    always @*begin
        state_reg_valid=0;state_reg_rdata=0;
        case(state_reg_addr[15:8])
            2:if(state_reg_addr[7:0]<34)begin state_reg_valid=state_dma_valid;state_reg_rdata=state_dma_rdata;end
            3:if(state_reg_addr[7:0]<9)begin state_reg_valid=state_timer_valid;state_reg_rdata=state_timer_rdata;end
            4:if(state_reg_addr[7:0]<2)begin state_reg_valid=state_irq_valid;state_reg_rdata=state_irq_rdata;end
            5:if(state_frozen && state_reg_addr[7:0]>=1 && state_reg_addr[7:0]<=3)begin
                state_reg_valid=!reset;
                case(state_reg_addr[1:0])
                    1:state_reg_rdata={16'd0,keycnt};
                    2:state_reg_rdata={21'd0,keypad_and_matched,keypad_previous};
                    3:state_reg_rdata={16'd0,timing_waitcnt};
                endcase
            end
            6:begin
                // Valid once the registered page selection has the shared
                // I/O word on this address.
                state_reg_valid=!reset && state_ppu_access && state_ppu_read_q && state_ppu_settled==state_reg_addr[7:0];
                case(state_reg_addr[7:0])
                    1:state_reg_rdata={8'd0,vcount,dispstat_control};
                    // Write-only registers, from the same copy.
                    19,21:state_reg_rdata=display_copy_word;
                    22:state_reg_rdata={4'd0,vcount,display_phase,display_dot};
                    23:state_reg_rdata={28'd0,vcount_match_previous,vcount_irq,hblank_irq,vblank_irq};
                    24:state_reg_rdata={4'd0,ppu_bg2x};
                    25:state_reg_rdata={4'd0,ppu_bg2y};
                    default:state_reg_rdata=shared_io_word;
                endcase
            end
            7:if(state_reg_addr[7:0]<64)begin state_reg_valid=state_apu_valid;state_reg_rdata=state_apu_rdata;end
            8:if(state_reg_addr[7:0]<10)begin state_reg_valid=state_serial_valid;state_reg_rdata=state_serial_rdata;end
            9:if(state_reg_addr[7:0]==0)begin state_reg_valid=state_flash_valid;state_reg_rdata=state_flash_rdata;end
                else if(state_reg_addr[7:0]>=16 && state_reg_addr[7:0]<20)begin state_reg_valid=state_eeprom_valid;state_reg_rdata=state_eeprom_rdata;end
            10:if(state_reg_addr[7:0]<4)begin state_reg_valid=state_rtc_valid;state_reg_rdata=state_rtc_rdata;end
            default:begin end
        endcase
    end
`endif

    logic [31:0] dma_full_word;
    always_comb begin
        dma_full_word = 32'b0;
        if ((dma_addr[31:24] >= 8'h08 && dma_addr[31:24] <= 8'h0d)
`ifdef GBK_GAMEPAK_NATIVE_BUS
            || native_dma_access
`endif
            )
            dma_full_word = cart_response_data;
        if (dma_addr[31:24] == 8'h02)
            dma_full_word = EXTERNAL_EWRAM ? ewram_response_data : ewram[dma_addr[17:2]];
        else if (dma_addr[31:24] == 8'h03) begin
`ifdef GBK_POCKET
            dma_full_word = iwram_ram_rdata;
`else
            dma_full_word = iwram[dma_addr[14:2]];
`endif
        end
        else if (dma_addr[31:24] == 8'h05) begin
`ifdef GBK_POCKET
            dma_full_word = pal_ram_rdata;
`else
            dma_full_word = pal[dma_addr[9:2]];
`endif
        end
        else if (dma_addr[31:24] == 8'h06) begin
`ifdef GBK_POCKET
            dma_full_word = render_cpu_rdata;
`else
            dma_full_word = vram[dma_addr[16:2]];
`endif
        end
        else if (dma_addr[31:24] == 8'h07 && dma_addr[9:2] < OAM_WORDS)
            dma_full_word = BLOCK_OAM ? oam_cpu_rdata : oam[dma_addr[9:2]];
    end

    // BIOS and unused addresses do not answer DMA reads (channel 0 cannot
    // reach ROM or the save chip either: its address has no such bit). The DMA then
    // stores the value it read last, a halfword filling both halves.
    reg [31:0] dma_last_read;
    wire dma_read_open=dma_addr[31:25]==0 || dma_addr[31:28]!=0;
    always_ff @(posedge clk)
        if(reset) dma_last_read<=0;
        else if(dma_req && !dma_write && dma_ready_signal && !dma_read_open)
            dma_last_read<=dma_size==2'b01 ? {2{dma_mem_rdata[15:0]}} : dma_mem_rdata;
    always_comb begin
        dma_mem_rdata = dma_size == 2'b01 ?
            (dma_addr[1] ? {16'b0,dma_full_word[31:16]} : {16'b0,dma_full_word[15:0]}) : dma_full_word;
        if(dma_read_open) dma_mem_rdata = dma_size==2'b01 ? {16'd0,dma_last_read[15:0]} : dma_last_read;
        if(dma_addr[31:25]==7'h07) dma_mem_rdata=dma_size==2'b01 ? {16'd0,{2{dma_save_data}}} : {4{dma_save_data}};
        if(dma_hit_eeprom) dma_mem_rdata={31'd0,eeprom_bit};
`ifdef GBK_POCKET
`ifdef GBK_DMA_WORD_REUSE
        if(dma_word_hit) dma_mem_rdata = dma_size==2'b01 ?
            (dma_addr[1] ? {16'd0,dma_word_data[31:16]} : {16'd0,dma_word_data[15:0]}) : dma_word_data;
`endif
`endif
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            read_state <= 3'd0;
            pending_addr <= 0;
            response_rdata <= 0;
            ppu_vram_rdata_legacy <= 0;
            ppu_palette_rdata <= 0;
        end else if (dma_active) begin
            // DMA owns the shared RAM port while active.  Abandon any CPU
            // read in flight; req remains asserted and will retry after DMA.
            // In particular, never publish a stale IWRAM word sampled from
            // the DMA address as the CPU's completed read.
            read_state <= 3'd0;
            if (dma_req && dma_write && dma_ready_signal) begin
                if (dma_addr[31:24] == 8'h02 && !EXTERNAL_EWRAM) begin
                    if (dma_size == 2'b01) begin
                        if (dma_addr[1]) ewram[dma_addr[17:2]][31:16] <= dma_wdata[15:0];
                        else ewram[dma_addr[17:2]][15:0] <= dma_wdata[15:0];
                    end else ewram[dma_addr[17:2]] <= dma_wdata;
                end else if (dma_addr[31:24] == 8'h03) begin
`ifndef GBK_POCKET
                    if (dma_size == 2'b01) begin
                        if (dma_addr[1]) iwram[dma_addr[14:2]][31:16] <= dma_wdata[15:0];
                        else iwram[dma_addr[14:2]][15:0] <= dma_wdata[15:0];
                    end else iwram[dma_addr[14:2]] <= dma_wdata;
`endif
                end else if (dma_addr[31:24] == 8'h05) begin
`ifndef GBK_POCKET
                    if (dma_size == 2'b01) begin
                        if (dma_addr[1]) pal[dma_addr[9:2]][31:16] <= dma_wdata[15:0];
                        else pal[dma_addr[9:2]][15:0] <= dma_wdata[15:0];
                    end else pal[dma_addr[9:2]] <= dma_wdata;
`endif
                end else if (dma_addr[31:24] == 8'h06) begin
`ifndef GBK_POCKET
                    if (dma_size == 2'b01) begin
                        if (dma_addr[1]) vram[dma_addr[16:2]][31:16] <= dma_wdata[15:0];
                        else vram[dma_addr[16:2]][15:0] <= dma_wdata[15:0];
                    end else vram[dma_addr[16:2]] <= dma_wdata;
`endif
                end else if (!BLOCK_OAM && dma_addr[31:24] == 8'h07 && dma_addr[9:2] < OAM_WORDS) begin
                    if (dma_size == 2'b01) begin
                        if (dma_addr[1]) oam[dma_addr[9:2]][31:16] <= dma_wdata[15:0];
                        else oam[dma_addr[9:2]][15:0] <= dma_wdata[15:0];
                    end else oam[dma_addr[9:2]] <= dma_wdata;
                end
            end
        end else if(read_state==4'd14)begin
            response_rdata<=gpio_rdata;read_state<=3;
        end else if (read_state == 4'd13) begin
            if(eeprom_ready) read_state<=0;
        end else if (read_state == 4'd15) begin
            // Wave RAM and the display copy are synchronous RAMs addressed from pending_addr:
            // give it this clock, then capture in state 1.
            read_state <= 3'd1;
        end else if (read_state == 3'd1 && pending_addr[31:24]==8'h04 && (io_synced===1'b0 || timer_write_now)) begin
            // Read a register at the CPU's exact time, not ahead of it.
        end else if (read_state == 3'd1) begin
            if (pending_addr[31:24] == 8'h00)       response_rdata <= bios_rdata;
            else if (pending_addr[31:24] == 8'h02)  response_rdata <= ewram[pending_addr[17:2]];
            else if (pending_addr[31:24] == 8'h03) begin
`ifdef GBK_POCKET
                response_rdata <= iwram_ram_rdata;
`else
                response_rdata <= iwram[pending_addr[14:2]];
`endif
            end
`ifdef GBK_SAVESTATE
            else if (pending_addr[31:24] == 8'h04) response_rdata <= shared_io_word;
`else
            else if (pending_addr[31:24] == 8'h04) response_rdata <= io_word(pending_addr);
`endif
            else if (pending_addr[31:24] == 8'h05) begin
`ifdef GBK_POCKET
                response_rdata <= pal_ram_rdata;
`else
                response_rdata <= pal[pending_addr[9:2]];
`endif
            end
            else if (pending_addr[31:24] == 8'h06) begin
`ifdef GBK_POCKET
                response_rdata <= render_cpu_rdata;
`else
                response_rdata <= vram[pending_addr[16:2]];
`endif
            end
            else if (pending_addr[31:24] == 8'h07)
                response_rdata <= (pending_addr[9:2] < OAM_WORDS)
                    ? oam[pending_addr[9:2]] : 32'b0;
            else response_rdata <= 32'h0;
            read_state <= 3'd3;
        end else if (read_state == 4'd12) begin
            if (flash_ready) begin response_rdata <= flash_rdata; read_state <= 3'd3; end
        end else if (read_state == 3'd2) begin
            if (cart_cpu_fast_ready || cart_cpu_response_valid) begin
                response_rdata <= cart_cpu_fast_ready ? cart_cpu_fast_data : cart_response_data;
                read_state <= EARLY_CART_RESPONSE ? 4'd0 : 4'd3;
            end
        end else if (read_state == 3'd4) begin
            if (ewram_cpu_fast_ready || ewram_cpu_response_valid) begin
                response_rdata <= ewram_cpu_fast_ready ? ewram_cpu_fast_data : ewram_response_data;
                read_state <= EARLY_EWRAM_RESPONSE ? 4'd0 : 4'd3;
            end
        end else if (read_state == 3'd5) begin
            read_state <= 3'd6;
        end else if (read_state == 3'd6) begin
`ifdef GBK_POCKET
            if (pending_addr[31:24] == 8'h00)
                response_rdata <= bios_rdata;
            else if (pending_addr[31:24] == 8'h03)
                response_rdata <= iwram_ram_rdata;
            else if (BLOCK_OAM && pending_addr[31:24] == 8'h07)
                response_rdata <= oam_cpu_rdata;
            else
                response_rdata <= render_cpu_rdata;
            // The request edge clocks the address; state 5 provides the
            // registered output clock. Intel-model tests include DMA steals
            // at every phase: a steal cancels this read and retries from 0.
            read_state <= 3'd3;
`else
            read_state <= 3'd3;
`endif
        end else if (read_state == 4'd9) begin
`ifdef GBK_POCKET
            if (pending_addr[31:24] == 8'h03 ||
                pending_addr[31:24] == 8'h00)
                read_state <= 4'd10;
            else read_state <= 3'd3;
`else
            response_rdata <= bios_rdata;
            read_state <= 3'd3;
`endif
        end else if (read_state == 4'd10) begin
            read_state <= 4'd11;
        end else if (read_state == 4'd11) begin
`ifdef GBK_POCKET
            response_rdata <= (pending_addr[31:24] == 8'h00)
                ? bios_rdata : iwram_ram_rdata;
`endif
            read_state <= 3'd3;
        end else if (read_state == 4'd7) begin
`ifdef GBK_POCKET
            read_state <= 4'd8;
`else
            read_state <= 3'd3;
`endif
        end else if (read_state == 4'd8) begin
`ifdef GBK_POCKET
            response_rdata <= pal_ram_rdata;
`endif
            read_state <= 4'd3;
        end else if (read_state == 3'd3) begin
            read_state <= 3'd0;
        end else if (req && write) begin
            if (hit_ewram && !EXTERNAL_EWRAM) ewram[addr[17:2]] <= merge_store(ewram[addr[17:2]], wdata, size, addr[1:0]);
            else if (hit_iwram) begin
`ifndef GBK_POCKET
                iwram[addr[14:2]] <= merge_store(iwram[addr[14:2]], wdata, size, addr[1:0]);
`endif
            end
`ifndef GBK_POCKET
            else if (hit_pal)   pal[addr[9:2]] <= merge_store(pal[addr[9:2]], wdata, size, addr[1:0]);
`endif
            else if (hit_vram) begin
`ifndef GBK_POCKET
                vram[addr[16:2]] <= merge_store(vram[addr[16:2]], wdata, size, addr[1:0]);
`endif
            end
            else if (!BLOCK_OAM && hit_oam && addr[9:2] < OAM_WORDS)
                oam[addr[9:2]] <= merge_store(oam[addr[9:2]], wdata, size, addr[1:0]);
        end else if (req
`ifdef GBK_GAMEPAK_NATIVE_BUS
            && !native_cpu_access
`endif
            ) begin
            pending_addr <= addr;
            if(hit_gpio)read_state<=4'd14;
            else if (hit_eeprom) read_state <= 4'd13;
            else if (hit_cart) begin if(!rom_line_hit) read_state <= 3'd2; end
            else if (hit_flash) read_state <= 4'd12;
            else if (hit_ewram && EXTERNAL_EWRAM) read_state <= 3'd4;
            // The request edge clocks the BIOS address and its output has no
            // register, so the word is ready for state 1.
            else if (hit_bios) read_state <= 3'd1;
            else if (RENDER_SCHEDULER && hit_vram) read_state <= 3'd5;
`ifdef GBK_POCKET
            else if (hit_iwram) begin
                // A cache hit completes on this edge. Stay idle so block
                // transfers may present a different address immediately.
                if(!iwram_cache_hit) read_state<=3'd5;
            end
            else if (BLOCK_OAM && hit_oam) read_state <= 3'd5;
            else if (hit_pal) read_state <= 4'd7;
`endif
            else if (hit_io && (addr[15:4] == 12'h009 || addr[15:7]==0)) read_state <= 4'd15;
            else read_state <= 3'd1;
        end

        // The display engine gets a second, synchronous read port into the
        // same VRAM used by the CPU.  This avoids a second 240x160 framebuffer
        // copy in the Pocket FPGA fabric.
`ifndef GBK_POCKET
        if (!RENDER_SCHEDULER && ppu_vram_read_addr[15:1] < VRAM_WORDS)
            ppu_vram_rdata_legacy <= ppu_vram_read_addr[0]
                ? vram[ppu_vram_read_addr[15:1]][31:16]
                : vram[ppu_vram_read_addr[15:1]][15:0];
`endif
`ifndef GBK_POCKET
        if (ppu_palette_read_addr[8:1] < 256)
            ppu_palette_rdata <= ppu_palette_read_addr[0]
                ? pal[ppu_palette_read_addr[8:1]][31:16]
                : pal[ppu_palette_read_addr[8:1]][15:0];
`else
        ppu_palette_rdata <= pal_bg_half_select
            ? pal_ppu_word[31:16] : pal_ppu_word[15:0];
`endif
    end

`ifndef GBK_POCKET
    // Legacy asynchronous PPU taps are retained for the unit-test/reference
    // path only.  The Pocket path must not elaborate these reads: Quartus can
    // otherwise preserve the old array fanout even when the scheduler drives
    // the outputs.
    generate if (!RENDER_SCHEDULER) begin : legacy_ppu_array_reads
    always_comb begin
        legacy_bg_map_rdata = 16'd0;
        legacy_bg_tile_rdata = 16'd0;
        legacy_bg1_map_rdata = 16'd0;
        legacy_bg1_tile_rdata = 16'd0;
        legacy_bg2_map_rdata = 16'd0;
        legacy_bg2_tile_rdata = 16'd0;
        legacy_bg3_map_rdata = 16'd0;
        legacy_bg3_tile_rdata = 16'd0;
        legacy_obj_tile_rdata = 16'd0;
        if (ppu_bg_map_read_addr[15:1] < VRAM_WORDS)
            legacy_bg_map_rdata = ppu_bg_map_read_addr[0]
                ? vram[ppu_bg_map_read_addr[15:1]][31:16]
                : vram[ppu_bg_map_read_addr[15:1]][15:0];
        if (ppu_bg_tile_read_addr[15:1] < VRAM_WORDS)
            legacy_bg_tile_rdata = ppu_bg_tile_read_addr[0]
                ? vram[ppu_bg_tile_read_addr[15:1]][31:16]
                : vram[ppu_bg_tile_read_addr[15:1]][15:0];
        if (ppu_bg1_map_read_addr[15:1] < VRAM_WORDS)
            legacy_bg1_map_rdata = ppu_bg1_map_read_addr[0]
                ? vram[ppu_bg1_map_read_addr[15:1]][31:16]
                : vram[ppu_bg1_map_read_addr[15:1]][15:0];
        if (ppu_bg1_tile_read_addr[15:1] < VRAM_WORDS)
            legacy_bg1_tile_rdata = ppu_bg1_tile_read_addr[0]
                ? vram[ppu_bg1_tile_read_addr[15:1]][31:16]
                : vram[ppu_bg1_tile_read_addr[15:1]][15:0];
        if (ppu_bg2_map_read_addr[15:1] < VRAM_WORDS)
            legacy_bg2_map_rdata = ppu_bg2_map_read_addr[0]
                ? vram[ppu_bg2_map_read_addr[15:1]][31:16]
                : vram[ppu_bg2_map_read_addr[15:1]][15:0];
        if (ppu_bg2_tile_read_addr[15:1] < VRAM_WORDS)
            legacy_bg2_tile_rdata = ppu_bg2_tile_read_addr[0]
                ? vram[ppu_bg2_tile_read_addr[15:1]][31:16]
                : vram[ppu_bg2_tile_read_addr[15:1]][15:0];
        if (ppu_bg3_map_read_addr[15:1] < VRAM_WORDS)
            legacy_bg3_map_rdata = ppu_bg3_map_read_addr[0]
                ? vram[ppu_bg3_map_read_addr[15:1]][31:16]
                : vram[ppu_bg3_map_read_addr[15:1]][15:0];
        if (ppu_bg3_tile_read_addr[15:1] < VRAM_WORDS)
            legacy_bg3_tile_rdata = ppu_bg3_tile_read_addr[0]
                ? vram[ppu_bg3_tile_read_addr[15:1]][31:16]
                : vram[ppu_bg3_tile_read_addr[15:1]][15:0];
        if (ppu_obj_tile_read_addr[16:1] < VRAM_WORDS)
            legacy_obj_tile_rdata = ppu_obj_tile_read_addr[0]
                ? vram[ppu_obj_tile_read_addr[16:1]][31:16]
                : vram[ppu_obj_tile_read_addr[16:1]][15:0];
    end
    end endgenerate
`endif

    always_comb begin
        ppu_bg_palette_rdata = 16'd0;
        ppu_obj_palette_rdata = 16'd0;
        ppu_oam_data_flat = 8192'd0;
`ifdef GBK_POCKET
        ppu_bg_palette_rdata = pal_bg_half_select
            ? pal_ppu_word[31:16] : pal_ppu_word[15:0];
        ppu_obj_palette_rdata = pal_obj_half_pipeline[1]
            ? pal_obj_ppu_word[31:16] : pal_obj_ppu_word[15:0];
`else
        if (ppu_bg_palette_read_addr[8:1] < 256)
            ppu_bg_palette_rdata = ppu_bg_palette_read_addr[0]
                ? pal[ppu_bg_palette_read_addr[8:1]][31:16]
                : pal[ppu_bg_palette_read_addr[8:1]][15:0];
        if (ppu_obj_palette_read_addr[8:1] < 256)
            ppu_obj_palette_rdata = ppu_obj_palette_read_addr[0]
                ? pal[ppu_obj_palette_read_addr[8:1]][31:16]
                : pal[ppu_obj_palette_read_addr[8:1]][15:0];
`endif
        for (integer oi = 0; oi < (BLOCK_OAM ? 0 : OAM_WORDS/2); oi = oi + 1) begin
            ppu_oam_data_flat[(oi*48) +: 16] = oam[oi*2][15:0];
            ppu_oam_data_flat[(oi*48) + 16 +: 16] = oam[oi*2][31:16];
            ppu_oam_data_flat[(oi*48) + 32 +: 16] = oam[oi*2+1][15:0];
            // Keep existing packed attributes first; matrix coefficients
            // are the fourth OAM halfwords, four entries per affine matrix.
            ppu_oam_data_flat[6144+oi*16+:16] = oam[oi*2+1][31:16];
        end
    end

`ifndef GBK_POCKET
    assign ppu_second_palette_rdata=ppu_second_palette_read_addr[1] ?
        pal[ppu_second_palette_read_addr[8:2]][31:16] : pal[ppu_second_palette_read_addr[8:2]][15:0];
`endif
    assign render_addr_flat[0*17 +: 17] = {1'b0, ppu_bg_map_read_addr};
    assign render_addr_flat[1*17 +: 17] = {1'b0, ppu_bg_tile_read_addr};
    assign render_addr_flat[2*17 +: 17] = {1'b0, ppu_bg1_map_read_addr};
    assign render_addr_flat[3*17 +: 17] = {1'b0, ppu_bg1_tile_read_addr};
    assign render_addr_flat[4*17 +: 17] = {1'b0, ppu_bg2_map_read_addr};
    assign render_addr_flat[5*17 +: 17] = {1'b0, ppu_bg2_tile_read_addr};
    assign render_addr_flat[6*17 +: 17] = {1'b0, ppu_bg3_map_read_addr};
    assign render_addr_flat[7*17 +: 17] = {1'b0, ppu_bg3_tile_read_addr};
    assign render_addr_flat[8*17 +: 17] = ppu_obj_tile_read_addr;
    assign render_addr_flat[9*17 +: 17] = {1'b0, ppu_vram_read_addr};
    // Mode 1: affine map/tile pairs at 0/4 and 5/9; BG0 at 1/2,
    // BG1 at 3/6, OBJ at 7. The scheduler restores the logical port tags.
    // The legacy mode-2 path retains its map at 0 and dependent tile at 5.
    wire [169:0] legacy_scheduled_addr_flat;
    assign scheduled_addr_flat = mode2_row_affine ? {render_addr_flat[7*17+:17],render_addr_flat[6*17+:17],render_addr_flat[8*17+:17],render_addr_flat[7*17+:17],render_addr_flat[5*17+:17],render_addr_flat[7*17+:17],render_addr_flat[4*17+:17],render_addr_flat[6*17+:17],render_addr_flat[4*17+:17],render_addr_flat[6*17+:17]} : legacy_scheduled_addr_flat;
    wire mode1_affine = ppu_dispcnt[2:0]==1;
    assign legacy_scheduled_addr_flat[0*17 +: 17] = (mode1_affine || ppu_dispcnt[2:0] == 3'd2)
        ? render_addr_flat[6*17 +: 17] : render_addr_flat[0*17 +: 17];
    // With native OAM rows, windows already come from the row RAM. Reuse
    // their spare slot and the redundant tile probe for a second affine
    // map/tile pair, leaving the legacy window-fetch path available.
    wire mode2_row_affine = BLOCK_OAM && NATIVE_TIMING && ppu_dispcnt[2:0]==2;
    assign legacy_scheduled_addr_flat[1*17 +: 17] = mode1_affine ? render_addr_flat[0*17+:17] : mode2_row_affine ? render_addr_flat[7*17+:17] :
        ppu_dispcnt[2:0] == 2 ? ppu_obj_window_extra_read_addr[0+:17] : render_addr_flat[1*17 +: 17];
    assign legacy_scheduled_addr_flat[2*17 +: 17] = mode1_affine ? render_addr_flat[1*17+:17] : ppu_dispcnt[2:0] == 3'd2
        ? render_addr_flat[9*17 +: 17] : render_addr_flat[2*17 +: 17];
    assign legacy_scheduled_addr_flat[3*17 +: 17] = mode1_affine ? render_addr_flat[2*17+:17] : ppu_dispcnt[2:0] == 3'd2
        ? ppu_obj_window_extra_read_addr[0+:17] : render_addr_flat[3*17 +: 17];
    assign legacy_scheduled_addr_flat[4*17 +: 17] = mode1_affine ? render_addr_flat[7*17+:17] : mode2_row_affine ? render_addr_flat[6*17+:17] : (ppu_dispcnt[2:0] == 3'd2)
        ? render_addr_flat[7*17 +: 17] : render_addr_flat[4*17 +: 17];
    // Native mode 2 uses map/tile pairs 0/5 and 4/1 (next round),
    // since OAM-row windows do not need the legacy per-pixel mask slots.
    // Legacy mode 2 keeps its independent earlier tile probe at slot 4.
    assign legacy_scheduled_addr_flat[5*17 +: 17] = mode1_affine ? render_addr_flat[6*17+:17] : (ppu_dispcnt[2:0] == 3'd2)
        ? render_addr_flat[7*17 +: 17] : render_addr_flat[5*17 +: 17];
    // Bitmap modes (including the BIOS boot logo) use the framebuffer read
    // port rather than a tile-layer read. Keep it on the same single-port
    // VRAM scheduler as the BG reads.
    assign legacy_scheduled_addr_flat[6*17 +: 17] = mode1_affine ? render_addr_flat[3*17+:17] : render_addr_flat[9*17 +: 17];
    assign legacy_scheduled_addr_flat[7*17 +: 17] = render_addr_flat[8*17 +: 17];
    assign legacy_scheduled_addr_flat[8*17 +: 17] = mode1_affine ? render_addr_flat[9*17+:17] : render_addr_flat[6*17 +: 17];
    assign legacy_scheduled_addr_flat[9*17 +: 17] = render_addr_flat[7*17 +: 17];

    generate
        if (RENDER_SCHEDULER) begin : scheduled_render_reads
            gba_vram_render_scheduler #(.PORTS(10), .WINDOW_SLOT_ALIASES(1'b1)) scheduler (
                .mode2_window_reads(ppu_dispcnt[2:0] == 3'd2),
                .mode1_affine_reads(ppu_dispcnt[2:0] == 3'd1),
                .mode2_affine_reads(mode2_row_affine),
                .cpu_clk(clk), .reset,
                .cpu_write(render_cpu_write), .cpu_addr(render_cpu_addr),
                .cpu_wdata(render_cpu_wdata), .cpu_byteena(render_cpu_byteena), .render_clk,
                .render_addr_flat(scheduled_addr_flat), .render_data_flat(scheduled_data_flat), .cpu_rdata(render_cpu_rdata),
                .obj_word_data(ppu_obj_tile_word),
                .obj_word_addr(ppu_obj_tile_word_addr),.obj_word_valid(ppu_obj_tile_word_valid)
            );
            assign ppu_bg_map_rdata = scheduled_data_flat[0*16 +: 16];
            assign ppu_bg_tile_rdata = scheduled_data_flat[1*16 +: 16];
            assign ppu_bg1_map_rdata = scheduled_data_flat[2*16 +: 16];
            assign ppu_bg1_tile_rdata = scheduled_data_flat[3*16 +: 16];
            assign ppu_bg2_map_rdata = scheduled_data_flat[4*16 +: 16];
            assign ppu_bg2_tile_rdata = mode2_row_affine ? scheduled_data_flat[3*16+:16] : scheduled_data_flat[5*16 +: 16];
            assign ppu_bg3_map_rdata = ppu_dispcnt[2:0]==1 ? scheduled_data_flat[4*16+:16] : ppu_dispcnt[2:0]==2 ? scheduled_data_flat[0*16 +: 16] : scheduled_data_flat[8*16 +: 16];
            assign ppu_bg3_tile_rdata = ppu_dispcnt[2:0]==2 ? scheduled_data_flat[5*16 +: 16] : scheduled_data_flat[9*16 +: 16];
            assign debug_bg3_tile_raw = scheduled_data_flat[4*16 +: 16];
            assign ppu_obj_tile_rdata = scheduled_data_flat[7*16 +: 16];
            assign ppu_vram_rdata = scheduled_data_flat[6*16 +: 16];
            assign ppu_obj_window_extra_read_data = scheduled_data_flat[1*16+:48];
        end else begin : legacy_render_reads
            assign ppu_bg_map_rdata = legacy_bg_map_rdata;
            assign ppu_bg_tile_rdata = legacy_bg_tile_rdata;
            assign ppu_bg1_map_rdata = legacy_bg1_map_rdata;
            assign ppu_bg1_tile_rdata = legacy_bg1_tile_rdata;
            assign ppu_bg2_map_rdata = legacy_bg2_map_rdata;
            assign ppu_bg2_tile_rdata = legacy_bg2_tile_rdata;
            assign ppu_bg3_map_rdata = legacy_bg3_map_rdata;
            assign ppu_bg3_tile_rdata = legacy_bg3_tile_rdata;
            assign debug_bg3_tile_raw = legacy_bg3_tile_rdata;
            assign ppu_obj_tile_rdata = legacy_obj_tile_rdata;
            assign ppu_obj_tile_word = 32'd0;
            assign ppu_obj_tile_word_addr = 16'd0;
            assign ppu_obj_tile_word_valid = 1'b0;
`ifdef GBK_POCKET
            assign ppu_obj_window_extra_read_data = 0;
`else
            for(genvar n=0;n<3;n=n+1) begin : window_legacy
                wire [16:0] a = ppu_obj_window_extra_read_addr[n*17+:17];
                assign ppu_obj_window_extra_read_data[n*16+:16] = a[16:1]<VRAM_WORDS ?
                    (a[0] ? vram[a[16:1]][31:16] : vram[a[16:1]][15:0]) : 16'b0;
            end
`endif
            assign ppu_vram_rdata = ppu_vram_rdata_legacy;
        end
    endgenerate

endmodule

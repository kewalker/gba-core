// Minimal, bus-facing ARM7TDMI execution core.
// First milestone: ARM-state data processing, branches, BX, and word loads.
// Candidate register-read sharing. Compile-time aliases preserve the exact
// disabled-feature checkpoint, while the candidate uses four shared read ports
// for mutually exclusive ARM/Thumb/transfer phases. No execution cycle is added.
`ifdef GBK_SAVESTATE
`define GBK_RF_RAW_RM shared_raw_rm
`define GBK_RF_RAW_RN shared_raw_rn
`define GBK_RF_RAW_RS shared_raw_rs
`define GBK_RF_RAW_RD shared_raw_rd
`define GBK_RF_THUMB_RS arm_rn_value
`define GBK_RF_THUMB_RD arm_rm_value
`define GBK_RF_THUMB_RO shared_raw_rs
`define GBK_RF_THUMB_IMM arm_rm_value
`define GBK_RF_THUMB_HRD arm_rm_value
`define GBK_RF_THUMB_HRS arm_rn_value
`define GBK_RF_BLOCK shared_raw_rd
`define GBK_RF_STORE shared_raw_rd
`define GBK_RF_POSTBASE shared_raw_rn
`else
`define GBK_RF_RAW_RM r[instr[3:0]]
`define GBK_RF_RAW_RN r[instr[19:16]]
`define GBK_RF_RAW_RS r[instr[11:8]]
`define GBK_RF_RAW_RD r[instr[15:12]]
`define GBK_RF_THUMB_RS r[thumb_instr[5:3]]
`define GBK_RF_THUMB_RD r[thumb_instr[2:0]]
`define GBK_RF_THUMB_RO r[thumb_instr[8:6]]
`define GBK_RF_THUMB_IMM r[thumb_instr[10:8]]
`define GBK_RF_THUMB_HRD r[thumb_rd_idx]
`define GBK_RF_THUMB_HRS r[thumb_rs_idx]
`define GBK_RF_BLOCK r[block_reg_index]
`define GBK_RF_STORE r[load_rd]
`define GBK_RF_POSTBASE r[data_base_reg]
`endif
module arm7tdmi_core #(
    parameter logic [31:0] RESET_PC = 32'h00000000,
    parameter bit TIMED_EXECUTION=0,
    // 1: instruction fetches capture bus_fetch_rdata, the memory word before
    // the bus's data-read adjustments (open bus, BIOS protection), which
    // apply to data reads only. 0: fetches use bus_rdata (standalone use).
    parameter bit FETCH_DATA_PORT=0
) (
    input  logic        clk,
    input  logic        reset,
    input wire halt,
`ifdef GBK_SAVESTATE
    // Experimental state port, execution-clock domain. Hold the request until
    // serialization/restore is complete. Reads/writes are valid only after ack.
    input wire state_request,state_write,
`ifdef GBK_STATE_SERIAL
    input wire state_shift,state_restore,
`endif
    input wire [5:0] state_addr,
    input wire [31:0] state_wdata,
    output wire state_quiescent,state_valid,
    output reg [31:0] state_rdata,
`endif
    input wire execution_enable,
`ifdef GBK_CPU_OVERLAP
    output wire [31:0] research_fetch_pc,
`endif
    output wire timing_code,timing_thumb,timing_exec,timing_irq,
    output reg [3:0] timing_internal_cycles,
    // An access the cycle scheduler must not charge (prefetch shadow read).
    output wire timing_hidden,
    output reg timing_refill,
    output logic        bus_valid,
    output logic        bus_write,
    output wire         bus_lock,
    output logic [1:0]  bus_size,
    output logic [31:0] bus_addr,
    output logic [31:0] bus_wdata,
    input  logic [31:0] bus_rdata,
    input  wire  [31:0] bus_fetch_rdata,
    input  logic        bus_ready,
    input  logic        irq,
    // The 8 bytes of ROM kept beside the CPU, and whether the instruction this
    // clock's fetch asks for is among them. Meaningful only for a fetch.
    input wire [31:3]   line_tag,
    output wire         fetch_line_match,
    output logic [31:0] debug_pc,
    output logic [31:0] debug_r0,
    output logic [31:0] debug_cpsr,
    output logic [31:0] debug_instr,
    output logic [31:0] debug_r1,
    output logic [31:0] debug_r2,
    output logic [31:0] debug_r12,
    output logic [159:0] debug_bios_sound_state,
    output logic [191:0] debug_execution_state,
    output logic [31:0] debug_irq_counts,
    output logic [351:0] debug_restart_context,
    output logic debug_restart_valid,
    output logic [31:0] debug_add_input,
    output logic [31:0] debug_add_instr,
    output logic [31:0] debug_add_result,
    output logic        debug_add_event,
    output logic [31:0] debug_data_instr,
    output logic [31:0] debug_first_irq_entry_lr,
    output logic [31:0] debug_first_irq_return_lr,
    output logic [31:0] debug_first_irq_push_lr_addr,
    output logic [31:0] debug_first_irq_push_lr_data,
    output logic [31:0] debug_second_irq_push_lr_addr,
    output logic [31:0] debug_second_irq_push_lr_data,
    output logic [31:0] debug_first_irq_pop_lr_addr,
    output logic [31:0] debug_first_irq_pop_lr_data,
    output logic [31:0] debug_first_irq_vector_lr,
    output logic [31:0] debug_first_irq_prologue_lr,
    output logic [15:0] debug_first_irq_stack_passes,
    output logic [31:0] debug_first_irq_progress,
    output logic [31:0] debug_first_irq_last_pc,
    output logic [31:0] debug_first_irq_134_instr,
    output logic [15:0] debug_first_irq_load_state,
    output logic [31:0] debug_first_irq_load_data,
    output logic [15:0] debug_first_irq_load_target,
    output logic [31:0] debug_bad_source_pc,
    output logic [31:0] debug_bad_source_instr,
    output logic [31:0] debug_bad_target_pc,
    output logic [31:0] debug_bad_source_lr,
    output logic [15:0] debug_bad_source_cpsr,
    output logic [31:0] debug_irq_callback_read_pc,
    output logic [31:0] debug_irq_callback_read_data,
    output logic [31:0] debug_irq_bx_target,
    output logic [31:0] debug_irq_first_ewram_pc,
    output logic [31:0] debug_irq_ewram_source_pc,
    output logic [31:0] debug_irq_ewram_source_instr,
    output logic [15:0] debug_irq_pending_bits
);
    // The memory bus returns the containing aligned word. ARM7 single-word
    // LDR rotates it by the byte offset; LDM and instruction fetch do not.
    // Emerald's BlendPalette deliberately loads words at palette+2.
    logic [31:0] load_word_data;
    // Loads complete one clock after the response (the ARM7 internal cycle
    // of every load): the response and its byte offset are registered, and
    // alignment, sign extension and the register write happen from them.
    reg load_finish,load_swap_q;
    reg beat_valid,beat_user,block_finish;
    reg [31:0] beat_data;
    reg [3:0] beat_index;
    reg [31:0] load_q;
    reg [1:0] load_lo_q;
    // Captured on the response; register writes use only the registered
    // copy, so no path runs from the bus response into a write.
    wire [31:0] load_capture_data=swap_active && swap_write_phase ? swap_result : bus_rdata;
    wire [31:0] fetch_rdata_bus=FETCH_DATA_PORT ? bus_fetch_rdata : bus_rdata;
    // Prefetch shadow. The ARM7TDMI has already fetched the next two
    // instructions when a store executes, so a store over either of them
    // takes effect only on a later fetch; the Classic NES Series games check
    // this. This core fetches on demand, so a single-register store whose
    // word address may hit that window (low 8 bits of the two words, set at
    // execute) first reads the old word, without a cycle charge, and the next
    // fetch of exactly that word returns it. The shadow ends on any other
    // fetch, except the window's earlier word.
    wire smc_read;
    reg smc_valid=0,smc_done=0,smc_prev_ok=0;
    reg [7:0] smc_w1=0,smc_w2=0;
    reg [29:0] smc_addr=0;
    reg [31:0] smc_data=0;
    wire smc_hit;
    wire [31:0] fetch_rdata=smc_hit ? smc_data : fetch_rdata_bus;
    wire [31:0] load_bus_data=load_q;
    wire [1:0] load_lo=load_lo_q;
    // The aligned halfword containing the address.
    wire [15:0] load_half_word=load_lo[1] ? load_bus_data[31:16] : load_bus_data[15:0];
    always_comb begin
        case(load_lo)
            2'd0: load_word_data=load_bus_data;
            2'd1: load_word_data={load_bus_data[7:0],load_bus_data[31:8]};
            2'd2: load_word_data={load_bus_data[15:0],load_bus_data[31:16]};
            2'd3: load_word_data={load_bus_data[23:0],load_bus_data[31:24]};
        endcase
    end

    // r[15] is the PC. R0-R14 of every mode live in the physical register
    // file below; r[0..14] is unused storage kept only as a name.
    logic [31:0] r[0:15];
    logic [31:0] cpsr;
    wire [31:0] rf_sp_value,rf_lr_value;
    // One shared destination mux for ordinary register writes, plus the
    // second write needed by long multiply and transfer writeback. PC writes
    // stay at their original statement positions to retain branch precedence.
    reg main_write_enable,aux_write_enable;
    reg [3:0] main_write_index,aux_write_index;
    reg [31:0] main_write_data,aux_write_data;
    // CPU rewrite milestone 1: physical register file. 30 registers in
    // LUT-RAM addressed by (mode, register): 0-7 R0-R7, 8-12 R8-R12
    // user/system, 13-17 R8-R12 FIQ, 18/19 SP/LR user/system, 20/21 FIQ,
    // 22/23 IRQ, 24/25 SVC, 26/27 ABT, 28/29 UND. A mode change only moves
    // the mapping; nothing is copied between banks. Each read port has its
    // own copy of the main-port and aux-port banks; a live-value table says
    // which bank last wrote a register, and an unwritten register reads 0.
    function automatic [4:0] physical_index(input [4:0] mode,input [3:0] register_number);
        begin
            if(register_number<8) physical_index={1'b0,register_number};
            else if(register_number<13) physical_index=mode==5'h11 ? 5'd5+register_number : {1'b0,register_number};
            else case(mode)
                5'h11: physical_index=register_number==13 ? 5'd20 : 5'd21;
                5'h12: physical_index=register_number==13 ? 5'd22 : 5'd23;
                5'h13: physical_index=register_number==13 ? 5'd24 : 5'd25;
                5'h17: physical_index=register_number==13 ? 5'd26 : 5'd27;
                5'h1b: physical_index=register_number==13 ? 5'd28 : 5'd29;
                default: physical_index=register_number==13 ? 5'd18 : 5'd19;
            endcase
        end
    endfunction
    // The bank code changes on the same edges as CPSR's mode bits, so the
    // register file's addresses come from registers, not a CPSR decode:
    // 0 User/System (and invalid modes), 1 FIQ, 2 IRQ, 3 SVC, 4 ABT, 5 UND.
    function automatic [2:0] bank_code(input [4:0] mode);
        case(mode)
            5'h11:bank_code=3'd1; 5'h12:bank_code=3'd2; 5'h13:bank_code=3'd3;
            5'h17:bank_code=3'd4; 5'h1b:bank_code=3'd5; default:bank_code=3'd0;
        endcase
    endfunction
    function automatic [4:0] physical_from_code(input [2:0] code,input [3:0] register_number);
        begin
            if(register_number<8) physical_from_code={1'b0,register_number};
            else if(register_number<13) physical_from_code=code==3'd1 ? 5'd5+register_number : {1'b0,register_number};
            else physical_from_code=(code==3'd0 ? 5'd18 : code==3'd1 ? 5'd20 : code==3'd2 ? 5'd22 :
                code==3'd3 ? 5'd24 : code==3'd4 ? 5'd26 : 5'd28)+(register_number==14 ? 5'd1 : 5'd0);
        end
    endfunction
    reg [2:0] rf_bank,rf_bank_next;
    // Registers derived from the bank code load from rf_bank, a clock behind
    // a change; bank_stale marks that clock (decode and fetch-ahead wait).
    reg [2:0] rf_bank_d=0;
    always @(posedge clk) rf_bank_d<=rf_bank;
    wire bank_stale=rf_bank!=rf_bank_d;
    reg [4:0] main_write_physical,aux_write_physical;
    task automatic write_main(input [3:0] index,input [31:0] value);
        begin
            if(index==15)r[15]<=value;
            else begin main_write_enable=1;main_write_index=index;main_write_physical=physical_from_code(rf_bank,index);main_write_data=value;end
        end
    endtask
    task automatic write_aux(input [3:0] index,input [31:0] value);
        begin
            if(index==15)r[15]<=value;
            else begin aux_write_enable=1;aux_write_index=index;aux_write_physical=physical_from_code(rf_bank,index);aux_write_data=value;end
        end
    endtask
    // Writes to a register of another mode (exception links, user-bank
    // transfers, LDM^ writeback, state restore).
    task automatic write_main_physical(input [4:0] physical,input [31:0] value);
        begin main_write_enable=1;main_write_index=4'hf;main_write_physical=physical;main_write_data=value; end
    endtask
    task automatic write_aux_physical(input [4:0] physical,input [31:0] value);
        begin aux_write_enable=1;aux_write_index=4'hf;aux_write_physical=physical;aux_write_data=value; end
    endtask
    reg [29:0] rf_written,rf_aux_newest,written_next,newest_next;
    (* ramstyle="MLAB, no_rw_check" *) reg [31:0] rf_main_rn[0:31],rf_aux_rn[0:31],rf_main_rs[0:31],rf_aux_rs[0:31];
    (* ramstyle="MLAB, no_rw_check" *) reg [31:0] rf_main_rd[0:31],rf_aux_rd[0:31],rf_main_rm[0:31],rf_aux_rm[0:31];
    (* ramstyle="MLAB, no_rw_check" *) reg [31:0] rf_main_sp[0:31],rf_aux_sp[0:31],rf_main_lr[0:31],rf_aux_lr[0:31];
    // Current-mode view of R0-R14 for the debug outputs and test benches.
    // Only diagnostic and simulation builds read it: Quartus infers RAM
    // before removing unused outputs, so fifteen extra read addresses would
    // turn the Rd copy into flip-flops even when nothing consumes them.
`ifdef GBK_DIAGNOSTIC
`define GBK_RF_VIEW
`endif
`ifdef GBK_SIM
`define GBK_RF_VIEW
`endif
    wire [31:0] rf_view[0:15];
    genvar view_index;
    generate for(view_index=0;view_index<15;view_index=view_index+1)begin: logical_view
`ifdef GBK_RF_VIEW
        wire [4:0] physical=physical_from_code(rf_bank,4'(view_index));
        assign rf_view[view_index]=wb_aux_en && wb_aux_phys==physical ? wb_aux_data :
            wb_main_en && wb_main_phys==physical ? wb_main_data :
            rf_read(physical,rf_written,rf_aux_newest,rf_main_rd[physical],rf_aux_rd[physical]);
`else
        assign rf_view[view_index]=32'd0;
`endif
    end endgenerate
`undef GBK_RF_VIEW
    assign rf_view[15]=r[15];
    logic        thumb;
    logic        data_cycle;
    logic        exec_pending;
    logic [31:0] instr_reg;
    logic [31:0] debug_instr_reg;
    logic [3:0]  load_rd;
    logic [31:0] instr, op2, alu_result;
    // Immediate MSR has no register-shift operand. Keep its bank-selection
    // control independent of the general shifter's register-data path.
    wire [31:0] msr_literal={24'd0,instr[7:0]};
    wire [4:0] msr_rotate={instr[11:8],1'b0};
    wire [31:0] msr_immediate=(msr_literal>>msr_rotate) |
        (msr_literal<<(6'd32-{1'b0,msr_rotate}));
    logic [15:0] thumb_instr;
    logic [5:0]  rotate_amount;
    logic [7:0]  arm_register_shift,arm_register_shift_now,shift_amount_q;
    logic [31:0] arm_shift_value;
    logic [3:0]  rd;
    logic        data_load;
    logic        data_byte;
    logic        data_half;
    logic        data_signed;
    logic        data_thumb;
    logic        data_pre;
    logic        data_writeback;
    logic [3:0]  data_base_reg;
    logic        block_cycle;
    logic        block_load;
    logic        block_writeback;
    logic        block_thumb;
    logic block_user_transfer,block_restore_psr;
    logic [3:0] block_first_reg;
    logic [15:0] block_remaining;
    logic [4:0]  block_count;
    logic [3:0]  block_reg_index;
    logic [31:0] block_addr;
    logic [31:0] block_base;
    logic [31:0] block_final_base;
    logic [3:0]  block_base_reg;
    logic [31:0] user_sp_bank, user_lr_bank;
    logic [31:0] irq_sp_bank, irq_lr_bank, irq_spsr;
    logic first_irq_entry_seen, first_irq_return_seen;
    logic first_irq_vector_seen, first_irq_prologue_seen;
    logic first_irq_push_seen, first_irq_pop_seen;
    logic second_irq_push_seen;
    logic last_exec_seen, bad_jump_seen;
    logic first_irq_ewram_seen;
    logic [31:0] last_exec_pc, last_exec_instr, last_exec_lr, last_exec_cpsr;
    logic restart_cart_seen;
    logic [31:0] restart_read_addr, restart_read_data;
    // The event mailbox freezes this tuple on the valid rising edge. Avoid a
    // duplicate 352-bit bank here; the last execution tuple remains stable
    // through the first fetch at PC zero, including an immediately ready bus.
    assign debug_restart_context = {restart_read_data,restart_read_addr,last_exec_lr,
        rf_sp_value,rf_view[3],debug_execution_state[31:0],debug_execution_state[63:32],
        debug_execution_state[95:64],last_exec_cpsr,last_exec_instr,last_exec_pc};
    logic [31:0] svc_sp_bank, svc_lr_bank, svc_spsr;
    logic [31:0] und_sp_bank,und_lr_bank,und_spsr;
    logic [31:0] fiq_sp_bank,fiq_lr_bank,fiq_spsr,abt_sp_bank,abt_lr_bank,abt_spsr;
`ifdef GBK_SAVESTATE
    // R8..R12 already hold the active bank. Only the opposite bank needs
    // storage; a mode transition swaps the window with these five words.
    logic [31:0] inactive_high_bank[0:4];
    reg [3:0] shared_rn_index,shared_rm_index,shared_rs_index,shared_rd_index;
    reg [31:0] shared_raw_rn,shared_raw_rm,shared_raw_rs,shared_raw_rd;
    reg [11:0] fetched_read_indices;
    // Capture Rm on the existing fetch edge, splitting register selection
    // from the execute-stage shifter and address/writeback adder.
    reg [31:0] fetched_rm_value;
    reg fetched_rm_pc;
    // Rn and Rs are read in the decode stage too, so execute starts from
    // registered operands (no register-file read before the ALU).
    reg [31:0] fetched_rn_value,fetched_rs_value;
    // Set by decode when the instruction executing beside it is predicted to
    // write this operand (main write, logical index): execute then takes the
    // write-back value if that write happened. Both inputs are registers.
    // Write-back registers (see the register file section).
    reg wb_main_en,wb_aux_en;
    reg [4:0] wb_main_phys,wb_aux_phys;
    reg [3:0] wb_main_idx;
    reg [31:0] wb_main_data,wb_aux_data;
    reg hz_rm,hz_rn,hz_rs;
    reg e_shift_redo_q; // execute redo clock for a dependent shifted operand
    // Second operand shifted in decode (immediate-amount shifts, ARM rotated
    // immediates, Thumb format 1): value plus carry-out. Where the result
    // depends on C at execute, a flag says so: e_shift_cflag (carry-out is
    // C: LSL #0, unrotated immediate) and e_shift_rrx (bit 31 is C).
    reg [31:0] e_shift_value;
    reg e_shift_carry,e_shift_cflag,e_shift_rrx;
    // Register-specified shifts (two clocks): shifted in the first clock.
    reg [32:0] rshift_q;
    reg [3:0] e_dest_q;
    reg e_may_write_q;
    wire [31:0] e_rm_value=hz_rm && wb_main_en ? wb_main_data : fetched_rm_value;
    wire [31:0] e_rn_value=hz_rn && wb_main_en ? wb_main_data : fetched_rn_value;
    wire [31:0] e_rs_value=hz_rs && wb_main_en ? wb_main_data : fetched_rs_value;
    // The executing instruction's Thumb halfword, selected in decode.
    reg [15:0] thumb_instr_q;
    // Decode on the existing fetch-completion edge, alongside instr_reg.
    // This removes PC halfword selection and Thumb opcode classification
    // from the register-read -> shifter -> ALU execution path. No new cycle.
    function automatic [11:0] decode_read_indices(input [31:0] word_value,input thumb_value,halfword);
        reg [15:0] t;
        reg [3:0] rn_value,rm_value,rs_value;
        begin
            t=halfword ? word_value[31:16] : word_value[15:0];
            rn_value=thumb_value ? {(t[15:10]==6'b010001 && t[6]),t[5:3]} : word_value[19:16];
            rm_value=thumb_value ? {(t[15:10]==6'b010001 && t[7]),t[2:0]} : word_value[3:0];
            if(thumb_value && (t[15:13]==3'b001 || t[15:12]==4'b1100))rm_value={1'b0,t[10:8]};
            // SP-relative STR keeps its source in bits 10:8 (store data).
            if(thumb_value && t[15:12]==4'b1001)rm_value={1'b0,t[10:8]};
            rs_value=thumb_value ? {1'b0,t[8:6]} : word_value[11:8];
            // ARM single and halfword transfers use no Rs: read Rd there
            // (store data, decoded with the other operands).
            if(!thumb_value && (word_value[27:26]==2'b01 || (word_value[27:25]==3'b000 &&
               (word_value[7:4]==4'b1011 || word_value[7:4]==4'b1101 || word_value[7:4]==4'b1111))))
                rs_value=word_value[15:12];
            decode_read_indices={rn_value,rm_value,rs_value};
        end
    endfunction
    function automatic [3:0] decode_rm_index(input [31:0] word_value,input thumb_value,halfword);
        reg [11:0] indices;
        begin
            indices=decode_read_indices(word_value,thumb_value,halfword);
            decode_rm_index=indices[7:4];
        end
    endfunction
    // ARM data-processing immediate shifts and register-offset transfers
    // are mutually exclusive; use one immediate barrel shifter for both.
    logic [32:0] arm_immediate_result;
`ifdef GBK_SHARED_ARM_SHIFT
    // ARM barrel shifter as one rotate and a mask: right shifts and rotates
    // rotate right by n, left shifts by 32-n; the vacated bits are then
    // filled (zeros or sign) by a mask from the amount. The carry-out is a
    // bit of the rotated word. Equivalent to shift_arm, with fewer levels.
    function automatic [32:0] shift_arm(input [31:0] value,input [7:0] amount,
        input [1:0] kind,input bit register_count,input carry_in);
        reg left,rrx,big,zero;
        reg [4:0] n,r;
        reg [31:0] rot,keep,fill,result;
        reg [63:0] rot64;
        reg carry_out;
        begin
            left=kind==0;
            zero=amount==0;
            // Immediate LSR/ASR #0 mean 32; register counts of 32+ saturate.
            big=kind!=3 && (register_count ? amount>=32 : (zero && (kind==1 || kind==2)));
            rrx=!register_count && zero && kind==3;
            n=amount[4:0];
            r=left ? 5'd0-n : n;
            // One barrel: the low word of the doubled value shifted right.
            rot64={value,value} >> r;
            rot=rot64[31:0];
            // keep: result bits that come from the rotate (not vacated).
            keep=left ? (32'hffffffff << n) : (32'hffffffff >> n);
            fill=kind==2 ? {32{value[31]}} : 32'd0;
            if(kind==3)result=rot;
            else result=(rot & keep) | (fill & ~keep);
            carry_out=left ? rot[0] : rot[31];
            if(rrx)begin
                result={carry_in,value[31:1]};carry_out=value[0];
            end else if(zero && (register_count || left))begin
                result=value;carry_out=carry_in;
            end else if(kind==3 && n==0)begin
                // ROR by a nonzero multiple of 32.
                result=value;carry_out=value[31];
            end else if(big)begin
                result=kind==2 ? {32{value[31]}} : 32'd0;
                carry_out=kind==2 || (kind==1 && (amount<=32 || !register_count)) ? value[31] :
                    left && amount==32 && value[0];
            end
            shift_arm={carry_out,result};
        end
    endfunction
`else
    function automatic [32:0] shift_immediate(input [31:0] value,input [4:0] amount,input [1:0] kind,input carry_in);
        reg [31:0] shifted;
        reg carry_out;
        begin
            carry_out=carry_in;
            case(kind)
                0:begin shifted=value<<amount;if(amount!=0)carry_out=value[32-amount];end
                1:begin shifted=amount==0 ? 32'd0 : value>>amount;carry_out=amount==0 ? value[31] : value[amount-1];end
                2:begin shifted=$signed(value) >>> (amount==0 ? 5'd31 : amount);carry_out=amount==0 ? value[31] : value[amount-1];end
                default:begin
                    shifted=amount==0 ? {carry_in,value[31:1]} : rotate_right(value,amount);
                    carry_out=amount==0 ? value[0] : value[amount-1];
                end
            endcase
            shift_immediate={carry_out,shifted};
        end
    endfunction
`endif
    function automatic [31:0] read_rm_with_pc(input [31:0] pc_value);
        read_rm_with_pc=fetched_rm_pc ? pc_value : e_rm_value;
    endfunction
    wire [2:0] inactive_read_index=state_quiescent && state_addr>=35 && state_addr<45 ?
        (state_addr<40 ? 3'(state_addr-35) : 3'(state_addr-40)) : 3'(block_reg_index-8);
    wire [31:0] inactive_read_value=inactive_high_bank[inactive_read_index];
    wire [31:0] user_high_bank[0:4],fiq_high_bank[0:4];
    genvar high_alias;
    generate for(high_alias=0;high_alias<5;high_alias=high_alias+1)begin: inactive_high_alias
        assign user_high_bank[high_alias]=inactive_high_bank[high_alias];
        assign fiq_high_bank[high_alias]=inactive_high_bank[high_alias];
    end endgenerate
`else
    logic [31:0] user_high_bank[0:4],fiq_high_bank[0:4];
`endif
`ifdef GBK_CPU_OVERLAP
`ifndef GBK_SAVESTATE
    // The overlap path also serves the production no-save-state recipe. Keep
    // only its three transient fetch captures when the shared save-state
    // register-read implementation is not compiled.
    reg [11:0] fetched_read_indices;
    reg [31:0] fetched_rm_value;
    reg fetched_rm_pc;
    function automatic [11:0] decode_read_indices(input [31:0] word_value,input thumb_value,halfword);
        reg [15:0] t;
        reg [3:0] rn_value,rm_value,rs_value;
        begin
            t=halfword ? word_value[31:16] : word_value[15:0];
            rn_value=thumb_value ? {(t[15:10]==6'b010001 && t[6]),t[5:3]} : word_value[19:16];
            rm_value=thumb_value ? {(t[15:10]==6'b010001 && t[7]),t[2:0]} : word_value[3:0];
            if(thumb_value && (t[15:13]==3'b001 || t[15:12]==4'b1100))rm_value={1'b0,t[10:8]};
            // SP-relative STR keeps its source in bits 10:8 (store data).
            if(thumb_value && t[15:12]==4'b1001)rm_value={1'b0,t[10:8]};
            rs_value=thumb_value ? {1'b0,t[8:6]} : word_value[11:8];
            // ARM single and halfword transfers use no Rs: read Rd there
            // (store data, decoded with the other operands).
            if(!thumb_value && (word_value[27:26]==2'b01 || (word_value[27:25]==3'b000 &&
               (word_value[7:4]==4'b1011 || word_value[7:4]==4'b1101 || word_value[7:4]==4'b1111))))
                rs_value=word_value[15:12];
            decode_read_indices={rn_value,rm_value,rs_value};
        end
    endfunction
    function automatic [3:0] decode_rm_index(input [31:0] word_value,input thumb_value,halfword);
        reg [11:0] indices;
        begin
            indices=decode_read_indices(word_value,thumb_value,halfword);
            decode_rm_index=indices[7:4];
        end
    endfunction
`endif
`endif
    reg high_switch_enable,high_switch_fiq,bank_save_enable,bank_restore_enable,bank_restore_lr;
    reg [4:0] high_new_mode,bank_restore_mode;
    reg [31:0] bank_save_sp,bank_save_lr,bank_same_sp,bank_same_lr;
    reg high_shadow_enable,high_shadow_fiq;
    reg [2:0] high_shadow_index;
    reg [31:0] high_shadow_data;
    // The register file follows CPSR, so bank switches need no copying.
    task automatic switch_high_regs(input [4:0] new_mode);
        begin end
    endtask
    task automatic save_bank(input [31:0] sp_value,lr_value);
        begin end
    endtask
    task automatic restore_bank(input [4:0] mode,input [31:0] same_sp,same_lr,input restore_lr);
        begin end
    endtask
    task automatic write_high_shadow(input fiq_bank,input [2:0] index,input [31:0] value);
        write_aux_physical(fiq_bank ? 5'd13+5'(index) : 5'd8+5'(index),value);
    endtask
    // Execution reads the current mode's SPSR by CPSR mode only; Memories
    // capture selects its SPSR words in state_rdata (a shared mux put the
    // state machine ahead of exception return and its register writes).
    // An ARM7TDMI status register has only the four flags and the control
    // byte. Bits 27:8 are not implemented: they are never stored, so they
    // read as zero, and a Memory that holds some has them dropped.
    localparam [31:0] PSR_BITS=32'hf00000ff;
    wire [31:0] current_spsr=PSR_BITS & (cpsr[4:0]==5'h12 ? irq_spsr : cpsr[4:0]==5'h13 ? svc_spsr :
        cpsr[4:0]==5'h1b ? und_spsr : cpsr[4:0]==5'h11 ? fiq_spsr : cpsr[4:0]==5'h17 ? abt_spsr : cpsr);
    wire [31:0] spsr_mask={{8{instr[19]}},{8{instr[18]}},{8{instr[17]}},{8{instr[16]}}};
    wire [31:0] updated_spsr=(current_spsr & ~spsr_mask) |
        ((instr[25] ? msr_immediate : `GBK_RF_RAW_RM) & spsr_mask & PSR_BITS);
    task automatic return_exception(input [31:0] target,saved_sp,saved_lr);
        begin
            save_bank(saved_sp,saved_lr);
            restore_bank(current_spsr[4:0],saved_sp,saved_lr,1'b1);
            switch_high_regs(current_spsr[4:0]);
            cpsr<=current_spsr;rf_bank_next=bank_code(current_spsr[4:0]);thumb<=current_spsr[5];
            r[15]<=current_spsr[5] ? {target[31:1],1'b0} : {target[31:2],2'b0};
            if(cpsr[4:0]==5'h12)begin
                if(debug_irq_counts[15:0]!=16'hffff)debug_irq_counts[15:0]<=debug_irq_counts[15:0]+1'b1;
                if(!first_irq_return_seen)begin first_irq_return_seen<=1;debug_first_irq_return_lr<=rf_lr_value;end
            end
        end
    endtask
    wire privileged_bank=cpsr[4:0]!=5'h10 && cpsr[4:0]!=5'h1f;
    task automatic write_user_register(input [3:0] index,input [31:0] value);
        begin
            // User/System bank, whatever the current mode.
            write_main_physical(physical_from_code(3'd0,index),value);
        end
    endtask
    wire arm_undefined=(instr[27:25]==3'b011 && instr[4]) ||
        instr[27:25]==3'b110 || (instr[27:24]==4'b1110) ||
        (instr[27:25]==0 && instr[7] && instr[4] && instr[6] && !instr[20]);
    wire thumb_undefined=thumb_instr[15:8]==8'hde || thumb_instr[15:8]==8'hbe ||
        thumb_instr[15:11]==5'b11101 ||
        (thumb_instr[15:12]==4'hb && thumb_instr[11:8]!=0 && thumb_instr[11:9]!=2 && thumb_instr[11:9]!=6);
    task automatic take_undefined;
        begin
            und_spsr<=cpsr;
            save_bank(rf_sp_value,rf_lr_value);
            restore_bank(5'h1b,rf_sp_value,rf_lr_value,1'b0);
            switch_high_regs(5'h1b); write_main_physical(5'd29,r[15]+(thumb ? 2 : 4));
            r[15]<=4;cpsr[4:0]<=5'h1b;rf_bank_next=3'd5;cpsr[5]<=0;cpsr[7]<=1;thumb<=0;
            exec_pending<=0;data_cycle<=0;block_cycle<=0;
        end
    endtask
    // A fetch can already be in flight when an interrupt source becomes
    // visible.  Remember that fact so IRQ entry never reinterprets the old
    // instruction response as the word at vector 00000018.
    logic        irq_pending;
    logic        instr_fetch_pending;
    logic        alu_carry, alu_overflow, shift_carry;
    logic [32:0] add_ext;
`ifdef GBK_SHARED_ARM_ADD
    logic [32:0] arm_sum;
    logic arm_subtract,arm_reverse,arm_carry_in,arm_halfword_offset;
    logic [31:0] arm_add_operand;
`endif
    logic [31:0] thumb_alu_result;
    logic [31:0] thumb_shift_result;
    logic        thumb_alu_carry;
    logic        thumb_alu_overflow;
    logic [3:0]  thumb_rd_idx, thumb_rs_idx;
    logic [31:0] thumb_high_rd_value, thumb_high_rs_value;
    logic [31:0] multiply_result;
    logic [63:0] long_multiply_result;
`ifdef GBK_SAVESTATE
    logic long_multiply_zero;
`endif
    logic [31:0] multiply_a,multiply_b;
    logic signed [32:0] multiply_a_extended,multiply_b_extended;
    logic signed [65:0] multiply_product;
    // Multiplies take two physical clocks: the first registers the DSP
    // product, the second accumulates, sets flags and writes back from it.
    // The instruction stays pending (one scheduler charge, timing_exec in the
    // first clock only), so fetch and IRQ entry wait for the second clock.
    logic signed [65:0] multiply_product_q;
    // Multiply-accumulate operand (Rd port), registered with the product in
    // the first of the two multiply clocks; nothing writes in between.
    logic [31:0] multiply_acc_q;
    logic [31:0] thumb_product_q;
    reg exec_second;
    wire execute_two_clock;
    reg [2:0] multiply_cycles_thumb_q,multiply_cycles_long_q,multiply_cycles_short_q;
    (* keep = "true" *) logic [32:0] multiply_low_sum;
    (* keep = "true" *) logic [31:0] multiply_high_sum0,multiply_high_sum1;
    logic [15:0] thumb_block_list;
    logic [31:0] data_offset;
    logic [31:0] arm_rn_value, arm_rm_value;
    // Freeze a single-transfer address at issue. Recomputing its shifter
    // and ALU while waiting for memory creates an ALU -> cache-hit -> CPU
    // write-enable path and needlessly couples memory timing to execution.
    logic [31:0] transfer_addr,transfer_writeback;
    logic swap_active,swap_write_phase;
    logic [31:0] swap_store,swap_result;
    assign bus_lock=swap_active;
    // Unconnected halt inputs in standalone CPU fixtures retain legacy use.
    wire halted=halt===1'b1;
`ifdef GBK_SAVESTATE
    wire state_hold=state_request===1'b1;
    // Stop only NEW fetches/IRQ entry. A fetch already pending must retain
    // valid until completion; data, block and both locked SWP phases drain.
    wire state_drained=!reset && state_hold && !data_cycle && !load_finish && !block_finish && !beat_valid &&
        !block_cycle && !exec_pending && !decode_pending && !instr_fetch_pending && !swap_active;
    // A pending write-back needs no drain: state access starts a clock after
    // drain (state_register_access), when the last instruction's write has
    // landed, and every port reads a pending write (state restores
    // themselves pass through write-back).
    // Qualify read-port ownership once after drain, outside the execution
    // datapath. A combinational busy decode here lengthens every Rn read,
    // including the multiplier path, even during ordinary guest execution.
    reg state_register_access=0;
    always @(posedge clk)begin
        if(reset)state_register_access<=0;
        else state_register_access<=state_drained;
    end
    assign state_quiescent=state_drained && state_register_access;
    wire state_valid_now=state_quiescent && state_addr<45;
    // The read word is registered (state_rdata below); valid waits until
    // the address has been held for a clock, so it covers the registered
    // word. Writes and ring rotations use the live condition.
    reg [5:0] state_addr_q=0;
    always @(posedge clk) state_addr_q<=state_addr;
    assign state_valid=state_valid_now && state_addr==state_addr_q;
    wire fetch_enabled=(!TIMED_EXECUTION || execution_enable) && !state_hold;
`else
    wire fetch_enabled=!TIMED_EXECUTION || execution_enable;
`endif
    assign timing_code=!data_cycle && !block_cycle;
    assign timing_thumb=thumb;
    // A two-clock instruction is charged in its second clock, where the
    // multiply cycle count (operand dependent) is registered.
    assign timing_exec=exec_pending && !halted && !e_shift_redo_q && (!execute_two_clock || exec_second);
    assign timing_irq=!halted && irq_pending && !data_cycle && !block_cycle &&
        !exec_pending && !decode_pending && !load_finish && !block_finish && !instr_fetch_pending && fetch_enabled;

`ifdef GBK_SAVESTATE
    // CPU section v1: 45 little-endian words; see savestate implementation plan.
    // Transient execution state is drained, diagnostic history is not guest state.
`ifdef GBK_STATE_SERIAL
`endif
    reg [31:0] state_rdata_live;
    always @* begin
        state_rdata_live=0;
        // Borrow the ordinary Rn read selector while execution is quiescent.
        // PC is read directly because the execution port adds its pipeline bias.
        if(state_valid_now && state_addr<15)state_rdata_live=shared_raw_rd;
        else if(state_valid_now) case(state_addr)
            6'd15:state_rdata_live=r[15];
            6'd16:state_rdata_live=cpsr;
            6'd17:state_rdata_live={30'd0,irq_pending,thumb};
            // Banked SP/LR words read their physical slots (the Rd port).
            6'd18,6'd19,6'd20,6'd21,6'd23,6'd24,6'd26,6'd27,6'd29,6'd30,6'd32,6'd33:
`ifdef GBK_STATE_SERIAL
                state_rdata_live={31'd0,rf_rd_value[0]};
`else
                state_rdata_live=rf_rd_value;
`endif
            6'd22:state_rdata_live=svc_spsr; 6'd25:state_rdata_live=irq_spsr; 6'd28:state_rdata_live=und_spsr;
            6'd31:state_rdata_live=fiq_spsr; 6'd34:state_rdata_live=abt_spsr;
            // Inactive R8-R12 bank: user words in FIQ, FIQ words otherwise.
            6'd35,6'd36,6'd37,6'd38,6'd39:state_rdata_live=cpsr[4:0]==5'h11 ? rf_rd_value : 32'd0;
            6'd40,6'd41,6'd42,6'd43,6'd44:state_rdata_live=cpsr[4:0]!=5'h11 ? rf_rd_value : 32'd0;
            default:state_rdata_live=0;
        endcase
    end
`ifdef GBK_STATE_SERIAL
    // A banked SP/LR ring rotates through write-back: after a rotating
    // clock its next bit 0 is this clock's bit 1.
    wire state_ring_rotate=state_shift && state_valid_now && state_banked_word && state_addr<6'd34 &&
        !(state_restore && (rf_rd_physical==physical_from_code(rf_bank,4'd13) || rf_rd_physical==physical_from_code(rf_bank,4'd14)));
    reg [31:0] state_rdata_q=0;
    always @(posedge clk) state_rdata_q<=state_ring_rotate ? {31'd0,rf_rd_value[1]} : state_rdata_live;
`else
    reg [31:0] state_rdata_q=0;
    always @(posedge clk) state_rdata_q<=state_rdata_live;
`endif
    always @* state_rdata=state_rdata_q;
`endif

    function automatic [2:0] multiply_cycles(input [31:0] value,input signed_termination);
        if(value[31:8]==0 || (signed_termination && value[31:8]==24'hffffff)) multiply_cycles=1;
        else if(value[31:16]==0 || (signed_termination && value[31:16]==16'hffff)) multiply_cycles=2;
        else if(value[31:24]==0 || (signed_termination && value[31:24]==8'hff)) multiply_cycles=3;
        else multiply_cycles=4;
    endfunction
    // Seed carry through an appended low bit, so ADC/SBC need one carry
    // chain rather than an addition/subtraction followed by another one.
    function automatic [32:0] add_with_carry(input [31:0] a,b,input carry);
        reg [33:0] sum;
        begin
            sum={1'b0,a,1'b1}+{1'b0,b,carry};
            add_with_carry=sum[33:1];
        end
    endfunction
`ifdef GBK_SAVESTATE
    // One five-level rotate network. Two opposite variable shifts plus a
    // 32-count subtraction put Rs -> shifter -> ALU over the fitted period.
    function automatic [31:0] rotate_right(input [31:0] value,input [4:0] amount);
        rotate_right=({value,value} >> amount);
    endfunction
`endif
    // Bus cycles are charged by the shared scheduler. These are only the
    // instruction's internal cycles and pipeline refill, never FPGA steps.
    always @* begin
        timing_internal_cycles=0;timing_refill=0;
        if(exec_pending) begin
            if(thumb) begin
                if(thumb_undefined) begin timing_internal_cycles=2;timing_refill=1;end
                else if(thumb_instr[15:11]==5'b11001 ||
                   (thumb_instr[15:12]==4'hb && thumb_instr[11:9]==3'b110))
                    begin
                        timing_refill=thumb_instr[15:12]==4'hb ?
                            (thumb_instr[8] || thumb_instr[7:0]==0) : thumb_instr[7:0]==0;
                        timing_internal_cycles=timing_refill ? 3 : 1;
                    end
                else if(thumb_instr[15:12]==5 || thumb_instr[15:13]==3'b011 ||
                        thumb_instr[15:12]==8 || thumb_instr[15:12]==9 || thumb_instr[15:11]==5'b01001) begin
                    if(thumb_instr[15:12]==5 ? thumb_instr[11:9]>=3 :
                       thumb_instr[15:11]==5'b01001 || thumb_instr[11]) timing_internal_cycles=1;
                end else if(thumb_instr[15:10]==6'b010000) begin
                    if(thumb_instr[9:6]==13) timing_internal_cycles=multiply_cycles_thumb_q;
                    else if(thumb_instr[9:6]==2 || thumb_instr[9:6]==3 ||
                            thumb_instr[9:6]==4 || thumb_instr[9:6]==7) timing_internal_cycles=1;
                end else if(thumb_instr[15:10]==6'b010001) begin
                    if(thumb_instr[9:8]==3 ||
                       ((thumb_instr[9:8]==0 || thumb_instr[9:8]==2) && thumb_rd_idx==15)) begin timing_internal_cycles=2;timing_refill=1;end
                end else if(thumb_instr[15:8]==8'hdf || thumb_instr[15:11]==5'b11100 ||
                            thumb_instr[15:11]==5'b11111 ||
                            (thumb_instr[15:12]==13 && condition_pass(thumb_instr[11:8],cpsr))) begin timing_internal_cycles=2;timing_refill=1;end
            end else if(condition_pass(instr[31:28],cpsr)) begin
                if(instr[27:24]==15 || instr[27:25]==3'b101 || instr[27:4]==24'h12fff1)
                    begin timing_internal_cycles=2;timing_refill=1;end
                else if(arm_undefined) begin timing_internal_cycles=2;timing_refill=1;end
                else if((instr & 32'h0fb00ff0)==32'h01000090)
                    timing_internal_cycles=1;
                else if(instr[27:25]==3'b100)
                    begin timing_internal_cycles=instr[20] ? ((instr[15] || instr[15:0]==0) ? 3 : 1) : 0;timing_refill=instr[20] && (instr[15] || instr[15:0]==0);end
                else if(instr[27:23]==5'b00001 && instr[7:4]==9)
                    timing_internal_cycles=multiply_cycles_long_q+1+instr[21];
                else if(instr[27:22]==0 && instr[7:4]==9)
                    timing_internal_cycles=multiply_cycles_short_q+instr[21];
                else if(instr[27:26]==1 || (instr[27:25]==0 &&
                        (instr[7:4]==11 || instr[7:4]==13 || instr[7:4]==15)))
                    begin timing_internal_cycles=instr[20] ? (instr[15:12]==15 ? 3 : 1) : 0;timing_refill=instr[20] && instr[15:12]==15;end
                else if(instr[27:26]==0) begin
                    if(!instr[25] && instr[4]) timing_internal_cycles=1;
                    if(instr[15:12]==15 && (instr[24:21]<8 || instr[24:21]>11))
                        begin timing_internal_cycles=timing_internal_cycles+2;timing_refill=1;end
                end
            end
        end
    end

    function automatic [4:0] count_regs(input logic [15:0] list);
        integer i;
        begin
            count_regs = list==0 ? 5'd16 : 5'd0;
            for (i = 0; i < 16; i = i + 1)
                count_regs = count_regs + list[i];
        end
    endfunction

    function automatic [3:0] first_reg(input logic [15:0] list);
        integer i;
        begin
            first_reg = 0;
            for (i = 15; i >= 0; i = i - 1)
                if (list[i]) first_reg = i[3:0];
        end
    endfunction

    function automatic [31:0] block_start(
        input logic [31:0] base,
        input logic [15:0] list,
        input logic        pre_index,
        input logic        up
    );
        logic [6:0] bytes;
        begin
            bytes = count_regs(list) * 4;
            if (up)
                block_start = base + (pre_index ? 4 : 0);
            else
                block_start = base - (pre_index ? bytes : (bytes - 4));
        end
    endfunction

    function automatic logic condition_pass(input logic [3:0] cond, input logic [31:0] flags);
        logic n, z, c, v;
        begin
            n = flags[31]; z = flags[30]; c = flags[29]; v = flags[28];
            case (cond)
                4'h0: condition_pass = z;             // EQ
                4'h1: condition_pass = !z;            // NE
                4'h2: condition_pass = c;             // CS/HS
                4'h3: condition_pass = !c;            // CC/LO
                4'h4: condition_pass = n;             // MI
                4'h5: condition_pass = !n;            // PL
                4'h6: condition_pass = v;             // VS
                4'h7: condition_pass = !v;            // VC
                4'h8: condition_pass = c && !z;       // HI
                4'h9: condition_pass = !c || z;       // LS
                4'hA: condition_pass = n == v;         // GE
                4'hB: condition_pass = n != v;         // LT
                4'hC: condition_pass = !z && (n == v); // GT
                4'hD: condition_pass = z || (n != v);  // LE
                4'hE: condition_pass = 1'b1;           // AL
                default: condition_pass = 1'b0;
            endcase
        end
    endfunction

    assign debug_pc   = r[15];
    assign debug_r0   = rf_view[0];
    assign debug_cpsr = cpsr;
    assign debug_instr = debug_instr_reg;
    assign debug_r1 = rf_view[1];
    assign debug_r2 = rf_view[2];
    assign debug_r12 = rf_view[12];
    // A pending IRQ prevents a new fetch, but must not withdraw one already
    // waiting for memory. DMA can discard that memory-side read and require
    // a retry. Dropping valid would then leave both IRQ entry and the fetch
    // waiting forever, even after DMA releases the bus.
    // The instruction-dependent overlap condition, decoded from the fetched
    // word on the fetch edge (as the register indices are) so the overlap
    // fetch request does not wait on decode of instr_reg. Same terms as
    // arm_overlap_safe / thumb_overlap_safe.
    function automatic decode_overlap_safe(input [31:0] w,input thumb_value,halfword);
        reg [15:0] t; reg [3:0] trd,trs; reg arm_und,thumb_und,arm_safe,thumb_safe;
        begin
            t=halfword ? w[31:16] : w[15:0];
            arm_und=(w[27:25]==3'b011 && w[4]) || w[27:25]==3'b110 || w[27:24]==4'b1110 ||
                (w[27:25]==0 && w[7] && w[4] && w[6] && !w[20]);
            arm_safe=!arm_und && w[27:26]==0 && w[15:12]!=15 && (w[25] || !w[4]) &&
                ((w[24:21]<8 || w[24:21]>11) || w[20]);
            thumb_und=t[15:8]==8'hde || t[15:8]==8'hbe || t[15:11]==5'b11101 ||
                (t[15:12]==4'hb && t[11:8]!=0 && t[11:9]!=2 && t[11:9]!=6);
            trd=t[15:10]==6'b010001 ? {t[7],t[2:0]} : {1'b0,t[2:0]};
            trs=t[15:10]==6'b010001 ? {t[6],t[5:3]} : {1'b0,t[5:3]};
            thumb_safe=!thumb_und &&
                (t[15:13]==0 || t[15:13]==1 ||
                 (t[15:10]==6'b010000 && t[9:6]!=2 && t[9:6]!=3 && t[9:6]!=4 && t[9:6]!=7 && t[9:6]!=13) ||
                 (t[15:10]==6'b010001 && t[9:8]!=3 && trd!=15 && trs!=15));
            decode_overlap_safe=thumb_value ? thumb_safe : arm_safe;
        end
    endfunction
    reg fetched_overlap_safe;
    // Decode stage. A fetch response is only registered (d_word, with its
    // halfword select, overlap class and following address); the next clock
    // decodes it, reads its Rm operand and loads the execute registers
    // (instr_reg, fetched_*). The instruction word arriving from memory no
    // longer feeds decode and a register-file read in the same clock.
    reg decode_pending;
    reg [31:0] d_word,d_next,pending_fetch_pc;
    // The fetched Thumb halfword, selected on arrival; decode reads it
    // (as the low half of d_dec_word) instead of selecting by d_half.
    reg [15:0] d_hw;
    // Selected at fetch (Thumb: the halfword in the low half).
    reg [31:0] d_dec_word;
    // Its Rn/Rm/Rs indices, decoded at fetch: the decode read ports address
    // the register file from this register.
    reg [11:0] d_idx;
    // Physical Rm/Rn indices of d_idx in the current bank, registered from
    // the next indices and the next bank code (d_idx_next is the clocked
    // block's view of d_idx after this clock).
    reg [11:0] d_idx_next;
    reg [4:0] d_rm_phys=0,d_rn_phys=0;
    reg d_half,d_safe;
    // Decode advances into an empty execute stage, or alongside an
    // overlap-safe instruction, which retires in this clock with no bus cycle.
    wire d_shift_stall; // decode waits for a shifted operand (see the shift section)
    // A shifted operand that depends on the instruction retiring beside
    // decode is recomputed in an extra execute clock (e_shift_redo_q); that
    // clock does not retire, so decode and fetch-ahead wait on the register.
    wire decode_advance=!reset && !halted && decode_pending && !bank_stale && (!exec_pending || (fetched_overlap_safe && !e_shift_redo_q));
    // Immediate branches (ARM B/BL, Thumb B and Bcc) get their target in
    // decode: {branch, condition, target}. A taken one fetches the target
    // in its own execute clock instead of the clock after.
    function automatic [36:0] decode_branch(input [31:0] w,input thumb_value,halfword,input [31:0] next);
        reg [15:0] h;
        begin
            h=halfword ? w[31:16] : w[15:0];
            decode_branch=0;
            if(!thumb_value) begin
                if(w[27:25]==3'b101) decode_branch={1'b1,w[31:28],next+32'd4+{{6{w[23]}},w[23:0],2'b00}};
            end else if(h[15:12]==4'hd && h[11:9]!=3'b111)
                decode_branch={1'b1,h[11:8],next+32'd2+{{23{h[7]}},h[7:0],1'b0}};
            else if(h[15:11]==5'b11100)
                decode_branch={1'b1,4'hE,next+32'd2+{{20{h[10]}},h[10:0],1'b0}};
        end
    endfunction
    wire [36:0] d_branch=decode_branch(d_dec_word,thumb,1'b0,d_next);
    // {may_write, logical destination} of an overlap-safe instruction.
    function automatic [4:0] decode_safe_dest(input [31:0] w,input thumb_value,halfword);
        reg [15:0] h;
        begin
            h=halfword ? w[31:16] : w[15:0];
            decode_safe_dest=0;
            if(!thumb_value)
                decode_safe_dest={!(w[24:21]>=8 && w[24:21]<=11),w[15:12]};
            else if(h[15:13]==3'b000)
                decode_safe_dest={1'b1,1'b0,h[2:0]};
            else if(h[15:13]==3'b001)
                decode_safe_dest={h[12:11]!=2'b01,1'b0,h[10:8]};
            else if(h[15:10]==6'b010000)
                decode_safe_dest={!(h[9:6]==8 || h[9:6]==10 || h[9:6]==11),1'b0,h[2:0]};
            else if(h[15:10]==6'b010001)
                decode_safe_dest={h[9:8]!=2'b01,h[7],h[2:0]};
        end
    endfunction
    wire [4:0] d_safe_dest=decode_safe_dest(d_dec_word,thumb,1'b0);
    // The decoding instruction's PC and its PC operand values (as execute
    // formed them from r[15]: PC+8 / Thumb +4, or PC+12 for both Rn and Rm
    // of data processing with a register-specified shift).
    wire [31:0] d_pc=d_next-(thumb ? 32'd2 : 32'd4);
    wire [31:0] d_pc_rn=d_pc+(thumb ? 32'd4 : (d_word[27:25]==0 && d_word[4] && !d_word[7] ? 32'd12 : 32'd8));
    wire [31:0] d_pc_rm=d_pc+(thumb ? 32'd4 : (!d_word[25] && d_word[4] ? 32'd12 : 32'd8));
`ifdef GBK_SHARED_ARM_SHIFT
    // {rrx, carry-is-C, carry, value}; C itself is applied in execute.
    function automatic [34:0] decode_preshift(input [31:0] w,input thumb_value,halfword,
        input [31:0] rm_value,rn_value);
        reg [15:0] h;
        reg [32:0] s;
        reg [31:0] imm;
        begin
            h=halfword ? w[31:16] : w[15:0];
            decode_preshift=0;
            if(thumb_value)begin
                s=shift_arm(rn_value,{3'd0,h[10:6]},h[12:11],1'b0,1'b0);
                decode_preshift={1'b0,h[12:11]==2'b00 && h[10:6]==0,s};
            end else if(w[27:25]==3'b001)begin
                imm=rotate_right({24'd0,w[7:0]},{w[11:8],1'b0});
                decode_preshift={1'b0,w[11:8]==0,imm[31],imm};
            end else begin
                s=shift_arm(rm_value,{3'd0,w[11:7]},w[6:5],1'b0,1'b0);
                decode_preshift={w[6:5]==2'b11 && w[11:7]==0,w[6:5]==2'b00 && w[11:7]==0,s};
            end
        end
    endfunction
`endif
    reg e_branch;
    reg [3:0] e_branch_cond;
`ifdef GBK_CPU_OVERLAP
    // Next address to fetch after the executing instruction, registered when
    // it leaves decode: the following instruction, or an immediate branch's
    // target.
    reg [31:0] pc_seq;
    // Next address to fetch ahead: after the decoding instruction if there
    // is one, otherwise after the executing one.
    wire [31:0] overlap_pc=decode_pending ? d_next : pc_seq;
`ifdef GBK_SIM
    always @(posedge clk) if(!reset && exec_pending && !e_branch && pc_seq!==r[15]+(thumb ? 32'd2 : 32'd4))
        $fatal(1,"sequential PC %h differs from PC %h plus size",pc_seq,r[15]);
    // A taken immediate branch must land on its decode-time target.
    reg branch_check;
    reg [31:0] branch_check_pc;
    always @(posedge clk) begin
        branch_check<=!reset && !halted && exec_pending && e_branch && condition_pass(e_branch_cond,cpsr);
        branch_check_pc<=pc_seq;
        if(!reset && branch_check && r[15]!==branch_check_pc)
            $fatal(1,"branch target %h differs from decode-time target %h",r[15],branch_check_pc);
    end
`endif
    wire arm_overlap_safe=!arm_undefined && instr[27:26]==0 && rd!=15 &&
        (instr[25] || !instr[4]) &&
        ((instr[24:21]<8 || instr[24:21]>11) || instr[20]);
    wire thumb_overlap_safe=!thumb_undefined &&
        (thumb_instr[15:13]==0 || thumb_instr[15:13]==1 ||
         (thumb_instr[15:10]==6'b010000 && thumb_instr[9:6]!=2 &&
          thumb_instr[9:6]!=3 && thumb_instr[9:6]!=4 &&
          thumb_instr[9:6]!=7 && thumb_instr[9:6]!=13) ||
         (thumb_instr[15:10]==6'b010001 && thumb_instr[9:8]!=3 &&
          thumb_rd_idx!=15 && thumb_rs_idx!=15));
    // Fetch ahead while every instruction in flight (executing, decoding)
    // is overlap-safe: none of them can redirect the PC or use the bus.
    // A load's registered completion clock leaves the bus free too: fetch
    // the next instruction there unless the load writes the PC (as its
    // destination or as a written-back base).
    wire load_fetch_ahead=load_finish && !(data_load && load_rd==4'hF) &&
        !(data_writeback && data_base_reg==4'hF);
    wire branch_fetch=exec_pending && e_branch && condition_pass(e_branch_cond,cpsr);
    wire overlap_issue=TIMED_EXECUTION && !reset && !halted && !bank_stale &&
        (load_fetch_ahead || branch_fetch || ((exec_pending || decode_pending) &&
        (!exec_pending || (fetched_overlap_safe && !e_shift_redo_q)) && (!decode_pending || d_safe))) &&
        !data_cycle && !block_cycle && !swap_active && !instr_fetch_pending &&
        fetch_enabled && !irq_pending && !(irq_q && !cpsr[7]) &&
        r[15][31:24]==3 && overlap_pc[31:24]==3;
`ifdef GBK_SIM
    always @(posedge clk) if(!reset && exec_pending &&
        fetched_overlap_safe!==(thumb ? thumb_overlap_safe : arm_overlap_safe))
        $fatal(1,"fetch-time overlap decode differs from instr_reg decode");
`endif
`else
    wire overlap_issue=1'b0;
    wire [31:0] overlap_pc=r[15];
`endif
    // A fetch waiting for memory keeps its own address: with fetch-ahead the
    // executing instruction (and r[15]) can move on while it waits.
    // Selected by registers only, not by the overlap decision: when no
    // fetch is issued the address is unused. With an instruction in flight
    // (or a load completing) a fetch can only be a fetch-ahead.
    wire [31:0] fetch_pc=instr_fetch_pending ? pending_fetch_pc :
        TIMED_EXECUTION && (exec_pending || decode_pending || load_finish) ? overlap_pc : r[15];
    // Compare every address fetch_pc can take, all registers, and select the
    // answer as fetch_pc selects the address. Comparing the selected address
    // behind the bus's own muxes was the CPU clock's longest path.
    wire line_pending=pending_fetch_pc[31:3]==line_tag,line_restart=r[15][31:3]==line_tag;
`ifdef GBK_CPU_OVERLAP
    wire line_decode=d_next[31:3]==line_tag,line_execute=pc_seq[31:3]==line_tag;
`else
    wire line_decode=line_restart,line_execute=line_restart; // overlap_pc is r[15]
`endif
    assign fetch_line_match=!data_cycle && !block_cycle && !swap_active && (instr_fetch_pending ? line_pending :
        TIMED_EXECUTION && (exec_pending || decode_pending || load_finish) ?
            (decode_pending ? line_decode : line_execute) : line_restart);
`ifndef GBK_CPU_NO_PREFETCH_SHADOW
    assign smc_hit=smc_valid && fetch_pc[31:2]==smc_addr;
    assign smc_read=TIMED_EXECUTION && data_cycle && !data_load && !swap_active && !block_cycle && !smc_done &&
        (transfer_addr[9:2]==smc_w1 || transfer_addr[9:2]==smc_w2);
`else
    assign smc_hit=1'b0;
    assign smc_read=1'b0;
`endif
    assign timing_hidden=smc_read;
`ifdef GBK_CPU_OVERLAP
    assign research_fetch_pc=fetch_pc;
    wire [31:0] overlap_address_pc=fetch_pc;
`endif
    assign bus_valid  = !reset && !halted && (data_cycle || (block_cycle && !block_prime) ||
                                  overlap_issue || instr_fetch_pending ||
                                  (!exec_pending && !decode_pending && !load_finish && !block_finish && !block_cycle && fetch_enabled && !irq_pending));
    assign bus_write  = swap_active ? swap_write_phase : block_cycle ? !block_load : (data_cycle && !data_load && !smc_read);
    // Fetches return the aligned instruction word in both ARM and Thumb.
    // Data width persists after a load/store and must tag only that cycle.
    assign bus_size   = !data_cycle || block_cycle || smc_read ? 2'b10 :
                        (data_byte ? 2'b00 : (data_half ? 2'b01 : 2'b10));
`ifdef GBK_SAVESTATE
    // Timed SWP already owns data_cycle and its registered transfer address.
    // Avoid a redundant swap-mode mux before the memory cache-hit/ready path.
    generate if(TIMED_EXECUTION)begin: timed_bus_address
        assign bus_addr=block_cycle ? block_addr : data_cycle ? transfer_addr :
            (thumb ? {
`ifdef GBK_CPU_OVERLAP
                overlap_address_pc[31:2]
`else
                r[15][31:2]
`endif
                ,2'b00} :
`ifdef GBK_CPU_OVERLAP
                overlap_address_pc
`else
                r[15]
`endif
            );
    end else begin: legacy_bus_address
        assign bus_addr=swap_active ? transfer_addr : block_cycle ? block_addr :
            (data_cycle ? (data_thumb || data_pre ? alu_result : `GBK_RF_POSTBASE) :
            (thumb ? {r[15][31:2],2'b00} : r[15]));
    end endgenerate
`ifdef GBK_SIM
    always @(posedge clk)if(!reset)begin
        if(swap_active && (!data_cycle || block_cycle))$fatal(1,"SWP address ownership invariant");
        if(data_cycle && block_cycle)$fatal(1,"CPU data/block address ownership overlap");
    end
`endif
`else
    assign bus_addr   = swap_active ? transfer_addr : block_cycle ? block_addr :
                        (data_cycle ? (TIMED_EXECUTION ? transfer_addr : (data_thumb || data_pre ? alu_result : `GBK_RF_POSTBASE)) :
                        (thumb ? {r[15][31:2], 2'b00} : r[15]));
`endif
    // The Rd port reads the User/System bank during a user-bank transfer.
    wire [31:0] block_user_value=`GBK_RF_BLOCK;
    wire [31:0] block_store_value=block_writeback && block_reg_index==block_base_reg && block_first_reg!=block_base_reg ?
        block_final_base : block_user_transfer ? block_user_value : `GBK_RF_BLOCK;
    // Single-transfer store data is captured when the instruction executes
    // (nothing writes registers between execute and the data cycle), so the
    // store request does not wait on a register-file read.
    reg [31:0] store_data_q;
    // Block stores: each beat's data is read a beat ahead (the first in a
    // setup clock, block_prime, with no bus request), so the store request
    // does not wait on a register-file read.
    reg block_prime;
    reg [31:0] block_wdata_q;
    // The next beat's register, kept in a register (set with the first
    // beat, advanced with each beat) instead of a priority encoder ahead of
    // the Rd port.
    reg [3:0] block_next_q;
    wire [3:0] block_read_index=block_prime ? block_reg_index : block_next_q;
    // A stored PC is three instructions ahead, in STR as in STM. Thumb stores
    // it only for an empty register list.
    wire [31:0] stored_pc=r[15]+(thumb ? 32'd6 : 32'd12);
    wire [31:0] store_value=shared_rs_index==15 ? stored_pc : e_rs_value;
    wire [31:0] block_read_value=block_read_index==15 ? stored_pc :
        block_writeback && block_read_index==block_base_reg && block_first_reg!=block_base_reg ?
        block_final_base : `GBK_RF_BLOCK;
    assign bus_wdata  = swap_active ? swap_store : block_cycle ? block_wdata_q :
        (data_byte ? {24'b0, store_data_q[7:0]} : (data_half ? {16'b0, store_data_q[15:0]} : store_data_q));
`ifdef GBK_SIM
    // Untimed only: timed stores write their base back at execute, so a
    // data-cycle re-read of Rd = Rn would see the new base.
    always @(posedge clk) if(!TIMED_EXECUTION && !reset && data_cycle && !data_load && !swap_active && !block_cycle &&
        store_data_q!==(data_thumb ? `GBK_RF_STORE : `GBK_RF_RAW_RD))
        $fatal(1,"execute-time store data %h differs from data-cycle read %h",store_data_q,
            data_thumb ? `GBK_RF_STORE : `GBK_RF_RAW_RD);
`endif

    // Select the architectural PC value in the register mux itself. A raw
    // sixteen-register read followed by a second PC-selection mux lengthens
    // the measured register -> shifter -> adder -> destination path.
    // Register file read ports. Indices come from registered decode results
    // (fetched_read_indices, block/load registers) or from the fetched word.
    // The live-value table is passed in, not read as a global, so simulators
    // re-evaluate continuous reads when only the table changes.
    function automatic [31:0] rf_read(input [4:0] physical,input [29:0] written,newest,input [31:0] main_value,aux_value);
        rf_read=physical>=30 || !written[physical] ? 32'd0 : newest[physical] ? aux_value : main_value;
    endfunction
    // The Rn and Rs ports serve the decode stage.
    wire [11:0] d_read_indices=d_idx;
    // Decode Rm/Rn ports read R0-R12 only: R0-R7 are shared, R8-R12 have a
    // user and a FIQ copy, so the slot is the index and one registered bit.
    // R13/R14 come from the SP/LR ports (registered addresses and selects).
    reg fiq_q=0;
    function automatic [4:0] phys_lo(input [3:0] index,input fiq);
        phys_lo=fiq && index>=8 && index<13 ? 5'd5+index : {1'b0,index};
    endfunction
    wire [4:0] rf_rn_physical=phys_lo(d_read_indices[11:8],fiq_q);
    wire [4:0] rf_rs_physical=physical_from_code(rf_bank,d_read_indices[3:0]);
    // Memories words 18-33 (banked SP/LR) and 35-44 (inactive R8-R12) read
    // and write their own slots through the Rd port.
    function automatic [4:0] state_physical(input [5:0] word);
        case(word)
            6'd18:state_physical=5'd18; 6'd19:state_physical=5'd19;
            6'd20:state_physical=5'd24; 6'd21:state_physical=5'd25;
            6'd23:state_physical=5'd22; 6'd24:state_physical=5'd23;
            6'd26:state_physical=5'd28; 6'd27:state_physical=5'd29;
            6'd29:state_physical=5'd20; 6'd30:state_physical=5'd21;
            6'd32:state_physical=5'd26; 6'd33:state_physical=5'd27;
            6'd35,6'd36,6'd37,6'd38,6'd39:state_physical=5'd8+5'(word-6'd35);
            6'd40,6'd41,6'd42,6'd43,6'd44:state_physical=5'd13+5'(word-6'd40);
            default:state_physical=5'd31;
        endcase
    endfunction
    wire state_banked_word=state_physical(state_addr)!=5'd31;
    wire [4:0] rf_rd_physical=state_register_access && state_banked_word ? state_physical(state_addr) :
        block_cycle && block_user_transfer ? physical_from_code(3'd0,shared_rd_index) :
        physical_from_code(rf_bank,shared_rd_index);
    wire [4:0] fetch_rm_index={1'b0,d_idx[7:4]};
    wire [4:0] rf_rm_physical=phys_lo(fetch_rm_index[3:0],fiq_q);
    wire [31:0] rf_rd_file=rf_read(rf_rd_physical,rf_written,rf_aux_newest,rf_main_rd[rf_rd_physical],rf_aux_rd[rf_rd_physical]);
    wire [31:0] rf_rd_value=wb_aux_en && wb_aux_phys==rf_rd_physical ? wb_aux_data :
        wb_main_en && wb_main_phys==rf_rd_physical ? wb_main_data : rf_rd_file;
    // Live-value bits per logical register of the current mode. A port's
    // index drives a 15:1 bit select instead of the bank mapping followed by
    // a 30:1 table lookup; the fetch-time Rm index in particular arrives late
    // (IWRAM hit -> instruction word).
    // Registered: updated at the end of every clock from the next bank code
    // and the next table, so reads see no bank or table logic.
    reg [14:0] logical_live,logical_aux;
    // Write-back stage. Execute's main/aux register writes are registered
    // here and reach the register file one clock later; every reader sees a
    // pending write through the comparisons below (by physical index).
    function automatic [31:0] wb_forward(input [4:0] physical,input [31:0] port_value);
        wb_forward=wb_aux_en && wb_aux_phys==physical ? wb_aux_data :
            wb_main_en && wb_main_phys==physical ? wb_main_data : port_value;
    endfunction
    function automatic [31:0] rf_port(input [3:0] index,input [14:0] live,aux,input [31:0] main_value,aux_value);
        rf_port=index==15 || !live[index] ? 32'd0 : aux[index] ? aux_value : main_value;
    endfunction
    wire [31:0] rf_rn_main_word=rf_main_rn[rf_rn_physical],rf_rn_aux_word=rf_aux_rn[rf_rn_physical];
    wire [31:0] rf_rm_main_word=rf_main_rm[rf_rm_physical],rf_rm_aux_word=rf_aux_rm[rf_rm_physical];
    wire [31:0] rf_rn_value=rf_port(d_read_indices[11:8],logical_live,logical_aux,rf_rn_main_word,rf_rn_aux_word);
    wire [31:0] rf_rs_value=rf_port(d_read_indices[3:0],logical_live,logical_aux,rf_main_rs[rf_rs_physical],rf_aux_rs[rf_rs_physical]);
    wire [31:0] rf_rm_value=rf_port(fetch_rm_index[3:0],logical_live,logical_aux,rf_rm_main_word,rf_rm_aux_word);
    // SP/LR ports. Their physical indices and their write-back hits are
    // registered from the next bank code and the next write-back stage, so
    // each port is an AND-OR of register selects and data: pending aux
    // write, pending main write, then the file (an unwritten register is 0).
    reg [4:0] sp_phys_q=0,lr_phys_q=0;
    reg wb_aux_sp_q=0,wb_main_sp_q=0,wb_aux_lr_q=0,wb_main_lr_q=0;
    wire [4:0] rf_sp_physical=sp_phys_q,rf_lr_physical=lr_phys_q;
    wire sp_file=!wb_aux_sp_q && !wb_main_sp_q && logical_live[13];
    wire lr_file=!wb_aux_lr_q && !wb_main_lr_q && logical_live[14];
    assign rf_sp_value=({32{wb_aux_sp_q}} & wb_aux_data) |
        ({32{!wb_aux_sp_q && wb_main_sp_q}} & wb_main_data) |
        ({32{sp_file && logical_aux[13]}} & rf_aux_sp[sp_phys_q]) |
        ({32{sp_file && !logical_aux[13]}} & rf_main_sp[sp_phys_q]);
    assign rf_lr_value=({32{wb_aux_lr_q}} & wb_aux_data) |
        ({32{!wb_aux_lr_q && wb_main_lr_q}} & wb_main_data) |
        ({32{lr_file && logical_aux[14]}} & rf_aux_lr[lr_phys_q]) |
        ({32{lr_file && !logical_aux[14]}} & rf_main_lr[lr_phys_q]);
`ifdef GBK_SHARED_ARM_SHIFT
    // Operands as execute formed them: load/store offsets take Rm=PC raw.
    wire d_rm_raw_pc=!thumb && d_word[27:26]==2'b01;
    // Operands as one-hot AND-OR terms. Every select comes from registers
    // (redo flag, registered decode index, bank code, write-back stage,
    // live-value table), so only the register-file data arrives late.
    // Priority as before: redo, PC, pending aux write, pending main write,
    // then the file (aux or main bank; an unwritten register reads 0).
    // Inline: a continuous function call reading the write-back registers
    // as globals goes stale in event-driven simulation.
    wire [3:0] d_rm_idx=fetch_rm_index[3:0],d_rn_idx=d_read_indices[11:8];
    wire rm_pc=d_rm_idx==4'hf,rn_pc=d_rn_idx==4'hf;
    // The hits count only for R0-R12, where the registered physical index
    // equals the read port's; the port's own address has a large fanout.
    wire rm_wa=wb_aux_en && wb_aux_phys==d_rm_phys,rn_wa=wb_aux_en && wb_aux_phys==d_rn_phys;
    wire rm_wm=wb_main_en && wb_main_phys==d_rm_phys,rn_wm=wb_main_en && wb_main_phys==d_rn_phys;
`ifdef GBK_SIM
    always @(negedge clk) if(reset===1'b0 && decode_advance===1'b1 &&
        ((d_idx[7:4]<13 && d_rm_phys!==rf_rm_physical) || (d_idx[11:8]<13 && d_rn_phys!==rf_rn_physical)))
        $fatal(1,"registered physical index differs from the read port");
`endif
    wire rm_dec=!e_shift_redo_q && !rm_pc,rn_dec=!e_shift_redo_q && !rn_pc;
    // R0-R12 from this port, R13/R14 from the SP/LR ports.
    wire rm_lo=d_rm_idx<13,rn_lo=d_rn_idx<13;
    wire rm_file=rm_dec && rm_lo && !rm_wa && !rm_wm && logical_live[d_rm_idx];
    wire rn_file=rn_dec && rn_lo && !rn_wa && !rn_wm && logical_live[d_rn_idx];
    wire [31:0] shift_rm=({32{e_shift_redo_q}} & e_rm_value) |
        ({32{!e_shift_redo_q && rm_pc}} & (d_rm_raw_pc ? d_pc : d_pc_rm)) |
        ({32{rm_dec && rm_lo && rm_wa}} & wb_aux_data) |
        ({32{rm_dec && rm_lo && !rm_wa && rm_wm}} & wb_main_data) |
        ({32{rm_file && logical_aux[d_rm_idx]}} & rf_rm_aux_word) |
        ({32{rm_file && !logical_aux[d_rm_idx]}} & rf_rm_main_word) |
        ({32{rm_dec && d_rm_idx==4'd13}} & rf_sp_value) |
        ({32{rm_dec && d_rm_idx==4'd14}} & rf_lr_value);
    wire [31:0] shift_rn=({32{e_shift_redo_q}} & e_rn_value) |
        ({32{!e_shift_redo_q && rn_pc}} & d_pc_rn) |
        ({32{rn_dec && rn_lo && rn_wa}} & wb_aux_data) |
        ({32{rn_dec && rn_lo && !rn_wa && rn_wm}} & wb_main_data) |
        ({32{rn_file && logical_aux[d_rn_idx]}} & rf_rn_aux_word) |
        ({32{rn_file && !logical_aux[d_rn_idx]}} & rf_rn_main_word) |
        ({32{rn_dec && d_rn_idx==4'd13}} & rf_sp_value) |
        ({32{rn_dec && d_rn_idx==4'd14}} & rf_lr_value);
    wire [31:0] shift_word=e_shift_redo_q ? (thumb ? {16'd0,thumb_instr_q} : instr_reg) : d_dec_word;
    wire [34:0] d_preshift=decode_preshift(shift_word,thumb,1'b0,shift_rm,shift_rn);
    // Instructions whose shifted operand comes from decode; if the
    // instruction executing beside decode writes that register, decode waits
    // a clock (the value then comes from write-back).
    wire [15:0] d_halfword=d_hw;
    wire d_shift_rm=!thumb && ((d_word[27:25]==3'b000 && !d_word[4]) || d_word[27:25]==3'b011);
    wire d_shift_rn=thumb && d_halfword[15:13]==3'b000 && d_halfword[12:11]!=2'b11;
    assign d_shift_stall=exec_pending && e_may_write_q &&
        ((d_shift_rm && e_dest_q==fetch_rm_index[3:0]) || (d_shift_rn && e_dest_q==d_read_indices[11:8]));
`else
    assign d_shift_stall=1'b0;
`endif
`ifdef GBK_SIM
    // Simulation view of a logical register in the current mode.
    function automatic [31:0] sim_logical(input [3:0] index);
        reg [4:0] physical;
        begin
            physical=physical_from_code(rf_bank,index);
            sim_logical=index==15 ? r[15] : sim_physical(physical);
        end
    endfunction
    function automatic [31:0] sim_physical(input [4:0] physical);
        sim_physical=wb_forward(physical,rf_read(physical,rf_written,rf_aux_newest,rf_main_rd[physical],rf_aux_rd[physical]));
    endfunction
    // Test-bench register pokes: write every read-port copy directly.
    task automatic sim_poke_physical(input [4:0] physical,input [31:0] value);
        begin
            rf_main_rn[physical]=value;rf_main_rs[physical]=value;rf_main_rd[physical]=value;
            rf_main_rm[physical]=value;rf_main_sp[physical]=value;rf_main_lr[physical]=value;
            rf_written[physical]=1;rf_aux_newest[physical]=0;
            // A poke is the newest value: drop a pending write to it.
            if(wb_main_phys==physical)wb_main_en=0;
            if(wb_aux_phys==physical)wb_aux_en=0;
            sim_refresh_live();
        end
    endtask
    task automatic sim_refresh_live;
        begin
            for(integer i=0;i<15;i=i+1) begin
                logical_live[i]=rf_written[physical_from_code(rf_bank,4'(i))];
                logical_aux[i]=rf_aux_newest[physical_from_code(rf_bank,4'(i))];
            end
            rf_bank_d=rf_bank;
            d_rm_phys=physical_from_code(rf_bank,d_idx[7:4]);
            d_rn_phys=physical_from_code(rf_bank,d_idx[11:8]);
            sp_phys_q=physical_from_code(rf_bank,4'd13);lr_phys_q=physical_from_code(rf_bank,4'd14);
            fiq_q=rf_bank==3'd1;
            wb_main_sp_q=wb_main_en && wb_main_phys==sp_phys_q;wb_aux_sp_q=wb_aux_en && wb_aux_phys==sp_phys_q;
            wb_main_lr_q=wb_main_en && wb_main_phys==lr_phys_q;wb_aux_lr_q=wb_aux_en && wb_aux_phys==lr_phys_q;
        end
    endtask
    wire [31:0] sim_bank[0:29];
    genvar sim_index;
    generate for(sim_index=0;sim_index<30;sim_index=sim_index+1)begin: sim_bank_view
        assign sim_bank[sim_index]=rf_read(sim_index,rf_written,rf_aux_newest,rf_main_rd[sim_index],rf_aux_rd[sim_index]);
    end endgenerate
    function automatic [31:0] sim_read_with_pc(input [3:0] index,input [31:0] pc_value);
        sim_read_with_pc=index==15 ? pc_value : sim_logical(index);
    endfunction
    // A direct CPSR poke does not bank: the visible R8-R14 window keeps its
    // values in the new mode, as in the flip-flop file of 0.4.0.
    task automatic sim_set_cpsr(input [31:0] value);
        reg [31:0] window[8:14];
        reg [2:0] new_bank;
        begin
            new_bank=bank_code(value[4:0]);
            for(integer i=8;i<15;i=i+1)window[i]=sim_logical(4'(i));
            if(new_bank!=rf_bank)for(integer i=8;i<15;i=i+1)
                if(physical_from_code(new_bank,4'(i))!=physical_from_code(rf_bank,4'(i)) && rf_written[physical_from_code(rf_bank,4'(i))])
                    sim_poke_physical(physical_from_code(new_bank,4'(i)),window[i]);
            cpsr=value;rf_bank=new_bank;sim_refresh_live();
        end
    endtask
    // 0.4.0 banked SP/LR registers: the current mode's own were dead
    // storage (its live SP/LR were r[13]/r[14]).
    task automatic sim_poke_bank(input [4:0] physical,input [31:0] value);
        if(physical!=physical_from_code(rf_bank,4'd13) && physical!=physical_from_code(rf_bank,4'd14))
            sim_poke_physical(physical,value);
    endtask
    // The opposite R8-R12 bank of the current mode.
    task automatic sim_poke_inactive_high(input [2:0] index,input [31:0] value);
        sim_poke_physical((rf_bank==3'd1 ? 5'd8 : 5'd13)+index,value);
    endtask
    // Fixtures that inject an already-fetched instruction seed its decode-
    // stage operands from the current registers.
    task automatic sim_seed_operands;
        begin
            // An injected instruction stands for one that was fetched and
            // decoded: bank-derived registers have settled by then.
            sim_refresh_live();
            thumb_instr_q=r[15][1] ? instr_reg[31:16] : instr_reg[15:0];
            fetched_rn_value=fetched_read_indices[11:8]==15 ? r[15]+(thumb ? 32'd4 :
                (instr_reg[27:25]==0 && instr_reg[4] && !instr_reg[7] ? 32'd12 : 32'd8)) :
                sim_logical(fetched_read_indices[11:8]);
            if(fetched_rm_pc)fetched_rm_value=r[15]+(thumb ? 32'd4 : (!instr_reg[25] && instr_reg[4] ? 32'd12 : 32'd8));
`ifdef GBK_SHARED_ARM_SHIFT
            {e_shift_rrx,e_shift_cflag,e_shift_carry,e_shift_value}=decode_preshift(instr_reg,thumb,r[15][1],
                fetched_rm_pc && !thumb && instr_reg[27:26]==2'b01 ? r[15] : fetched_rm_value,fetched_rn_value);
`endif
            fetched_rs_value=sim_logical(fetched_read_indices[3:0]);
        end
    endtask
    function automatic [63:0] sim_operands_of(input [31:0] word,input thumb_value,halfword);
        reg [11:0] indices;
        begin
            indices=decode_read_indices(word,thumb_value,halfword);
            sim_operands_of={sim_logical(indices[11:8]),sim_logical(indices[3:0])};
        end
    endfunction
    always @(posedge clk) if(reset===1'b0 && exec_pending===1'b1 && thumb===1'b1 && ^instr_reg!==1'bx &&
        thumb_instr_q!==(r[15][1] ? instr_reg[31:16] : instr_reg[15:0]))
        $fatal(1,"decode-time Thumb halfword %h differs from PC selection",thumb_instr_q);
    // Decode-stage operands must equal an execute-time read.
    always @(posedge clk) if(reset===1'b0 && exec_pending===1'b1 && !halted && ^instr_reg!==1'bx) begin
        if(shared_rn_index!=15 && e_rn_value!==sim_logical(shared_rn_index))
            $fatal(1,"decode-stage Rn r%0d=%h differs from execute-time %h (instr %h)",shared_rn_index,e_rn_value,sim_logical(shared_rn_index),instr_reg);
        if(shared_rs_index!=15 && e_rs_value!==sim_logical(shared_rs_index))
            $fatal(1,"decode-stage Rs r%0d=%h differs from execute-time %h (instr %h)",shared_rs_index,e_rs_value,sim_logical(shared_rs_index),instr_reg);
    end
    task automatic sim_poke(input [3:0] index,input [31:0] value);
        if(index==15)r[15]=value; else sim_poke_physical(physical_from_code(rf_bank,index),value);
    endtask
`endif
    always_comb begin
        instr = instr_reg;
`ifdef GBK_SAVESTATE
        // Halfword selected once, in decode.
        thumb_instr = thumb_instr_q;
        // ARM Rn / Thumb Rs, ARM Rm / Thumb Rd, ARM Rs / Thumb Ro,
        // and accumulation/store/block data share four physical selections.
        shared_rn_index=fetched_read_indices[11:8];
        shared_rm_index=fetched_read_indices[7:4];
        shared_rs_index=fetched_read_indices[3:0];
        shared_rd_index=block_cycle ? block_read_index :
            (data_cycle && data_thumb ? load_rd : instr[15:12]);
        // Reuse the store/accumulator-data port for quiescent inspection.
        // Putting state address selection on Rn fed it into Thumb multiply
        // and the execution ALU. This preserves four physical read selections.
        if(state_register_access && state_addr<15)shared_rd_index=state_addr[3:0];
        // PC operands (PC+4/8/12) are computed in decode, into the operand
        // registers; only the raw-PC selections below read r[15].
        arm_rn_value=e_rn_value;
        arm_rm_value=e_rm_value;
        shared_raw_rn=shared_rn_index==15 ? r[15] : arm_rn_value;
        shared_raw_rm=read_rm_with_pc(r[15]);
        shared_raw_rs=shared_rs_index==15 ? r[15] : e_rs_value;
        shared_raw_rd=shared_rd_index==15 && !(state_register_access && state_banked_word) ? r[15] : rf_rd_value;
`else
        arm_rn_value = read_with_pc(instr[19:16],r[15]+32'd8);
        arm_rm_value = read_with_pc(instr[3:0],r[15]+32'd8);
        thumb_instr = r[15][1] ? instr_reg[31:16] : instr_reg[15:0];
`endif
        rd = instr[15:12];
        shift_carry = cpsr[29];
        alu_carry = cpsr[29];
        alu_overflow = cpsr[28];
        add_ext = 33'b0;
        data_offset = 32'b0;
`ifdef GBK_SAVESTATE
        arm_register_shift_now=instr[11:8]==15 ? 8'(r[15]+32'd8) : shared_raw_rs[7:0];
        // Register-specified shifts execute in two clocks (their ARM7
        // internal cycle): the amount always comes from the register.
        arm_register_shift=shift_amount_q;
        arm_shift_value=arm_rm_value;
`ifdef GBK_SHARED_ARM_SHIFT
        // Address offsets always use the immediate-count form, including
        // their distinct PC operand. Data processing can take Rs as count.
        // Shifted in decode (immediate amounts) or in the first clock of a
        // register-specified shift; C applied here where it decides.
        arm_immediate_result=instr[27:26]!=2'b01 && instr[4] ? rshift_q :
            {e_shift_cflag ? cpsr[29] : e_shift_carry,e_shift_rrx ? cpsr[29] : e_shift_value[31],e_shift_value[30:0]};
`else
        arm_immediate_result=shift_immediate(instr[27:26]==2'b01 ? shared_raw_rm : arm_rm_value,
            instr[11:7],instr[6:5],cpsr[29]);
`endif
`else
        arm_register_shift = 8'(read_with_pc(instr[11:8],r[15]+32'd8));
        // Rm reads PC+12 for register-controlled data-processing shifts.
        arm_shift_value = read_with_pc(instr[3:0],r[15]+32'd12);
`endif
        thumb_block_list = 16'b0;
        if (thumb_instr[15:12] == 4'b1011 &&
            (thumb_instr[11:9] == 3'b010 || thumb_instr[11:9] == 3'b110)) begin
            thumb_block_list[7:0] = thumb_instr[7:0];
            if (thumb_instr[8])
                thumb_block_list[thumb_instr[11] ? 15 : 14] = 1'b1;
        end
        // Share ARM signed/unsigned multiplication. Keep Thumb's low-word
        // multiplier separate so a mode mux does not precede this long path.
        multiply_a = `GBK_RF_RAW_RM;
        multiply_b = `GBK_RF_RAW_RS;
        multiply_a_extended = {(instr[22] && multiply_a[31]),multiply_a};
        multiply_b_extended = {(instr[22] && multiply_b[31]),multiply_b};
        multiply_product = multiply_product_q;
        // Compute upper carry alternatives in parallel with the low word.
        // A full 64-bit accumulation chain exceeded the execution period.
        multiply_low_sum = {1'b0,multiply_product[31:0]} + {1'b0,multiply_acc_q};
        multiply_high_sum0 = multiply_product[63:32] + `GBK_RF_RAW_RN;
        // Seed the carry in the adder's low bit. An explicit trailing +1
        // synthesized as a second carry chain after the high-word sum.
        multiply_high_sum1 = add_with_carry(multiply_product[63:32],`GBK_RF_RAW_RN,1'b1);
        long_multiply_result = multiply_product[63:0];
        if (instr[21])
            long_multiply_result = {multiply_low_sum[32] ? multiply_high_sum1 : multiply_high_sum0,
                                    multiply_low_sum[31:0]};
`ifdef GBK_SAVESTATE
        // Reduce the parallel carry alternatives before selecting the flag.
        // Reducing the selected 64-bit result put the high-word mux and a
        // second reduction after the multiplier/accumulator path.
        long_multiply_zero = instr[21] ?
            ((multiply_low_sum[31:0]==0) && (multiply_low_sum[32] ?
                multiply_high_sum1==0 : multiply_high_sum0==0)) :
            multiply_product[63:0]==0;
`endif
        // MUL/MLA use the identical low-word product/accumulation.
        multiply_result = long_multiply_result[31:0];
        if (instr[25]) begin
            op2 = {24'b0, instr[7:0]};
            rotate_amount = {instr[11:8], 1'b0};
`ifdef GBK_SHARED_ARM_SHIFT
            // Rotated in decode.
            op2 = e_shift_value;
            if (!e_shift_cflag) shift_carry = e_shift_carry;
            rotate_amount = 0;
`endif
            if (rotate_amount != 0) begin
`ifdef GBK_SAVESTATE
                op2 = rotate_right(op2,rotate_amount[4:0]);
`else
                op2 = (op2 >> rotate_amount) | (op2 << (32-rotate_amount));
`endif
                shift_carry = op2[31];
            end
        end else begin
            op2 = arm_rm_value;
            rotate_amount = 0;
`ifdef GBK_SHARED_ARM_SHIFT
            op2=arm_immediate_result[31:0];shift_carry=arm_immediate_result[32];
`else
            if (!instr[4]) begin
`ifdef GBK_SAVESTATE
                op2=arm_immediate_result[31:0];shift_carry=arm_immediate_result[32];
`else
                case (instr[6:5])
                    2'b00: begin
                        op2 = arm_rm_value << instr[11:7];
                        if (instr[11:7] != 0) shift_carry = arm_rm_value[32-instr[11:7]];
                    end
                    2'b01: begin
                        op2 = instr[11:7] == 0 ? 32'b0 : arm_rm_value >> instr[11:7];
                        shift_carry = instr[11:7] == 0 ? arm_rm_value[31] : arm_rm_value[instr[11:7]-1];
                    end
                    2'b10: begin
                        op2 = $signed(arm_rm_value) >>> (instr[11:7] == 0 ? 5'd31 : instr[11:7]);
                        // An encoded zero means ASR #32, including sign-bit carry.
                        shift_carry = instr[11:7] == 0 ? arm_rm_value[31] : arm_rm_value[instr[11:7]-1];
                    end
                    default: begin
`ifdef GBK_SAVESTATE
                        op2 = instr[11:7] == 0 ? ((arm_rm_value >> 1) | (cpsr[29] ? 32'h80000000 : 0)) :
                              rotate_right(arm_rm_value,instr[11:7]);
`else
                        op2 = instr[11:7] == 0 ? ((arm_rm_value >> 1) | (cpsr[29] ? 32'h80000000 : 0)) :
                              ((arm_rm_value >> instr[11:7]) | (arm_rm_value << (32-instr[11:7])));
`endif
                        if (instr[11:7] != 0) shift_carry = arm_rm_value[instr[11:7]-1];
                        else shift_carry = `GBK_RF_RAW_RM[0];
                    end
                endcase
`endif
            end else begin
                // Register shifts use all eight low bits of Rs. Zero keeps
                // the operand and carry; counts >=32 have distinct rules.
                op2 = arm_shift_value;
                if (arm_register_shift != 0) begin
                    case (instr[6:5])
                        2'b00: begin
                            op2 = arm_register_shift < 32 ? arm_shift_value << arm_register_shift : 32'b0;
                            shift_carry = arm_register_shift <= 32 ? arm_shift_value[32-arm_register_shift] : 1'b0;
                        end
                        2'b01: begin
                            op2 = arm_register_shift < 32 ? arm_shift_value >> arm_register_shift : 32'b0;
                            shift_carry = arm_register_shift <= 32 ? arm_shift_value[arm_register_shift-1] : 1'b0;
                        end
                        2'b10: begin
                            op2 = $signed(arm_shift_value) >>> (arm_register_shift < 32 ? arm_register_shift : 8'd31);
                            shift_carry = arm_register_shift < 32 ? arm_shift_value[arm_register_shift-1] : arm_shift_value[31];
                        end
                        default: begin
`ifdef GBK_SAVESTATE
                            op2 = rotate_right(arm_shift_value,arm_register_shift[4:0]);
`else
                            op2 = (arm_shift_value >> arm_register_shift[4:0]) |
                                  (arm_shift_value << (32-arm_register_shift[4:0]));
`endif
                            shift_carry = op2[31];
                        end
                    endcase
                end
            end
`endif
        end
`ifdef GBK_SHARED_ARM_ADD
        arm_halfword_offset=!thumb && instr[27:25]==3'b000 && instr[7] && instr[4] && instr[6:5]!=0;
        arm_reverse=!arm_halfword_offset && instr[27:26]!=2'b01 &&
            (instr[24:21]==3 || instr[24:21]==7);
        arm_subtract=instr[24:21]==2 || instr[24:21]==6 || instr[24:21]==10 || arm_reverse;
        arm_carry_in=(instr[24:21]>=5 && instr[24:21]<=7) ? cpsr[29] : arm_subtract;
        arm_add_operand=op2;
        if(arm_halfword_offset || instr[27:26]==2'b01)begin
            arm_subtract=!instr[23];arm_carry_in=!instr[23];
            if(arm_halfword_offset)
                arm_add_operand=instr[22] ? {24'd0,instr[11:8],instr[3:0]} : `GBK_RF_RAW_RM;
            else if(!instr[25])arm_add_operand={20'd0,instr[11:0]};
`ifdef GBK_SAVESTATE
            else arm_add_operand=arm_immediate_result[31:0];
`endif
        end
        // Reverse subtraction complements Rn rather than swapping the
        // carry-chain inputs, since addition is commutative.
        arm_sum=add_with_carry(arm_rn_value ^ {32{arm_reverse}},
            arm_add_operand ^ {32{arm_subtract && !arm_reverse}},arm_carry_in);
`endif
        if (instr[27:26] == 2'b01) begin
`ifdef GBK_SHARED_ARM_ADD
            data_offset=arm_add_operand;
            alu_result=arm_sum[31:0];
`else
            data_offset = {20'b0, instr[11:0]};
            if (instr[25]) begin
`ifdef GBK_SAVESTATE
                data_offset=arm_immediate_result[31:0];
`else
                data_offset = `GBK_RF_RAW_RM;
                case (instr[6:5])
                    2'b00: data_offset = `GBK_RF_RAW_RM << instr[11:7];
                    2'b01: data_offset = instr[11:7] == 0 ? 32'b0 : `GBK_RF_RAW_RM >> instr[11:7];
                    2'b10: data_offset = $signed(`GBK_RF_RAW_RM) >>>
                        (instr[11:7] == 0 ? 5'd31 : instr[11:7]);
`ifdef GBK_SAVESTATE
                    default: data_offset = instr[11:7] == 0 ?
                        ((`GBK_RF_RAW_RM >> 1) | (cpsr[29] ? 32'h80000000 : 0)) :
                        rotate_right(`GBK_RF_RAW_RM,instr[11:7]);
`else
                    default: data_offset = instr[11:7] == 0 ?
                        ((`GBK_RF_RAW_RM >> 1) | (cpsr[29] ? 32'h80000000 : 0)) :
                        ((`GBK_RF_RAW_RM >> instr[11:7]) |
                         (`GBK_RF_RAW_RM << (32-instr[11:7])));
`endif
                endcase
`endif
            end
            alu_result = instr[23] ? arm_rn_value + data_offset
                                   : arm_rn_value - data_offset;
`endif
        end else begin
            alu_carry = shift_carry;
            case (instr[24:21])
                // ARM data-processing opcodes.  The BIOS uses the test and
                // borrow forms during its early reset/stack setup, so keep
                // the full sixteen-opcode family here rather than treating
                // the less common forms as no-ops.
                4'b0000: alu_result = arm_rn_value & op2; // AND
                4'b0001: alu_result = arm_rn_value ^ op2;
`ifdef GBK_SHARED_ARM_ADD
                4'd2,4'd3,4'd4,4'd5,4'd6,4'd7,4'd10,4'd11:begin
                    alu_result=arm_sum[31:0];alu_carry=arm_sum[32];
                end
`else
                4'b0010: begin alu_result = arm_rn_value - op2; alu_carry = arm_rn_value >= op2; end // SUB
                4'b0011: begin alu_result = op2 - arm_rn_value; alu_carry = op2 >= arm_rn_value; end // RSB
                4'b0100: begin add_ext = {1'b0, arm_rn_value} + {1'b0, op2}; alu_result = add_ext[31:0]; alu_carry = add_ext[32]; end
                4'b0101: begin add_ext = add_with_carry(arm_rn_value,op2,cpsr[29]); alu_result = add_ext[31:0]; alu_carry = add_ext[32]; end
                4'b0110: begin add_ext = add_with_carry(arm_rn_value,~op2,cpsr[29]); alu_result = add_ext[31:0]; alu_carry = add_ext[32]; end // SBC
                4'b0111: begin add_ext = add_with_carry(op2,~arm_rn_value,cpsr[29]); alu_result = add_ext[31:0]; alu_carry = add_ext[32]; end // RSC
                4'b1010: begin alu_result = arm_rn_value - op2; alu_carry = arm_rn_value >= op2; end
                4'b1011: begin add_ext = {1'b0, arm_rn_value} + {1'b0, op2}; alu_result = add_ext[31:0]; alu_carry = add_ext[32]; end // CMN
`endif
                4'b1000: alu_result = arm_rn_value & op2; // TST
                4'b1001: alu_result = arm_rn_value ^ op2; // TEQ
                4'b1100: alu_result = arm_rn_value | op2;
                4'b1110: alu_result = arm_rn_value & ~op2;
                4'b1101: alu_result = op2;
                4'b1111: alu_result = ~op2; // MVN
                default: alu_result = arm_rn_value;
            endcase
            case (instr[24:21])
                4'b0010, 4'b1010: alu_overflow =
                    (arm_rn_value[31] != op2[31]) &&
                    (alu_result[31] != arm_rn_value[31]); // SUB/CMP
                4'b0011: alu_overflow =
                    (op2[31] != arm_rn_value[31]) &&
                    (alu_result[31] != op2[31]); // RSB
                4'b0100, 4'b0101, 4'b1011: alu_overflow =
                    (arm_rn_value[31] == op2[31]) &&
                    (alu_result[31] != arm_rn_value[31]); // ADD/ADC/CMN
                4'b0110: alu_overflow =
                    (arm_rn_value[31] != op2[31]) &&
                    (alu_result[31] != arm_rn_value[31]); // SBC
                4'b0111: alu_overflow =
                    (op2[31] != arm_rn_value[31]) &&
                    (alu_result[31] != op2[31]); // RSC
                default: alu_overflow = cpsr[28];
            endcase
        end

        // ARM halfword transfer addressing (LDRH/STRH).  The ARM encoding
        // uses the otherwise-unallocated 000 space with H=1 and S=0; the
        // offset is either Rm or the split immediate in bits 11:8 and 3:0.
`ifdef GBK_SHARED_ARM_ADD
        if(arm_halfword_offset)begin
            op2=arm_add_operand;
            alu_result=arm_sum[31:0];
        end
`else
        if (!thumb && instr[27:25] == 3'b000 &&
            (instr[7:4] == 4'b1011 || instr[7:4] == 4'b1101 || instr[7:4] == 4'b1111)) begin
            if (instr[22])
                op2 = {24'b0, instr[11:8], instr[3:0]};
            else
                op2 = `GBK_RF_RAW_RM;
            alu_result = instr[23] ? arm_rn_value + op2 : arm_rn_value - op2;
        end
`endif

        if (thumb) begin
            // Thumb load/store address and attributes are decoded when the
            // instruction is executed; these values are only used for the
            // bus outputs while data_cycle is active.
            if (thumb_instr[15:12] == 4'b0101) begin
                alu_result = `GBK_RF_THUMB_RS + `GBK_RF_THUMB_RO;
            end else if (thumb_instr[15:13] == 3'b011) begin
                alu_result = `GBK_RF_THUMB_RS +
                             (thumb_instr[10:6] << (thumb_instr[12] ? 0 : 2));
            end else if (thumb_instr[15:12] == 4'b1000) begin
                alu_result = `GBK_RF_THUMB_RS +
                             {26'b0, thumb_instr[10:6], 1'b0};
            end else if (thumb_instr[15:12] == 4'b1001) begin
                alu_result = rf_sp_value + {22'b0, thumb_instr[7:0], 2'b00};
            end else if (thumb_instr[15:11] == 5'b01001) begin
                // Thumb PC-relative literals use the address of the current
                // instruction plus four, then word-align the base.
                alu_result = {((r[15] + 32'd4) >> 2), 2'b00} +
                             {22'b0, thumb_instr[7:0], 2'b00};
            end
        end

`ifdef GBK_SHARED_ARM_SHIFT
        // Thumb format 1 is shifted in decode.
        thumb_shift_result = e_shift_value;
`else
        case (thumb_instr[12:11])
            2'b00: thumb_shift_result = `GBK_RF_THUMB_RS << thumb_instr[10:6];
            2'b01: thumb_shift_result = thumb_instr[10:6] == 0 ? 32'b0 :
                `GBK_RF_THUMB_RS >> thumb_instr[10:6];
            default: thumb_shift_result = $signed(`GBK_RF_THUMB_RS) >>>
                (thumb_instr[10:6] == 0 ? 5'd31 : thumb_instr[10:6]);
        endcase
`endif
        thumb_rd_idx = {1'b0, thumb_instr[2:0]};
        thumb_rs_idx = {1'b0, thumb_instr[5:3]};
        if (thumb_instr[15:10] == 6'b010001) begin
            thumb_rd_idx = {thumb_instr[7], thumb_instr[2:0]};
            thumb_rs_idx = {thumb_instr[6], thumb_instr[5:3]};
        end
        // In Thumb high-register operations, reading r15 returns the
        // instruction address plus four.  In particular, the BIOS uses
        // "MOV r3,PC; BX r3" to transition from Thumb code at 0xBC0 into
        // ARM code at 0xBC4.
        thumb_high_rd_value = (thumb_rd_idx == 4'hF) ? (r[15] + 32'd4) : `GBK_RF_THUMB_HRD;
        thumb_high_rs_value = (thumb_rs_idx == 4'hF) ? (r[15] + 32'd4) : `GBK_RF_THUMB_HRS;
        thumb_alu_result = `GBK_RF_THUMB_HRD;
        thumb_alu_carry = cpsr[29];
        thumb_alu_overflow = cpsr[28];
        if (thumb_instr[15:10] == 6'b010000) begin
            case (thumb_instr[9:6])
                4'b0000: thumb_alu_result = `GBK_RF_THUMB_RD & `GBK_RF_THUMB_RS;
                4'b0001: thumb_alu_result = `GBK_RF_THUMB_RD ^ `GBK_RF_THUMB_RS;
`ifdef GBK_SHARED_THUMB_SHIFT
                4'd2,4'd3,4'd4,4'd7:begin
                    // Shifted in the instruction's first clock.
                    {thumb_alu_carry,thumb_alu_result}=rshift_q;
                end
`else
                4'b0010: begin
                    // Register counts use Rs[7:0], not Rs[4:0]. Zero
                    // preserves C; exactly 32 and greater counts differ.
                    if (`GBK_RF_THUMB_RS[7:0] != 0) begin
                        thumb_alu_result = `GBK_RF_THUMB_RS[7:0] < 32 ?
                            `GBK_RF_THUMB_RD << `GBK_RF_THUMB_RS[7:0] : 32'd0;
                        thumb_alu_carry = `GBK_RF_THUMB_RS[7:0] <= 32 ?
                            `GBK_RF_THUMB_RD[32-`GBK_RF_THUMB_RS[7:0]] : 1'b0;
                    end
                end
                4'b0011: begin
                    if (`GBK_RF_THUMB_RS[7:0] != 0) begin
                        thumb_alu_result = `GBK_RF_THUMB_RS[7:0] < 32 ?
                            `GBK_RF_THUMB_RD >> `GBK_RF_THUMB_RS[7:0] : 32'd0;
                        thumb_alu_carry = `GBK_RF_THUMB_RS[7:0] <= 32 ?
                            `GBK_RF_THUMB_RD[`GBK_RF_THUMB_RS[7:0]-1] : 1'b0;
                    end
                end
                4'b0100: begin
                    if (`GBK_RF_THUMB_RS[7:0] != 0) begin
                        thumb_alu_result = $signed(`GBK_RF_THUMB_RD) >>>
                            (`GBK_RF_THUMB_RS[7:0] < 32 ? `GBK_RF_THUMB_RS[7:0] : 8'd31);
                        thumb_alu_carry = `GBK_RF_THUMB_RS[7:0] < 32 ?
                            `GBK_RF_THUMB_RD[`GBK_RF_THUMB_RS[7:0]-1] : `GBK_RF_THUMB_RD[31];
                    end
                end
`endif
                4'b0101: begin
                    add_ext = add_with_carry(`GBK_RF_THUMB_RD,`GBK_RF_THUMB_RS,cpsr[29]);
                    thumb_alu_result = add_ext[31:0]; thumb_alu_carry = add_ext[32];
                    thumb_alu_overflow = (`GBK_RF_THUMB_RD[31] == `GBK_RF_THUMB_RS[31]) &&
                                         (thumb_alu_result[31] != `GBK_RF_THUMB_RD[31]);
                end
                4'b0110: begin
                    add_ext = add_with_carry(`GBK_RF_THUMB_RD,~`GBK_RF_THUMB_RS,cpsr[29]);
                    thumb_alu_result = add_ext[31:0];thumb_alu_carry = add_ext[32];
                    thumb_alu_overflow = (`GBK_RF_THUMB_RD[31] != `GBK_RF_THUMB_RS[31]) &&
                                         (thumb_alu_result[31] != `GBK_RF_THUMB_RD[31]);
                end
`ifndef GBK_SHARED_THUMB_SHIFT
                4'b0111: begin
                    if (`GBK_RF_THUMB_RS[7:0] != 0) begin
                        thumb_alu_result = (`GBK_RF_THUMB_RD >> `GBK_RF_THUMB_RS[4:0]) |
                                           (`GBK_RF_THUMB_RD << (32-`GBK_RF_THUMB_RS[4:0]));
                        // Nonzero multiples of 32 retain the value but
                        // set C to bit 31, unlike an actual zero count.
                        thumb_alu_carry = thumb_alu_result[31];
                    end
                end
`endif
                4'b1000: thumb_alu_result = `GBK_RF_THUMB_RD & `GBK_RF_THUMB_RS; // TST
                4'b1001: begin // NEG
                    thumb_alu_result = 32'b0 - `GBK_RF_THUMB_RS;
                    thumb_alu_carry = (`GBK_RF_THUMB_RS == 0);
                    thumb_alu_overflow = (`GBK_RF_THUMB_RS == 32'h80000000);
                end
                4'b1010: begin // CMP
                    thumb_alu_result = `GBK_RF_THUMB_RD - `GBK_RF_THUMB_RS;
                    thumb_alu_carry = `GBK_RF_THUMB_RD >= `GBK_RF_THUMB_RS;
                    thumb_alu_overflow = (`GBK_RF_THUMB_RD[31] != `GBK_RF_THUMB_RS[31]) &&
                                         (thumb_alu_result[31] != `GBK_RF_THUMB_RD[31]);
                end
                4'b1011: begin // CMN
                    add_ext = {1'b0, `GBK_RF_THUMB_RD} + {1'b0, `GBK_RF_THUMB_RS};
                    thumb_alu_result = add_ext[31:0];
                    thumb_alu_carry = add_ext[32];
                    thumb_alu_overflow = (`GBK_RF_THUMB_RD[31] == `GBK_RF_THUMB_RS[31]) &&
                                         (thumb_alu_result[31] != `GBK_RF_THUMB_RD[31]);
                end
                4'b1100: thumb_alu_result = `GBK_RF_THUMB_RD | `GBK_RF_THUMB_RS; // ORR
                4'b1101: thumb_alu_result = thumb_product_q; // MUL (registered product)
                4'b1110: thumb_alu_result = `GBK_RF_THUMB_RD & ~`GBK_RF_THUMB_RS; // BIC
                4'b1111: thumb_alu_result = ~`GBK_RF_THUMB_RS; // MVN
            endcase
        end
    end

`ifdef GBK_SIM
    always @(posedge clk) if(!reset && exec_pending && (data_cycle || block_cycle || swap_active || load_finish || block_finish || beat_valid))
        $fatal(1,"pending instruction coexists with a data/block/swap/load cycle");
`endif
    // Two-clock execution: multiplies and register-specified shifts (both
    // have ARM7 internal cycles). Flagging another instruction only delays
    // it by a clock: the first clock has no effect.
    // The IRQ line is registered (one clock of latency): the interrupt
    // controller's flag reduction otherwise sits ahead of the overlap fetch
    // decision and the whole bus response path.
    reg irq_q;
    always_ff @(posedge clk) irq_q<=!reset && irq;
    assign execute_two_clock=thumb ?
        (thumb_instr[15:6]==10'b0100001101 || (thumb_instr[15:10]==6'b010000 &&
         (thumb_instr[9:6]==2 || thumb_instr[9:6]==3 || thumb_instr[9:6]==4 || thumb_instr[9:6]==7))) :
        // ARM: every [27:25]=000 encoding with bit 4 set can use the shared
        // shifter's register count (data processing, and encodings 0.4.0
        // executes as such), except BX.
        condition_pass(instr[31:28],cpsr) && !arm_undefined &&
        instr[27:25]==3'b000 && instr[4] && instr[27:4]!=24'h12fff1;
    always_ff @(posedge clk) begin
        multiply_product_q<=multiply_a_extended*multiply_b_extended;
        multiply_acc_q<=`GBK_RF_RAW_RD;
        thumb_product_q<=`GBK_RF_THUMB_RD*`GBK_RF_THUMB_RS;
        shift_amount_q<=thumb ? `GBK_RF_THUMB_RS[7:0] : arm_register_shift_now;
`ifdef GBK_SHARED_ARM_SHIFT
        rshift_q<=thumb ? shift_arm(`GBK_RF_THUMB_RD,`GBK_RF_THUMB_RS[7:0],{thumb_instr[8],thumb_instr[6]},1'b1,cpsr[29]) :
            shift_arm(arm_rm_value,arm_register_shift_now,instr[6:5],1'b1,cpsr[29]);
`endif
        multiply_cycles_thumb_q<=multiply_cycles(`GBK_RF_THUMB_RD,1'b1);
        multiply_cycles_long_q<=multiply_cycles(`GBK_RF_RAW_RS,instr[22]);
        multiply_cycles_short_q<=multiply_cycles(`GBK_RF_RAW_RS,1'b1);
    end

    always_ff @(posedge clk) begin
        rf_bank_next=rf_bank;
        d_idx_next=d_idx;
        high_switch_enable=0;high_switch_fiq=0;high_new_mode=0;
        bank_save_enable=0;bank_save_sp=0;bank_save_lr=0;
        bank_restore_enable=0;bank_restore_mode=0;bank_restore_lr=0;bank_same_sp=0;bank_same_lr=0;
        high_shadow_enable=0;high_shadow_fiq=0;high_shadow_index=0;high_shadow_data=0;
        main_write_enable=0;aux_write_enable=0;
        main_write_physical=5'd31;aux_write_physical=5'd31;
`ifdef GBK_SAVESTATE
        // Disabled write ports have no destination or payload. Do not force
        // either to zero through the late bus-ready/commit condition before
        // decoding the real destination. The enables alone qualify writes.
        main_write_index=4'bx;aux_write_index=4'bx;
        main_write_data=32'bx;aux_write_data=32'bx;
`else
        main_write_index=0;aux_write_index=0;main_write_data=0;aux_write_data=0;
`endif
        if (reset) begin
            transfer_addr <= 0;
            smc_valid<=0;smc_done<=0;
            swap_active<=0;swap_write_phase<=0;swap_store<=0;swap_result<=0;
            transfer_writeback <= 0;
            r[15] <= RESET_PC;
            cpsr <= 32'h000000D3;rf_bank_next=3'd3;
            thumb <= 1'b0;
            data_cycle <= 1'b0;
            exec_pending <= 1'b0;exec_second <= 1'b0;load_finish <= 1'b0;load_swap_q <= 1'b0;beat_valid <= 1'b0;block_finish <= 1'b0;
            decode_pending<=0;d_word<=0;d_half<=0;d_hw<=0;d_dec_word<=0;d_idx<=0;d_idx_next=0;d_safe<=0;d_next<=0;pending_fetch_pc<=0;
            e_branch<=0;e_branch_cond<=0;
            instr_reg <= 32'b0;
`ifdef GBK_SAVESTATE
            fetched_read_indices<=0;fetched_overlap_safe<=0;
            fetched_rm_value<=0;fetched_rm_pc<=0;fetched_rn_value<=0;fetched_rs_value<=0;thumb_instr_q<=0;
            hz_rm<=0;hz_rn<=0;hz_rs<=0;e_dest_q<=0;e_may_write_q<=0;e_shift_redo_q<=0;
`endif
            debug_instr_reg <= 32'b0;
            debug_add_instr <= 32'b0;
            debug_add_input <= 32'b0;
            debug_add_result <= 32'b0;
            debug_add_event <= 1'b0;
            debug_data_instr <= 32'b0;
            load_rd <= 0;
            data_load <= 1'b0;
            data_byte <= 1'b0;
            data_half <= 1'b0;
            data_signed <= 1'b0;
            data_thumb <= 1'b0;
            data_pre <= 1'b1;
            data_writeback <= 1'b0;
            data_base_reg <= 4'b0;
            block_cycle <= 1'b0;
            block_load <= 1'b0;
            block_writeback <= 1'b0;
            block_thumb <= 1'b0;
            block_user_transfer<=0;block_restore_psr<=0;block_first_reg<=0;
            block_remaining <= 16'b0;
            block_count <= 0;
            block_reg_index <= 0;
            block_prime <= 1'b0;block_wdata_q <= 0;block_next_q <= 0;
            block_addr <= 0;
            block_base <= 0;
            block_final_base <= 0;
            block_base_reg <= 0;
            user_sp_bank <= 32'b0;
            user_lr_bank <= 32'b0;
            irq_sp_bank <= 32'b0;
            irq_lr_bank <= 32'b0;
            irq_spsr <= 32'b0;
            first_irq_entry_seen <= 1'b0;
            first_irq_return_seen <= 1'b0;
            debug_first_irq_entry_lr <= 32'b0;
            debug_first_irq_return_lr <= 32'b0;
            debug_first_irq_push_lr_addr <= 32'b0;
            debug_first_irq_push_lr_data <= 32'b0;
            debug_second_irq_push_lr_addr <= 32'b0;
            debug_second_irq_push_lr_data <= 32'b0;
            debug_first_irq_pop_lr_addr <= 32'b0;
            debug_first_irq_pop_lr_data <= 32'b0;
            debug_first_irq_vector_lr <= 32'b0;
            debug_first_irq_prologue_lr <= 32'b0;
            debug_first_irq_stack_passes <= 16'b0;
            first_irq_vector_seen <= 1'b0;
            first_irq_prologue_seen <= 1'b0;
            first_irq_push_seen <= 1'b0;
            first_irq_pop_seen <= 1'b0;
            second_irq_push_seen <= 1'b0;
            debug_first_irq_progress <= 32'b0;
            debug_first_irq_last_pc <= 32'b0;
            debug_first_irq_134_instr <= 32'b0;
            debug_first_irq_load_state <= 16'b0;
            debug_first_irq_load_data <= 32'b0;
            debug_first_irq_load_target <= 16'b0;
            debug_bios_sound_state <= 0;
            debug_execution_state <= 0;
            debug_irq_counts <= 0;
            last_exec_seen <= 1'b0;
            bad_jump_seen <= 1'b0;
            last_exec_pc <= 32'b0;
            last_exec_instr <= 32'b0;
            last_exec_lr <= 32'b0;
            last_exec_cpsr <= 32'b0;
            restart_cart_seen <= 0; debug_restart_valid <= 0;
            restart_read_addr <= 0; restart_read_data <= 0;
            debug_bad_source_pc <= 32'b0;
            debug_bad_source_instr <= 32'b0;
            debug_bad_target_pc <= 32'b0;
            debug_bad_source_lr <= 32'b0;
            debug_bad_source_cpsr <= 16'b0;
            debug_irq_callback_read_pc <= 32'b0;
            debug_irq_callback_read_data <= 32'b0;
            debug_irq_bx_target <= 32'b0;
            debug_irq_first_ewram_pc <= 32'b0;
            debug_irq_ewram_source_pc <= 32'b0;
            debug_irq_ewram_source_instr <= 32'b0;
            debug_irq_pending_bits <= 16'b0;
            first_irq_ewram_seen <= 1'b0;
            svc_sp_bank <= 32'b0;
            svc_lr_bank <= 32'b0;
            svc_spsr <= 32'b0;
            und_sp_bank<=0;und_lr_bank<=0;und_spsr<=0;
            fiq_sp_bank<=0;fiq_lr_bank<=0;fiq_spsr<=0;abt_sp_bank<=0;abt_lr_bank<=0;abt_spsr<=0;
`ifdef GBK_SAVESTATE
`else
            for(integer n=0;n<5;n=n+1)begin user_high_bank[n]<=0;fiq_high_bank[n]<=0;end
`endif
            irq_pending <= 1'b0;
            instr_fetch_pending <= 1'b0;
`ifdef GBK_SAVESTATE
        end else if(state_quiescent) begin
            // This path is unreachable while running or while a transaction
            // is outstanding. The image validator must authorize restore first.
            // Feed restores through the existing destination mux/write enables.
            // A second general-register write network wastes logic and routing.
            // R8-R14 go to the restored mode's slots: a restore writes CPSR
            // (word 16) before words 0-15 (see gba_state_machine_job).
            if(state_write && state_valid_now && state_addr<15)write_main_physical(rf_rd_physical,state_wdata);
            else if(state_write && state_valid_now) case(state_addr)
                6'd15:r[15]<=state_wdata;
                6'd16:begin cpsr<=state_wdata & PSR_BITS;rf_bank_next=bank_code(state_wdata[4:0]); end
                6'd17:begin thumb<=state_wdata[0];irq_pending<=state_wdata[1];end
                6'd22:svc_spsr<=state_wdata & PSR_BITS;
                6'd25:irq_spsr<=state_wdata & PSR_BITS;
                6'd28:und_spsr<=state_wdata & PSR_BITS;
                6'd31:fiq_spsr<=state_wdata & PSR_BITS;
                6'd34:abt_spsr<=state_wdata & PSR_BITS;
`ifndef GBK_STATE_SERIAL
                // The current mode's SP/LR came from words 13/14.
                6'd18,6'd19,6'd20,6'd21,6'd23,6'd24,6'd26,6'd27,6'd29,6'd30,6'd32,6'd33:
                    if(rf_rd_physical!=rf_sp_physical && rf_rd_physical!=rf_lr_physical)
                        write_main_physical(rf_rd_physical,state_wdata);
`endif
                // Only the inactive R8-R12 bank is restored from 35-44.
                6'd35,6'd36,6'd37,6'd38,6'd39:if(cpsr[4:0]==5'h11)write_main_physical(rf_rd_physical,state_wdata);
                6'd40,6'd41,6'd42,6'd43,6'd44:if(cpsr[4:0]!=5'h11)write_main_physical(rf_rd_physical,state_wdata);
                default:begin end
            endcase
`ifdef GBK_STATE_SERIAL
            // Banked SP/LR rings rotate their slot one bit per shift. A
            // restore leaves the current mode's slots to words 13/14.
            if(state_ring_rotate)
                write_main_physical(rf_rd_physical,{state_restore ? state_wdata[0] : rf_rd_value[0],rf_rd_value[31:1]});
`endif
`endif
        end else if(!halted) begin
            if(!data_cycle)smc_done<=0;
            if(exec_pending) begin
                transfer_addr <= thumb || instr[24] ? alu_result : `GBK_RF_RAW_RN;
                // Words of the next two instructions after this one.
                smc_w1<=r[15][9:2]+(thumb ? {7'd0,r[15][1]} : 8'd1);
                smc_w2<=r[15][9:2]+(thumb ? 8'd1 : 8'd2);
                transfer_writeback <= alu_result;
            end
            // One-cycle pulse used by the bus diagnostics.  The sticky
            // operand/result registers remain useful after the pulse.
            debug_add_event <= 1'b0;
            // Sample the loop operands at the instruction that clears the
            // second PCM buffer, rather than at an unrelated video boundary.
            if (exec_pending && thumb && r[15] == 32'h00001e9c)
                debug_bios_sound_state <= {
                    debug_bios_sound_state[159:128] + 32'd1,
                    rf_sp_value, rf_view[8], rf_view[6], rf_view[1]};
            if (exec_pending) begin
                debug_execution_state <= {r[15],
                    thumb ? {16'b0, thumb_instr} : instr_reg,
                    cpsr, rf_view[0], rf_view[1], rf_view[2]};
                last_exec_seen <= 1'b1;
                last_exec_pc <= r[15];
                last_exec_instr <= thumb ? {16'b0, thumb_instr} : instr_reg;
                last_exec_lr <= rf_lr_value;
                last_exec_cpsr <= cpsr;
                if(r[15][31:24]>=8'h08 && r[15][31:24]<=8'h0d) restart_cart_seen <= 1;
            end
            if(bus_valid && bus_ready && !bus_write && (data_cycle || block_cycle)) begin
                restart_read_addr <= bus_addr; restart_read_data <= bus_rdata;
            end
            if(restart_cart_seen && r[15]==0 && !debug_restart_valid) begin
                debug_restart_valid <= 1;
            end
            // Retain the first invalid control-flow transition.  The BIOS
            // occupies only 00000000-00003FFF.  These BIOS spans are Thumb
            // routines used by the IRQ dispatcher; ARM-state execution in
            // them is already wrong even before the PC leaves the BIOS.
            if (!bad_jump_seen && last_exec_seen &&
                ((cpsr[4:0] == 5'h12 && !thumb &&
                  ((r[15] >= 32'h000009c2 && r[15] < 32'h00000aac) ||
                   (r[15] >= 32'h0000210c && r[15] < 32'h00002140) ||
                   (r[15] >= 32'h00002d70 && r[15] < 32'h00002d90))) ||
                 !(r[15] < 32'h00004000 || r[15][31:24] == 8'h02 ||
                   r[15][31:24] == 8'h03 ||
                   (r[15][31:24] >= 8'h08 && r[15][31:24] <= 8'h0d)))) begin
                bad_jump_seen <= 1'b1;
                debug_bad_source_pc <= last_exec_pc;
                debug_bad_source_instr <= last_exec_instr;
                debug_bad_target_pc <= r[15];
                debug_bad_source_lr <= last_exec_lr;
                debug_bad_source_cpsr <= last_exec_cpsr[15:0];
            end
            if (first_irq_entry_seen && !first_irq_return_seen &&
                data_cycle && bus_ready && cpsr[4:0] == 5'h12 &&
                (r[15] == 32'h00000310 || r[15] == 32'h00000318)) begin
                debug_irq_callback_read_pc <= r[15];
                debug_irq_callback_read_data <= bus_rdata;
            end
            if (first_irq_entry_seen && !first_irq_return_seen &&
                exec_pending && r[15] == 32'h00000324 && cpsr[4:0] == 5'h12) begin
                debug_irq_bx_target <= r[0];
                debug_irq_pending_bits <= r[2][15:0];
            end
            if (first_irq_entry_seen && !first_irq_return_seen &&
                !first_irq_ewram_seen && cpsr[4:0] == 5'h12 &&
                r[15][31:24] == 8'h02) begin
                first_irq_ewram_seen <= 1'b1;
                debug_irq_first_ewram_pc <= r[15];
                debug_irq_ewram_source_pc <= last_exec_pc;
                debug_irq_ewram_source_instr <= last_exec_instr;
            end
            if (first_irq_entry_seen && !first_irq_return_seen &&
                block_cycle && bus_ready && block_reg_index == 4'd14) begin
                if (r[15] == 32'h00000128 && !block_load) begin
                    debug_first_irq_stack_passes[7:0] <=
                        debug_first_irq_stack_passes[7:0] + 8'd1;
                    if (!first_irq_push_seen) begin
                        first_irq_push_seen <= 1'b1;
                        debug_first_irq_push_lr_addr <= bus_addr;
                        debug_first_irq_push_lr_data <= bus_wdata;
                    end else if (!second_irq_push_seen) begin
                        second_irq_push_seen <= 1'b1;
                        debug_second_irq_push_lr_addr <= bus_addr;
                        debug_second_irq_push_lr_data <= bus_wdata;
                    end
                end
                if (r[15] == 32'h00000138 && block_load) begin
                    debug_first_irq_stack_passes[15:8] <=
                        debug_first_irq_stack_passes[15:8] + 8'd1;
                    if (!first_irq_pop_seen) begin
                        first_irq_pop_seen <= 1'b1;
                        debug_first_irq_pop_lr_addr <= bus_addr;
                        debug_first_irq_pop_lr_data <= bus_rdata;
                    end
                end
            end
            // Sticky checkpoints from the IRQ vector through the BIOS
            // dispatcher and its Thumb callback.  These remain visible even
            // if execution later runs into an unmapped address.
            if (first_irq_entry_seen && !first_irq_return_seen && exec_pending) begin
                if (r[15] == 32'h00000018) begin
                    debug_first_irq_progress[0] <= 1'b1;
                    if (!first_irq_vector_seen) begin
                        first_irq_vector_seen <= 1'b1;
                        debug_first_irq_vector_lr <= rf_lr_value;
                    end
                end
                if (r[15] == 32'h00000128) begin
                    debug_first_irq_progress[1] <= 1'b1;
                    if (!first_irq_prologue_seen) begin
                        first_irq_prologue_seen <= 1'b1;
                        debug_first_irq_prologue_lr <= rf_lr_value;
                    end
                end
                if (r[15] == 32'h00000134) begin
                    debug_first_irq_progress[2] <= 1'b1;
                    debug_first_irq_134_instr <= instr_reg;
                end
                if (r[15] == 32'h00000300) begin
                    debug_first_irq_progress[3] <= 1'b1;
                    if (instr_reg == 32'hE3A03301)
                        debug_first_irq_progress[8] <= 1'b1;
                end
                if (r[15] == 32'h00000324) begin
                    debug_first_irq_progress[4] <= 1'b1;
                    if (instr_reg == 32'hE12FFF10)
                        debug_first_irq_progress[9] <= 1'b1;
                end
                if (r[15] == 32'h0000210C) begin
                    debug_first_irq_progress[5] <= 1'b1;
                    if (thumb)
                        debug_first_irq_progress[10] <= 1'b1;
                end
                if (r[15] == 32'h00000138) begin
                    debug_first_irq_progress[6] <= 1'b1;
                    if (!thumb)
                        debug_first_irq_progress[11] <= 1'b1;
                end
                if (r[15] == 32'h0000013C) begin
                    debug_first_irq_progress[7] <= 1'b1;
                    if (!thumb)
                        debug_first_irq_progress[12] <= 1'b1;
                end
                if (r[15][31:14] == 18'b0)
                    debug_first_irq_last_pc <= r[15];
            end
            if (first_irq_entry_seen && !first_irq_return_seen &&
                data_cycle && bus_ready && r[15] == 32'h00000134) begin
                debug_first_irq_progress[13] <= 1'b1;
                if (data_load && load_rd == 4'hF)
                    debug_first_irq_progress[14] <= 1'b1;
                if (bus_rdata == 32'h00000300)
                    debug_first_irq_progress[15] <= 1'b1;
                debug_first_irq_load_state <= {7'b0, instr_fetch_pending,
                                               irq_pending, thumb, block_cycle,
                                               load_rd, data_load};
                debug_first_irq_load_data <= bus_rdata;
                debug_first_irq_load_target <= {bus_rdata[15:2], 2'b00};
            end
            if (first_irq_entry_seen && !first_irq_return_seen &&
                !data_cycle && !block_cycle && !exec_pending &&
                r[15] == 32'h00000300 && bus_valid && !bus_write) begin
                debug_first_irq_progress[16] <= 1'b1;
                if (bus_ready)
                    debug_first_irq_progress[17] <= 1'b1;
            end
            // Latch rather than immediately vectoring.  If a fetch began on
            // the same edge as the IRQ, the bus must finish that transaction
            // before its response can be safely discarded.
            if (irq_q && !cpsr[7])
                irq_pending <= 1'b1;
            if (!data_cycle && !block_cycle &&
                !irq_pending && bus_valid && !bus_ready) begin
                instr_fetch_pending <= 1'b1;pending_fetch_pc <= fetch_pc;
            end

            // Execution is selected from registered state only: a pending
            // instruction never coexists with a data, block, swap or load
            // completion, IRQ entry or fetch completion (checked in simulation).
            if (beat_valid) begin
                beat_valid <= 1'b0;
                if (beat_index != 4'hF) begin
                    if (beat_user) write_user_register(beat_index,beat_data);
                    else write_main(beat_index,beat_data);
                end
            end
`ifdef GBK_SHARED_ARM_SHIFT
            if (exec_pending && e_shift_redo_q) begin
                // Redo clock: shift the operand written by the previous
                // instruction (now in write-back), then execute next clock.
                e_shift_redo_q <= 1'b0;
                {e_shift_rrx,e_shift_cflag,e_shift_carry,e_shift_value} <= d_preshift;
            end else
`endif
            if (exec_pending && !exec_second && execute_two_clock) begin
                exec_second <= 1'b1;
            end else if (exec_pending && thumb && thumb_undefined) begin
                take_undefined();
            end else if (exec_pending && thumb) begin
            exec_pending <= 1'b0;exec_second <= 1'b0;
            debug_instr_reg <= {16'b0, thumb_instr};
            if (thumb_instr[15:11] == 5'b11000 || thumb_instr[15:11] == 5'b11001) begin
                block_cycle <= 1'b1;block_prime <= !thumb_instr[11];
                block_load <= thumb_instr[11];
                block_writeback <= !thumb_instr[11] || !thumb_instr[{1'b0,thumb_instr[10:8]}];
                block_thumb <= 1'b1;
                block_user_transfer<=0;block_restore_psr<=0;
                block_remaining <= thumb_instr[7:0]==0 ? 16'h8000 : {8'b0, thumb_instr[7:0]};
                block_first_reg<=first_reg(thumb_instr[7:0]==0 ? 16'h8000 : {8'b0,thumb_instr[7:0]});
                block_count <= count_regs({8'b0, thumb_instr[7:0]});
                block_reg_index <= first_reg(thumb_instr[7:0]==0 ? 16'h8000 : {8'b0, thumb_instr[7:0]});block_next_q <= first_reg((thumb_instr[7:0]==0 ? 16'h8000 : {8'b0, thumb_instr[7:0]}) & ((thumb_instr[7:0]==0 ? 16'h8000 : {8'b0, thumb_instr[7:0]}) - 16'd1));
                block_base <= `GBK_RF_THUMB_IMM;
                block_base_reg <= {1'b0, thumb_instr[10:8]};
                block_final_base <= `GBK_RF_THUMB_IMM +
                                    (count_regs({8'b0, thumb_instr[7:0]}) * 4);
                block_addr <= `GBK_RF_THUMB_IMM;
            end else if (thumb_instr[15:12] == 4'b1011 &&
                (thumb_instr[11:9] == 3'b010 || thumb_instr[11:9] == 3'b110)) begin
                block_cycle <= 1'b1;block_prime <= !thumb_instr[11];
                block_load <= thumb_instr[11];
                block_writeback <= 1'b1;
                block_thumb <= 1'b1;
                block_user_transfer<=0;block_restore_psr<=0;
                block_remaining <= thumb_block_list==0 ? 16'h8000 : thumb_block_list;
                block_first_reg<=first_reg(thumb_block_list==0 ? 16'h8000 : thumb_block_list);
                block_count <= count_regs(thumb_block_list);
                block_reg_index <= first_reg(thumb_block_list==0 ? 16'h8000 : thumb_block_list);block_next_q <= first_reg((thumb_block_list==0 ? 16'h8000 : thumb_block_list) & ((thumb_block_list==0 ? 16'h8000 : thumb_block_list) - 16'd1));
                block_base <= rf_sp_value;
                block_base_reg <= 4'd13;
                block_final_base <= thumb_instr[11]
                    ? rf_sp_value + (count_regs(thumb_block_list) * 4)
                    : rf_sp_value - (count_regs(thumb_block_list) * 4);
                block_addr <= thumb_instr[11]
                    ? rf_sp_value
                    : rf_sp_value - (count_regs(thumb_block_list) * 4);
            end else if (thumb_instr[15:12] == 4'b0101 ||
                thumb_instr[15:13] == 3'b011 ||
                thumb_instr[15:12] == 4'b1000 ||
                thumb_instr[15:12] == 4'b1001 ||
                thumb_instr[15:11] == 5'b01001) begin
                // Latch the instruction when the data cycle is launched;
                // the memory response may arrive several clocks later.
                debug_data_instr <= {16'b0, thumb_instr};
                data_cycle <= 1'b1;
                store_data_q <= arm_rm_value;
                data_load <= (thumb_instr[15:12] == 4'b0101) ?
                             (thumb_instr[11:9] >= 3'b011) :
                             (thumb_instr[15:13] == 3'b011) ? thumb_instr[11] :
                             (thumb_instr[15:12] == 4'b1000) ? thumb_instr[11] :
                             (thumb_instr[15:12] == 4'b1001) ? thumb_instr[11] : 1'b1;
                data_byte <= (thumb_instr[15:12] == 4'b0101) ?
                             (thumb_instr[11:9] == 3'b010 ||
                              thumb_instr[11:9] == 3'b011 ||
                              thumb_instr[11:9] == 3'b110) :
                             (thumb_instr[15:13] == 3'b011) ? thumb_instr[12] : 1'b0;
                data_half <= (thumb_instr[15:12] == 4'b0101) ?
                             (thumb_instr[11:9] == 3'b001 ||
                              thumb_instr[11:9] == 3'b101 ||
                              thumb_instr[11:9] == 3'b111) :
                             (thumb_instr[15:12] == 4'b1000);
                data_signed <= (thumb_instr[15:12] == 4'b0101) ?
                               (thumb_instr[11:9] == 3'b011 ||
                                thumb_instr[11:9] == 3'b111) : 1'b0;
                data_thumb <= 1'b1;
                data_pre <= 1'b1;
                data_writeback <= 1'b0;
                data_base_reg <= (thumb_instr[15:12] == 4'b1001) ? 4'd13 :
                                 (thumb_instr[15:11] == 5'b01001) ? 4'd15 :
                                 (thumb_instr[15:12] == 4'b0101) ? {1'b0, thumb_instr[5:3]} :
                                 {1'b0, thumb_instr[5:3]};
                // PC-relative LDR and SP-relative LDR/STR encode Rd in
                // bits 10:8; bits 2:0 belong to the immediate offset.
                // The latter is used for both the load destination and the
                // store source via bus_wdata.
                load_rd <= (thumb_instr[15:11] == 5'b01001 ||
                            thumb_instr[15:12] == 4'b1001) ?
                           {1'b0, thumb_instr[10:8]} : thumb_instr[2:0];
            end else begin
                r[15] <= r[15] + 2;
            end
            if (thumb_instr[15:13] == 3'b000 && thumb_instr[12:11] != 2'b11) begin
                // Thumb format 1: LSL/LSR/ASR Rd,Rs,#imm5.
                write_main(thumb_instr[2:0],thumb_shift_result);
`ifdef GBK_SHARED_ARM_SHIFT
                cpsr[29] <= e_shift_cflag ? cpsr[29] : e_shift_carry;
                if (1'b0)
`endif
                case (thumb_instr[12:11])
                    2'b00: begin
                        cpsr[29] <= (thumb_instr[10:6] == 0) ? cpsr[29] :
                            `GBK_RF_THUMB_RS[32-thumb_instr[10:6]];
                    end
                    2'b01: begin
                        cpsr[29] <= (thumb_instr[10:6] == 0) ?
                            `GBK_RF_THUMB_RS[31] : `GBK_RF_THUMB_RS[thumb_instr[10:6]-1];
                    end
                    default: begin
                        cpsr[29] <= (thumb_instr[10:6] == 0) ?
                            `GBK_RF_THUMB_RS[31] : `GBK_RF_THUMB_RS[thumb_instr[10:6]-1];
                    end
                endcase
                cpsr[31] <= thumb_shift_result[31];
                cpsr[30] <= (thumb_shift_result == 0);
            end else if (thumb_instr[15:13] == 3'b000 && thumb_instr[12:11] == 2'b11) begin
                // Thumb format 2: ADD/SUB register or small immediate.
                debug_add_instr <= {16'b0, thumb_instr};
                debug_add_input <= `GBK_RF_THUMB_RS;
                debug_add_event <= (thumb_instr == 16'h1C92);
                if (thumb_instr[9]) begin
                    if (thumb_instr[10]) begin
                        write_main(thumb_instr[2:0],`GBK_RF_THUMB_RS -
                                                {29'b0, thumb_instr[8:6]});
                        debug_add_result <= `GBK_RF_THUMB_RS -
                                            {29'b0, thumb_instr[8:6]};
                        cpsr[31] <= ((`GBK_RF_THUMB_RS -
                                      {29'b0, thumb_instr[8:6]}) & 32'h80000000) != 0;
                        cpsr[30] <= (`GBK_RF_THUMB_RS -
                                     {29'b0, thumb_instr[8:6]}) == 0;
                        cpsr[29] <= `GBK_RF_THUMB_RS >= {29'b0, thumb_instr[8:6]};
                        cpsr[28] <= (`GBK_RF_THUMB_RS[31] != 1'b0) &&
                                    ((((`GBK_RF_THUMB_RS -
                                        {29'b0, thumb_instr[8:6]}) & 32'h80000000) != 0) !=
                                     `GBK_RF_THUMB_RS[31]);
                    end else begin
                        write_main(thumb_instr[2:0],`GBK_RF_THUMB_RS -
                                                `GBK_RF_THUMB_RO);
                        debug_add_result <= `GBK_RF_THUMB_RS - `GBK_RF_THUMB_RO;
                        cpsr[31] <= ((`GBK_RF_THUMB_RS -
                                      `GBK_RF_THUMB_RO) & 32'h80000000) != 0;
                        cpsr[30] <= (`GBK_RF_THUMB_RS - `GBK_RF_THUMB_RO) == 0;
                        cpsr[29] <= `GBK_RF_THUMB_RS >= `GBK_RF_THUMB_RO;
                        cpsr[28] <= (`GBK_RF_THUMB_RS[31] != `GBK_RF_THUMB_RO[31]) &&
                                    ((((`GBK_RF_THUMB_RS - `GBK_RF_THUMB_RO) &
                                       32'h80000000) != 0) != `GBK_RF_THUMB_RS[31]);
                    end
                end else begin
                    if (thumb_instr[10]) begin
                        write_main(thumb_instr[2:0],`GBK_RF_THUMB_RS +
                                                {29'b0, thumb_instr[8:6]});
                        debug_add_result <= `GBK_RF_THUMB_RS +
                                            {29'b0, thumb_instr[8:6]};
                        cpsr[31] <= ((`GBK_RF_THUMB_RS +
                                      {29'b0, thumb_instr[8:6]}) & 32'h80000000) != 0;
                        cpsr[30] <= (`GBK_RF_THUMB_RS +
                                     {29'b0, thumb_instr[8:6]}) == 0;
                        cpsr[29] <= ({1'b0, `GBK_RF_THUMB_RS} +
                                     {1'b0, {29'b0, thumb_instr[8:6]}}) >= 33'h100000000;
                        cpsr[28] <= (`GBK_RF_THUMB_RS[31] == 1'b0) &&
                                    ((((`GBK_RF_THUMB_RS +
                                        {29'b0, thumb_instr[8:6]}) & 32'h80000000) != 0) !=
                                     `GBK_RF_THUMB_RS[31]);
                    end else begin
                        write_main(thumb_instr[2:0],`GBK_RF_THUMB_RS +
                                                `GBK_RF_THUMB_RO);
                        debug_add_result <= `GBK_RF_THUMB_RS + `GBK_RF_THUMB_RO;
                        cpsr[31] <= ((`GBK_RF_THUMB_RS +
                                      `GBK_RF_THUMB_RO) & 32'h80000000) != 0;
                        cpsr[30] <= (`GBK_RF_THUMB_RS + `GBK_RF_THUMB_RO) == 0;
                        cpsr[29] <= ({1'b0, `GBK_RF_THUMB_RS} +
                                     {1'b0, `GBK_RF_THUMB_RO}) >= 33'h100000000;
                        cpsr[28] <= (`GBK_RF_THUMB_RS[31] == `GBK_RF_THUMB_RO[31]) &&
                                    ((((`GBK_RF_THUMB_RS + `GBK_RF_THUMB_RO) &
                                       32'h80000000) != 0) != `GBK_RF_THUMB_RS[31]);
                    end
                end
            end else if (thumb_instr[15:11] == 5'b00100) begin
                // MOVS Rd,#imm8
                write_main(thumb_instr[10:8],{24'b0, thumb_instr[7:0]});
                cpsr[31] <= (thumb_instr[7:0] == 0) ? 1'b0 : 1'b0;
                cpsr[30] <= (thumb_instr[7:0] == 0);
            end else if (thumb_instr[15:10] == 6'b010000) begin
                if (thumb_instr[9:6] != 4'b1000 &&
                    thumb_instr[9:6] != 4'b1010 &&
                    thumb_instr[9:6] != 4'b1011)
                    write_main(thumb_instr[2:0],thumb_alu_result);
                cpsr[31] <= thumb_alu_result[31];
                cpsr[30] <= (thumb_alu_result == 0);
                if (thumb_instr[9:6] == 4'b0010 || thumb_instr[9:6] == 4'b0011 ||
                    thumb_instr[9:6] == 4'b0100 || thumb_instr[9:6] == 4'b0101 ||
                    thumb_instr[9:6] == 4'b0110 || thumb_instr[9:6] == 4'b0111 ||
                    thumb_instr[9:6] == 4'b1001 || thumb_instr[9:6] == 4'b1010 ||
                    thumb_instr[9:6] == 4'b1011)
                    cpsr[29] <= thumb_alu_carry;
                if (thumb_instr[9:6] == 4'b0101 || thumb_instr[9:6] == 4'b0110 ||
                    thumb_instr[9:6] == 4'b1001 || thumb_instr[9:6] == 4'b1010 ||
                    thumb_instr[9:6] == 4'b1011)
                    cpsr[28] <= thumb_alu_overflow;
            end else if (thumb_instr[15:10] == 6'b010001 && thumb_instr[9:8] == 2'b10) begin
                write_main(thumb_rd_idx,thumb_high_rs_value);
                if (thumb_rd_idx == 4'hF) begin
                    // MOV PC,Rm is a Thumb-state branch, not BX.  An even
                    // target must not clear CPSR.T (the BIOS uses this).
                    r[15] <= {thumb_high_rs_value[31:1], 1'b0};
                end else
                    r[15] <= r[15] + 2;
            end else if (thumb_instr[15:10] == 6'b010001 && thumb_instr[9:8] == 2'b01) begin
                cpsr[31] <= ((thumb_high_rd_value - thumb_high_rs_value) & 32'h80000000) != 0;
                cpsr[30] <= (thumb_high_rd_value == thumb_high_rs_value);
                cpsr[29] <= thumb_high_rd_value >= thumb_high_rs_value;
                cpsr[28] <= (thumb_high_rd_value[31] != thumb_high_rs_value[31]) &&
                            ((((thumb_high_rd_value - thumb_high_rs_value) & 32'h80000000) != 0) != thumb_high_rd_value[31]);
                r[15] <= r[15] + 2;
            end else if (thumb_instr[15:10] == 6'b010001 && thumb_instr[9:8] == 2'b00) begin
                if (thumb_rd_idx == 4'hF) begin
                    r[15] <= (thumb_high_rd_value + thumb_high_rs_value) & 32'hfffffffe;
                    // Like MOV PC,Rm, ADD PC,Rm does not exchange state.
                end else begin
                    write_main(thumb_rd_idx,thumb_high_rd_value + thumb_high_rs_value);
                    r[15] <= r[15] + 2;
                end
            end else if (thumb_instr[15:10] == 6'b010001 && thumb_instr[9:8] == 2'b11) begin
                thumb <= thumb_high_rs_value[0];
                cpsr[5] <= thumb_high_rs_value[0];
                r[15] <= {thumb_high_rs_value[31:1], 1'b0};
            end else if (thumb_instr[15:11] == 5'b00110) begin
                // ADDS Rd,#imm8
                write_main(thumb_instr[10:8],`GBK_RF_THUMB_IMM + {24'b0, thumb_instr[7:0]});
                cpsr[31] <= ((`GBK_RF_THUMB_IMM + {24'b0, thumb_instr[7:0]}) & 32'h80000000) != 0;
                cpsr[30] <= (`GBK_RF_THUMB_IMM + {24'b0, thumb_instr[7:0]}) == 0;
                cpsr[29] <= ({1'b0, `GBK_RF_THUMB_IMM} + {25'b0, thumb_instr[7:0]}) >= 33'h100000000;
                cpsr[28] <= (`GBK_RF_THUMB_IMM[31] == 1'b0) &&
                            (((`GBK_RF_THUMB_IMM + {24'b0, thumb_instr[7:0]}) & 32'h80000000) != 0);
            end else if (thumb_instr[15:11] == 5'b00111) begin
                // SUBS Rd,#imm8
                write_main(thumb_instr[10:8],`GBK_RF_THUMB_IMM - {24'b0, thumb_instr[7:0]});
                cpsr[31] <= ((`GBK_RF_THUMB_IMM - {24'b0, thumb_instr[7:0]}) & 32'h80000000) != 0;
                cpsr[30] <= (`GBK_RF_THUMB_IMM - {24'b0, thumb_instr[7:0]}) == 0;
                cpsr[29] <= `GBK_RF_THUMB_IMM >= {24'b0, thumb_instr[7:0]};
                cpsr[28] <= (`GBK_RF_THUMB_IMM[31] != 1'b0) &&
                            (((`GBK_RF_THUMB_IMM - {24'b0, thumb_instr[7:0]}) & 32'h80000000) == 0);
            end else if (thumb_instr[15:11] == 5'b00101) begin
                // CMP Rd,#imm8
                cpsr[31] <= ((`GBK_RF_THUMB_IMM - {24'b0, thumb_instr[7:0]}) & 32'h80000000) != 0;
                cpsr[30] <= (`GBK_RF_THUMB_IMM - {24'b0, thumb_instr[7:0]}) == 0;
                cpsr[29] <= `GBK_RF_THUMB_IMM >= {24'b0, thumb_instr[7:0]};
                cpsr[28] <= (`GBK_RF_THUMB_IMM[31] != 1'b0) &&
                            (((`GBK_RF_THUMB_IMM - {24'b0, thumb_instr[7:0]}) & 32'h80000000) == 0);
            end else if (thumb_instr[15:11] == 5'b10100) begin
                // ADD Rd,PC,#imm8*4 (ADR). Thumb PC reads as current+4,
                // aligned to a word boundary.
                write_main(thumb_instr[10:8],{((r[15] + 32'd4) >> 2), 2'b00} +
                    {22'b0, thumb_instr[7:0], 2'b00});
            end else if (thumb_instr[15:11] == 5'b10101) begin
                // ADD Rd,SP,#imm8*4.
                write_main(thumb_instr[10:8],rf_sp_value +
                    {22'b0, thumb_instr[7:0], 2'b00});
            end else if (thumb_instr[15:7] == 9'b101100000) begin
                // ADD SP,#imm7*4.
                write_main(4'd13,rf_sp_value + {23'b0, thumb_instr[6:0], 2'b00});
            end else if (thumb_instr[15:7] == 9'b101100001) begin
                // SUB SP,#imm7*4.
                write_main(4'd13,rf_sp_value - {23'b0, thumb_instr[6:0], 2'b00});
            end else if (thumb_instr[15:8] == 8'hDF) begin
                // Thumb SWI enters the ARM SVC vector at 00000008.
                svc_spsr <= cpsr;
                save_bank(rf_sp_value,rf_lr_value);
                restore_bank(5'h13,rf_sp_value,rf_lr_value,1'b0);
                switch_high_regs(5'h13); write_main_physical(5'd25,r[15] + 2);
                r[15] <= 32'h00000008;
                cpsr[4:0] <= 5'h13;rf_bank_next=3'd3;
                cpsr[5] <= 1'b0;
                cpsr[7] <= 1'b1;
                thumb <= 1'b0;
            end else if (thumb_instr[15:11] == 5'b11100) begin
                // Unconditional B with signed 11-bit halfword offset.
                r[15] <= r[15] + 4 + {{20{thumb_instr[10]}}, thumb_instr[10:0], 1'b0};
            end else if (thumb_instr[15:11] == 5'b11110) begin
                // BL's first half writes the architectural LR. IRQ entry
                // banks it, so a callback's BL cannot destroy this target.
                write_main(4'd14,r[15] + 4 + {{9{thumb_instr[10]}}, thumb_instr[10:0], 12'b0});
                r[15] <= r[15] + 2;
            end else if (thumb_instr[15:11] == 5'b11111) begin
                // Second half completes the target and writes the return LR.
                write_main(4'd14,(r[15] + 2) | 32'b1);
                r[15] <= rf_lr_value + {thumb_instr[10:0], 1'b0};
            end else if (thumb_instr[15:12] == 4'b1101 && thumb_instr[11:8] != 4'hF) begin
                if (condition_pass(thumb_instr[11:8], cpsr))
                    r[15] <= r[15] + 4 + {{23{thumb_instr[7]}}, thumb_instr[7:0], 1'b0};
            end
        end else if (exec_pending && !thumb) begin
            exec_pending <= 1'b0;exec_second <= 1'b0;
            debug_instr_reg <= instr;
            if (condition_pass(instr[31:28], cpsr)) begin
                if(arm_undefined) begin
                    take_undefined();
                end else if(privileged_bank && instr[27:26]==0 && instr[20] && rd==15 &&
                    (instr[25] || !instr[4] || !instr[7]) && (instr[24:21]<8 || instr[24:21]>11))begin
                    return_exception(alu_result,rf_sp_value,rf_lr_value);
                end else if (instr[27:24] == 4'b1111) begin
                    // ARM SWI enters SVC mode and vectors through 00000008.
                    svc_spsr <= cpsr;
                    save_bank(rf_sp_value,rf_lr_value);
                    restore_bank(5'h13,rf_sp_value,rf_lr_value,1'b0);
                    switch_high_regs(5'h13); write_main_physical(5'd25,r[15] + 4);
                    r[15] <= 32'h00000008;
                    cpsr[4:0] <= 5'h13;rf_bank_next=3'd3;
                    cpsr[5] <= 1'b0;
                    cpsr[7] <= 1'b1;
                    thumb <= 1'b0;
                end else if (instr[27:23] == 5'b00010 && instr[21:20] == 2'b00 &&
                    instr[19:16] == 4'hF && instr[11:0] == 12'b0) begin
                    // Bit 22 selects the saved status for the current exception.
                    write_main(rd,instr[22] ? current_spsr : cpsr);
                    r[15] <= r[15] + 4;
                end else if (instr[27:23] == 5'b00010 && instr[21:20] == 2'b10 &&
                             instr[15:12] == 4'hF && instr[11:4] == 8'b0) begin
                    // MSR CPSR_<fieldmask>,Rm.  The field mask is in
                    // bits 19:16; Rd is fixed to 1111 in bits 15:12.
                    if(instr[22])begin
                        case(cpsr[4:0])
                            5'h12:irq_spsr<=updated_spsr;
                            5'h13:svc_spsr<=updated_spsr;
                            5'h1b:und_spsr<=updated_spsr;
                            5'h11:fiq_spsr<=updated_spsr;
                            5'h17:abt_spsr<=updated_spsr;
                            default:begin end
                        endcase
                    end else begin
                    if (instr[19])
                        cpsr[31:28] <= `GBK_RF_RAW_RM[31:28];
                    if (instr[16] && cpsr[4:0]!=5'h10) begin
                        if (`GBK_RF_RAW_RM[4:0] != cpsr[4:0]) begin
                            save_bank(rf_sp_value,rf_lr_value);
                            restore_bank(`GBK_RF_RAW_RM[4:0],rf_sp_value,rf_lr_value,1'b1);
                    switch_high_regs(`GBK_RF_RAW_RM[4:0]);
                        end
                        cpsr[7:0] <= `GBK_RF_RAW_RM[7:0];rf_bank_next=bank_code(`GBK_RF_RAW_RM[4:0]);
                        thumb <= `GBK_RF_RAW_RM[5];
                    end
                    end
                    r[15] <= r[15] + 4;
                end else if (instr[27:25] == 3'b001 &&
                             {instr[24:23],instr[21:20]} == 4'b1010 &&
                             instr[15:12] == 4'hF) begin
                    // MSR CPSR_<fieldmask>,#rotated_imm.
                    if(instr[22])begin
                        case(cpsr[4:0])
                            5'h12:irq_spsr<=updated_spsr;
                            5'h13:svc_spsr<=updated_spsr;
                            5'h1b:und_spsr<=updated_spsr;
                            5'h11:fiq_spsr<=updated_spsr;
                            5'h17:abt_spsr<=updated_spsr;
                            default:begin end
                        endcase
                    end else begin
                    if (instr[19])
                        cpsr[31:28] <= msr_immediate[31:28];
                    if (instr[16] && cpsr[4:0]!=5'h10) begin
                        if (msr_immediate[4:0] != cpsr[4:0]) begin
                            save_bank(rf_sp_value,rf_lr_value);
                            restore_bank(msr_immediate[4:0],rf_sp_value,rf_lr_value,1'b1);
                    switch_high_regs(msr_immediate[4:0]);
                        end
                        cpsr[7:0] <= msr_immediate[7:0];rf_bank_next=bank_code(msr_immediate[4:0]);
                        thumb <= msr_immediate[5];
                    end
                    end
                    r[15] <= r[15] + 4;
                end else if (instr[27:4] == 24'h12FFF1) begin
                    thumb <= `GBK_RF_RAW_RM[0];
                    cpsr[5] <= `GBK_RF_RAW_RM[0];
                    r[15] <= {`GBK_RF_RAW_RM[31:1], 1'b0};
                end else if ((instr & 32'h0fb00ff0)==32'h01000090) begin
                    swap_active<=1;swap_write_phase<=0;data_cycle<=1;data_load<=1;
                    data_byte<=instr[22];data_half<=0;data_signed<=0;
                    data_thumb<=0;data_writeback<=0;load_rd<=rd;
                    transfer_addr<=`GBK_RF_RAW_RN;
                    swap_store<=instr[22] ? {24'd0,`GBK_RF_RAW_RM[7:0]} : `GBK_RF_RAW_RM;
                end else if (instr[27:25] == 3'b100) begin
                    block_cycle <= 1'b1;block_prime <= !instr[20];
                    block_load <= instr[20];
                    block_writeback <= instr[21] && !(instr[20] && instr[instr[19:16]]);
                    block_thumb <= 1'b0;
                    block_user_transfer<=instr[22] && !(instr[20] && (instr[15] || instr[15:0]==0));
                    block_restore_psr<=instr[22] && instr[20] && (instr[15] || instr[15:0]==0) && privileged_bank;
                    block_remaining <= instr[15:0]==0 ? 16'h8000 : instr[15:0];
                    block_first_reg<=first_reg(instr[15:0]==0 ? 16'h8000 : instr[15:0]);
                    block_count <= count_regs(instr[15:0]);
                    block_reg_index <= first_reg(instr[15:0]==0 ? 16'h8000 : instr[15:0]);block_next_q <= first_reg((instr[15:0]==0 ? 16'h8000 : instr[15:0]) & ((instr[15:0]==0 ? 16'h8000 : instr[15:0]) - 16'd1));
                    block_base <= `GBK_RF_RAW_RN;
                    block_base_reg <= instr[19:16];
                    block_final_base <= instr[23]
                        ? `GBK_RF_RAW_RN + (count_regs(instr[15:0]) * 4)
                        : `GBK_RF_RAW_RN - (count_regs(instr[15:0]) * 4);
                    block_addr <= block_start(`GBK_RF_RAW_RN, instr[15:0], instr[24], instr[23]);
                end else if (instr[27:23] == 5'b00001 && instr[7:4] == 4'b1001) begin
                    // ARM long multiply family.  RdLo is bits 15:12 and
                    // RdHi is bits 19:16; A selects accumulate and U selects
                    // signed operands.
                    write_main(instr[15:12],long_multiply_result[31:0]);
                    write_aux(instr[19:16],long_multiply_result[63:32]);
                    if (instr[20]) begin
                        cpsr[31] <= long_multiply_result[63];
`ifdef GBK_SAVESTATE
                        cpsr[30] <= long_multiply_zero;
`else
                        cpsr[30] <= (long_multiply_result == 0);
`endif
                    end
                    r[15] <= r[15] + 4;
                end else if (instr[27:22] == 6'b000000 && instr[7:4] == 4'b1001) begin
                    // MUL/MLA use Rd in bits 19:16 and Rn in bits 15:12.
                    write_main(instr[19:16],multiply_result);
                    if (instr[20]) begin
                        cpsr[31] <= multiply_result[31];
                        cpsr[30] <= (multiply_result == 0);
                    end
                    r[15] <= r[15] + 4;
                end else if (instr[27:25] == 3'b000 &&
                             (instr[7:4] == 4'b1011 || instr[7:4] == 4'b1101 ||
                              instr[7:4] == 4'b1111)) begin
                    debug_data_instr <= instr;
                    data_cycle <= 1'b1;
                    load_rd <= rd;
                    store_data_q <= store_value;
                    data_load <= instr[20];
                    data_byte <= instr[7:4] == 4'b1101;
                    data_half <= (instr[7:4] == 4'b1011) || (instr[7:4] == 4'b1111);
                    data_signed <= (instr[7:4] == 4'b1101) || (instr[7:4] == 4'b1111);
                    data_thumb <= 1'b0;
                    data_pre <= instr[24];
                    // A load into its own base register keeps the loaded value.
                    data_writeback <= (!instr[24] || instr[21]) && !(instr[20] && instr[19:16]==instr[15:12]);
                    // Timed stores write the base back at execute: nothing
                    // runs before the data cycle, whose address and data are
                    // registered. Base PC keeps the completion-time order.
                    if(TIMED_EXECUTION && !instr[20] && (!instr[24] || instr[21]) && instr[19:16]!=4'hf)begin
                        write_aux(instr[19:16],alu_result);data_writeback <= 1'b0;
                    end
                    data_base_reg <= instr[19:16];
                end else if (instr[27:26] == 2'b00) begin
                    r[15] <= r[15] + 4;
                    if (instr[24:21] < 8 || instr[24:21] > 11) begin
                        // A data-processing write to PC branches in ARM state.
                        // Privileged writes with S set use return_exception above.
                        if (rd == 15) r[15] <= {alu_result[31:2],2'b00};
                        else write_main(rd,alu_result);
                    end
                    if (instr[20] || instr[24:21] == 4'b1010 ||
                        instr[24:21] == 4'b1000 || instr[24:21] == 4'b1001 ||
                        instr[24:21] == 4'b1011) begin
                        cpsr[31] <= alu_result[31];
                        cpsr[30] <= (alu_result == 0);
                        cpsr[29] <= alu_carry;
                        if (instr[24:21] == 4'b0010 || instr[24:21] == 4'b0011 ||
                            instr[24:21] == 4'b0100 || instr[24:21] == 4'b0101 ||
                            instr[24:21] == 4'b0110 || instr[24:21] == 4'b0111 ||
                            instr[24:21] == 4'b1010 || instr[24:21] == 4'b1011)
                            cpsr[28] <= alu_overflow;
                    end
                end else if (instr[27:26] == 2'b01) begin
                    debug_data_instr <= instr;
                    data_cycle <= 1'b1;
                    load_rd <= rd;
                    store_data_q <= store_value;
                    data_load <= instr[20];
                    data_byte <= instr[22];
                    data_half <= 1'b0;
                    data_signed <= 1'b0;
                    data_thumb <= 1'b0;
                    data_pre <= instr[24];
                    // A load into its own base register keeps the loaded value.
                    data_writeback <= (!instr[24] || instr[21]) && !(instr[20] && instr[19:16]==instr[15:12]);
                    // Timed stores write the base back at execute: nothing
                    // runs before the data cycle, whose address and data are
                    // registered. Base PC keeps the completion-time order.
                    if(TIMED_EXECUTION && !instr[20] && (!instr[24] || instr[21]) && instr[19:16]!=4'hf)begin
                        write_aux(instr[19:16],alu_result);data_writeback <= 1'b0;
                    end
                    data_base_reg <= instr[19:16];
                end else if (instr[27:25] == 3'b101) begin
                    if (instr[24]) write_main(4'd14,r[15] + 4);
                    r[15] <= r[15] + 8 + {{6{instr[23]}}, instr[23:0], 2'b00};
                end else begin
                    r[15] <= r[15] + 4;
                end
            end
            if (!condition_pass(instr[31:28], cpsr))
                r[15] <= r[15] + 4;
            end else if (timing_irq) begin
            // ARM7 IRQ entry: save CPSR, switch to IRQ mode/ARM state, and
            // vector through 00000018. The banked SP/LR state is enough for
            // the normal BIOS-style IRQ prologue and return sequence.
            if (debug_irq_counts[31:16] != 16'hffff)
                debug_irq_counts[31:16] <= debug_irq_counts[31:16] + 1'b1;
            irq_spsr <= cpsr;
            save_bank(rf_sp_value,rf_lr_value);
            restore_bank(5'h12,rf_sp_value,rf_lr_value,1'b0);
            // SUBS PC,LR,#4 must resume at the interrupted next instruction
            // in either state.  r[15] already names that next instruction.
            switch_high_regs(5'h12); write_main_physical(5'd23,r[15] + 4);
            if (!first_irq_entry_seen) begin
                first_irq_entry_seen <= 1'b1;
                debug_first_irq_entry_lr <= r[15] + 4;
            end
            r[15] <= 32'h00000018;
            cpsr[4:0] <= 5'h12;rf_bank_next=3'd2;
            cpsr[5] <= 1'b0;
            cpsr[7] <= 1'b1;
            thumb <= 1'b0;
            instr_reg <= 32'b0;
`ifdef GBK_SAVESTATE
            // The next fetch replaces the fetch-time captures; no clear here.
`endif
            data_cycle <= 1'b0;
            exec_pending <= 1'b0;exec_second <= 1'b0;
            irq_pending <= 1'b0;
        end else if (block_finish) begin
            block_finish <= 1'b0;
            if (block_load && block_reg_index == 4'hF && !block_restore_psr)
                r[15] <= block_thumb ? {beat_data[31:1],1'b0} : {beat_data[31:2],2'b0};
            begin
                if(block_restore_psr)begin
                    return_exception(beat_data,rf_sp_value,rf_lr_value);
                    if(block_writeback && block_base_reg>=13)
                        write_aux_physical(physical_from_code(rf_bank,block_base_reg),block_final_base);
                    if(block_writeback && block_base_reg<13)begin
                        if(block_base_reg>=8 && ((cpsr[4:0]==5'h11)!=(current_spsr[4:0]==5'h11)))begin
                            if(cpsr[4:0]==5'h11)write_high_shadow(1'b1,3'(block_base_reg-8),block_final_base);
                            else write_high_shadow(1'b0,3'(block_base_reg-8),block_final_base);
                        end else write_aux(block_base_reg,block_final_base);
                    end
                end else begin
                    if (block_writeback)write_aux(block_base_reg,block_final_base);
                    if (!(block_load && block_reg_index == 4'hF))r[15] <= r[15] + (block_thumb ? 2 : 4);
                    if (block_load && block_reg_index == 4'hF)thumb <= block_thumb;
                end
            end
        end else if (load_finish) begin
            // Register-selected completions come before the bus-response
            // branches, so their register writes do not wait on ready.
            load_finish <= 1'b0;
            if(load_finish && load_swap_q)data_byte <= 1'b0;
            // Timed: loads write from their registered completion clock and
            // stores write their base back at execute, so no register write
            // here depends on this clock's bus response.
            if (data_load && (!TIMED_EXECUTION || load_finish)) begin
                if (data_byte && load_rd != 4'hF)
                    write_main(load_rd,data_signed
                        ? {{24{load_bus_data[(load_lo * 8) + 7]}}, load_bus_data[(load_lo * 8) +: 8]}
                        : (load_bus_data >> (load_lo * 8)) & 32'h000000ff);
                // ARM7TDMI odd-address halfword loads: LDRH returns the
                // aligned halfword rotated right by 8, and LDRSH loads the
                // addressed byte sign-extended (as LDRSB).
                else if (data_half && load_rd != 4'hF)
                    write_main(load_rd,data_signed
                        ? (load_lo[0] ? {{24{load_half_word[15]}}, load_half_word[15:8]} :
                                         {{16{load_half_word[15]}}, load_half_word})
                        : (load_lo[0] ? {load_half_word[7:0], 16'd0, load_half_word[15:8]} :
                                         {16'd0, load_half_word}));
                else if (load_rd != 4'hF)
                    write_main(load_rd,load_word_data);
            end
            if (data_load && load_rd == 4'hF)
                r[15] <= {load_word_data[31:2], 2'b00};
            else
                r[15] <= r[15] + (data_thumb ? 2 : 4);
                if (data_writeback && (!TIMED_EXECUTION || load_finish))
                    write_aux(data_base_reg,TIMED_EXECUTION ? transfer_writeback : alu_result);
                // A timed store with PC as written-back base keeps that write
                // for completion; it only loads the PC flip-flops.
                else if (TIMED_EXECUTION && data_writeback && data_base_reg==4'hF)
                    r[15] <= transfer_writeback;
            data_cycle <= 1'b0;
            if(swap_active)begin swap_active<=0;swap_write_phase<=0;data_byte<=0;end
            data_load <= 1'b0;
            data_signed <= 1'b0;
        end else if (bus_ready && block_cycle && !block_prime) begin
            // Block beats are registered; each load beat's register write
            // happens the following clock (in parallel with the next beat),
            // and the last beat's work happens in block_finish.
            beat_valid <= block_load;beat_data <= bus_rdata;
            beat_index <= block_reg_index;beat_user <= block_user_transfer;
            if (block_remaining == (16'b1 << block_reg_index)) begin
                block_cycle <= 1'b0;block_finish <= 1'b1;
            end else begin
                block_remaining <= block_remaining & ~(16'b1 << block_reg_index);
                block_reg_index <= first_reg(block_remaining & ~(16'b1 << block_reg_index));
                block_next_q <= first_reg(block_remaining & ~(16'b1 << block_reg_index) & ~(16'b1 << block_next_q));
                block_addr <= block_addr + 4;
            end
        end else if (bus_ready && smc_read) begin
            // Old word of a store into the fetched window; the store follows.
            smc_data<=bus_fetch_rdata;smc_addr<=transfer_addr[31:2];
            smc_valid<=1;smc_done<=1;
            smc_prev_ok<=transfer_addr[9:2]==smc_w2 && smc_w1!=smc_w2;
        end else if (bus_ready && data_cycle && swap_active && !swap_write_phase) begin
            swap_result<=bus_rdata;swap_write_phase<=1;
        // Timed stores also complete through load_finish: their PC update
        // (and a PC base writeback) leave registers, not the bus response.
        end else if (bus_ready && data_cycle && (data_load || TIMED_EXECUTION) && !load_finish) begin
            load_q <= load_capture_data;load_lo_q <= bus_addr[1:0];load_finish <= 1'b1;
            load_swap_q <= swap_active;data_cycle <= 1'b0;
            if(swap_active)begin swap_active<=0;swap_write_phase<=0; end
        end else if (bus_ready && data_cycle) begin
            // Store completion. Loads (and SWP's final phase) complete in the
            // load_finish branch, so no register-file write depends on this
            // clock's bus response in timed execution.
            r[15] <= r[15] + (data_thumb ? 2 : 4);
            if (data_writeback) begin
                if (!TIMED_EXECUTION) write_aux(data_base_reg,alu_result);
                // A timed store with PC as written-back base keeps that write
                // for completion; it only loads the PC flip-flops.
                else if (data_base_reg==4'hF) r[15] <= transfer_writeback;
            end
            data_cycle <= 1'b0;
            if(swap_active)begin swap_active<=0;swap_write_phase<=0;data_byte<=0;end
            data_load <= 1'b0;
            data_signed <= 1'b0;
        end
        end
        // The write-back stage holds the retired result for one clock only, so
        // take it even when the CPU is paused on that clock (the end of
        // fast-forward pauses it anywhere).
        if(exec_pending)begin
            if(hz_rm)begin fetched_rm_value<=e_rm_value;hz_rm<=0;end
            if(hz_rn)begin fetched_rn_value<=e_rn_value;hz_rn<=0;end
            if(hz_rs)begin fetched_rs_value<=e_rs_value;hz_rs<=0;end
        end
        if (block_cycle && block_prime) begin
            block_prime <= 1'b0;block_wdata_q <= block_read_value;
        end else if (bus_ready && block_cycle && !block_load)
            block_wdata_q <= block_read_value;
        // Decode: load the execute registers from the registered fetch word.
        // An instruction retiring alongside has already computed its main
        // write; forward it into the saved Rm operand (logical index, same
        // bank code). Rn/Rs are read in execute from the updated file.
        if(decode_advance)begin
            instr_reg<=d_word;
            fetched_overlap_safe<=d_safe;
`ifdef GBK_SAVESTATE
            fetched_read_indices<=d_read_indices;
            thumb_instr_q<=d_hw;
            fetched_rm_value<=fetch_rm_index[3:0]==4'hf ? d_pc_rm : fetch_rm_index[3:0]==4'hd ? rf_sp_value :
                fetch_rm_index[3:0]==4'he ? rf_lr_value : wb_forward(rf_rm_physical,rf_rm_value);
            fetched_rn_value<=d_read_indices[11:8]==4'hf ? d_pc_rn : d_read_indices[11:8]==4'hd ? rf_sp_value :
                d_read_indices[11:8]==4'he ? rf_lr_value : wb_forward(rf_rn_physical,rf_rn_value);
            fetched_rs_value<=wb_forward(rf_rs_physical,rf_rs_value);
            // The instruction retiring beside decode (overlap-safe) writes at
            // most its predicted main destination.
            hz_rm<=exec_pending && e_may_write_q && e_dest_q==fetch_rm_index[3:0] && fetch_rm_index[3:0]!=4'hf;
            hz_rn<=exec_pending && e_may_write_q && e_dest_q==d_read_indices[11:8] && d_read_indices[11:8]!=4'hf;
            hz_rs<=exec_pending && e_may_write_q && e_dest_q==d_read_indices[3:0] && d_read_indices[3:0]!=4'hf;
            e_dest_q<=d_safe_dest[3:0];e_may_write_q<=d_safe && d_safe_dest[4];
`ifdef GBK_SHARED_ARM_SHIFT
            {e_shift_rrx,e_shift_cflag,e_shift_carry,e_shift_value}<=d_preshift;
            e_shift_redo_q<=d_shift_stall;
`endif
            fetched_rm_pc<=fetch_rm_index==15;
`endif
`ifdef GBK_CPU_OVERLAP
            pc_seq<=d_branch[36] ? d_branch[31:0] : d_next;
`endif
            e_branch<=d_branch[36];e_branch_cond<=d_branch[35:32];
            exec_pending<=1;
            decode_pending<=0;
        end
        // Fetch response. Decode is empty or advancing in this clock.
        if(!reset && !halted && bus_ready && bus_valid && !data_cycle && !block_cycle)begin
            instr_fetch_pending<=0;
            // The shadowed word is used once; only the window's earlier word
            // may be fetched before it.
            if(smc_valid && (smc_hit || !(smc_prev_ok && fetch_pc[9:2]==smc_addr[7:0]-8'd1)))smc_valid<=0;
            // A response to a fetch issued before IRQ became pending is not
            // the vector word and must not be executed with PC=00000018.
            if(!(irq_pending && instr_fetch_pending))begin
                d_word<=fetch_rdata;d_half<=fetch_pc[1];
                d_hw<=fetch_pc[1] ? fetch_rdata[31:16] : fetch_rdata[15:0];
                d_dec_word<=thumb ? {16'd0,fetch_pc[1] ? fetch_rdata[31:16] : fetch_rdata[15:0]} : fetch_rdata;
                d_idx_next=decode_read_indices(thumb ? {16'd0,fetch_pc[1] ? fetch_rdata[31:16] : fetch_rdata[15:0]} : fetch_rdata,thumb,1'b0);
                d_idx<=d_idx_next;
                d_safe<=decode_overlap_safe(fetch_rdata,thumb,fetch_pc[1]);
                d_next<=fetch_pc+(thumb ? 32'd2 : 32'd4);
                decode_pending<=1;
            end
        end
`ifdef GBK_SIM
        if(reset===1'b0 && bank_stale===1'b0 && fiq_q!==(rf_bank==3'd1))
            $fatal(1,"registered FIQ bank flag differs from bank %0d",rf_bank);
        if(reset===1'b0 && bank_stale===1'b1 && exec_pending===1'b1)
            $fatal(1,"instruction executing in the clock after a bank change (bank %0d -> %0d)",rf_bank_d,rf_bank);
        if(reset===1'b0 && bank_stale===1'b0 && (sp_phys_q!==physical_from_code(rf_bank,4'd13) || lr_phys_q!==physical_from_code(rf_bank,4'd14) ||
            wb_main_sp_q!==(wb_main_en && wb_main_phys==sp_phys_q) || wb_aux_sp_q!==(wb_aux_en && wb_aux_phys==sp_phys_q) ||
            wb_main_lr_q!==(wb_main_en && wb_main_phys==lr_phys_q) || wb_aux_lr_q!==(wb_aux_en && wb_aux_phys==lr_phys_q)))
            $fatal(1,"registered SP/LR selects differ (bank %0d sp %0d lr %0d)",rf_bank,sp_phys_q,lr_phys_q);
        if(reset===1'b0 && bank_stale===1'b0 && (d_rm_phys!==physical_from_code(rf_bank,d_idx[7:4]) || d_rn_phys!==physical_from_code(rf_bank,d_idx[11:8])))
            $fatal(1,"registered decode physical indices %0d/%0d differ from bank %0d indices %h",d_rm_phys,d_rn_phys,rf_bank,d_idx);
        if(reset===1'b0 && decode_advance===1'b1 && d_idx!==decode_read_indices(d_dec_word,thumb,1'b0))
            $fatal(1,"registered decode indices %h differ from %h",d_idx,decode_read_indices(d_dec_word,thumb,1'b0));
        if(reset===1'b0 && block_cycle===1'b1 && block_next_q!==first_reg(block_remaining & ~(16'b1 << block_reg_index)))
            $fatal(1,"registered next block index %0d differs from %0d",block_next_q,first_reg(block_remaining & ~(16'b1 << block_reg_index)));
        if(reset===1'b0 && !halted && bus_valid===1'b1 && block_cycle===1'b1 && block_load===1'b0 && block_prime===1'b0 &&
           block_wdata_q!==(block_reg_index==15 ? r[15]+(block_thumb ? 32'd6 : 32'd12) :
               block_writeback && block_reg_index==block_base_reg && block_first_reg!=block_base_reg ? block_final_base :
               block_user_transfer ? sim_physical(physical_from_code(3'd0,block_reg_index)) : sim_logical(block_reg_index)))
            $fatal(1,"block store beat r%0d data %h differs from an in-beat read",block_reg_index,block_wdata_q);
        if(reset===1'b0 && ((load_finish===1'b1 && (data_cycle===1'b1 || block_cycle===1'b1 || block_finish===1'b1)) ||
           (block_finish===1'b1 && (block_cycle===1'b1 || data_cycle===1'b1))))
            $fatal(1,"registered completion alongside a bus cycle");
        if(TIMED_EXECUTION && !reset && !halted && bus_ready && data_cycle && !load_finish && !block_cycle &&
           !(swap_active && !swap_write_phase) && !data_load && data_writeback && data_base_reg!=4'hF)
            $fatal(1,"timed store completion with a pending base writeback: base r%0d instr %h thumb=%b pc=%h",data_base_reg,debug_instr_reg,data_thumb,r[15]);
        if(!reset && decode_advance && exec_pending &&
           ((main_write_enable && (!e_may_write_q || main_write_index!=e_dest_q)) || aux_write_enable))
            $fatal(1,"write of instruction %h beside decode not covered by its predicted destination r%0d (may=%b)",
                instr_reg,e_dest_q,e_may_write_q);
        if(!reset && decode_advance && (data_cycle || block_cycle || load_finish || block_finish || beat_valid || swap_active))
            $fatal(1,"decode advanced during another instruction's data/block cycle");
        if(!reset && bus_ready && bus_valid && !data_cycle && !block_cycle && decode_pending && !decode_advance)
            $fatal(1,"fetch response while decode is occupied");
        if(!reset && instr_fetch_pending && (load_finish || block_finish || data_cycle || block_cycle))
            $fatal(1,"pending fetch alongside a data, block or load completion");
`endif
        // Register file writes: every read-port copy takes the same write.
        // Aux wins over main on the same register, as before.
        written_next=rf_written;newest_next=rf_aux_newest;
        if(!reset) begin
            if(wb_main_en && wb_main_phys<30 &&
               !(wb_aux_en && wb_aux_phys==wb_main_phys)) begin
                rf_main_rn[wb_main_phys]<=wb_main_data;rf_main_rs[wb_main_phys]<=wb_main_data;
                rf_main_rd[wb_main_phys]<=wb_main_data;rf_main_rm[wb_main_phys]<=wb_main_data;
                rf_main_sp[wb_main_phys]<=wb_main_data;rf_main_lr[wb_main_phys]<=wb_main_data;
                written_next[wb_main_phys]=1;newest_next[wb_main_phys]=0;
            end
            if(wb_aux_en && wb_aux_phys<30) begin
                rf_aux_rn[wb_aux_phys]<=wb_aux_data;rf_aux_rs[wb_aux_phys]<=wb_aux_data;
                rf_aux_rd[wb_aux_phys]<=wb_aux_data;rf_aux_rm[wb_aux_phys]<=wb_aux_data;
                rf_aux_sp[wb_aux_phys]<=wb_aux_data;rf_aux_lr[wb_aux_phys]<=wb_aux_data;
                written_next[wb_aux_phys]=1;newest_next[wb_aux_phys]=1;
            end
            wb_main_en<=main_write_enable && main_write_physical<30;
            wb_main_phys<=main_write_physical;wb_main_idx<=main_write_index;wb_main_data<=main_write_data;
            wb_aux_en<=aux_write_enable && aux_write_physical<30;
            wb_aux_phys<=aux_write_physical;wb_aux_data<=aux_write_data;
            wb_main_sp_q<=main_write_enable && main_write_physical<30 && main_write_physical==physical_from_code(rf_bank,4'd13);
            wb_aux_sp_q<=aux_write_enable && aux_write_physical<30 && aux_write_physical==physical_from_code(rf_bank,4'd13);
            wb_main_lr_q<=main_write_enable && main_write_physical<30 && main_write_physical==physical_from_code(rf_bank,4'd14);
            wb_aux_lr_q<=aux_write_enable && aux_write_physical<30 && aux_write_physical==physical_from_code(rf_bank,4'd14);
        end else begin
            written_next=0;newest_next=0;
            wb_main_en<=0;wb_aux_en<=0;
            wb_main_sp_q<=0;wb_aux_sp_q<=0;wb_main_lr_q<=0;wb_aux_lr_q<=0;
        end
        rf_written<=written_next;rf_aux_newest<=newest_next;rf_bank<=rf_bank_next;
        d_rm_phys<=physical_from_code(rf_bank,d_idx_next[7:4]);
        sp_phys_q<=physical_from_code(rf_bank,4'd13);lr_phys_q<=physical_from_code(rf_bank,4'd14);
        fiq_q<=rf_bank==3'd1;
        d_rn_phys<=physical_from_code(rf_bank,d_idx_next[11:8]);
        for(integer i=0;i<15;i=i+1) begin
            logical_live[i]<=written_next[physical_from_code(rf_bank,4'(i))];
            logical_aux[i]<=newest_next[physical_from_code(rf_bank,4'(i))];
        end
    end
endmodule

`undef GBK_RF_RAW_RM
`undef GBK_RF_RAW_RN
`undef GBK_RF_RAW_RS
`undef GBK_RF_RAW_RD
`undef GBK_RF_THUMB_RS
`undef GBK_RF_THUMB_RD
`undef GBK_RF_THUMB_RO
`undef GBK_RF_THUMB_IMM
`undef GBK_RF_THUMB_HRD
`undef GBK_RF_THUMB_HRS
`undef GBK_RF_BLOCK
`undef GBK_RF_STORE
`undef GBK_RF_POSTBASE

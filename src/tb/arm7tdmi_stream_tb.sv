`timescale 1ns/1ps
// Retirement-level differential check of the CPU against the 0.4.0 reference
// core (see arm7tdmi_differential_tb.sv for the reference recipe).
//
// Unlike the lockstep harness, each core gets its own stimulus keyed to its
// own progress: bus wait states by transaction number, the IRQ level by the
// number of executed instructions, and the scheduler's execution enable by
// executed instructions and clocks since the last one. A core may therefore
// take a different number of physical clocks per instruction (pipelining,
// multi-clock multiply) and still see the same program behaviour. Compared
// in order:
//   - accepted bus transactions: write, size, address, write data;
//   - executed instructions: PC, CPSR, R0-R14 before execution, and the
//     scheduler charge outputs (code, Thumb, IRQ, internal cycles, refill).
// The reset and undefined vectors enter code at 0x03000100, so the IWRAM
// overlap path (PC in region 03) is exercised.
module arm7tdmi_stream_side #(parameter integer SIDE=0, parameter bit TIMED=1) (
    input wire clk,reset,idle,step_cmd,raise_cmd,retry_cmd,
    input wire [31:0] salt,
    input wire valid,write,
    input wire [1:0] size,
    input wire [31:0] addr,wdata,
    input wire exec,code,thumb,irq_charge,refill,
    input wire [3:0] internal,
    input wire [31:0] cpsr,instr,
    input wire [16*32-1:0] regs,
    output reg ready,irq,enable,
    output wire [31:0] rdata,
    output reg frozen,
    output reg gated
);
    function automatic [31:0] mix(input [31:0] x);
        reg [31:0] h;
        begin
            h=x^salt;h=h^(h>>16);h=h*32'h7feb352d;h=h^(h>>15);h=h*32'h846ca68b;h=h^(h>>16);
            mix=h;
        end
    endfunction
    function automatic [31:0] gen(input [31:0] word_address);
        reg [31:0] h,g; reg [3:0] cond; reg [4:0] mode;
        begin
            h=mix(word_address); g=mix(~word_address);
            if(word_address<8) begin
                // Reset: B 0x50, a stub entering System mode with IRQs
                // enabled, then ARM code at 0x03000100. Undefined: B 0x40, a
                // stub entering Thumb code at 0x03000200. SWI/aborts: MOVS
                // pc,lr. IRQ/FIQ: SUBS pc,lr,#4.
                gen=word_address==0 ? 32'hea000012 : word_address==1 ? 32'hea00000d :
                    word_address>=6 ? 32'he25ef004 : 32'he1b0f00e;
            end else if(word_address==8) gen=32'h03000100;
            else if(word_address==16) gen=32'he59fc000;      // LDR r12,[pc,#0]
            else if(word_address==17) gen=32'he12fff1c;      // BX r12
            else if(word_address==18) gen=32'h03000201;
            else if(word_address==20) gen=32'he321f01f;      // MSR CPSR_c,#0x1f
            else if(word_address==21) gen=32'he51ff004;      // LDR pc,[pc,#-4]
            else if(word_address==22) gen=32'h03000100;
            else begin
            cond=h[27:25]==0 ? h[31:28] : 4'he;
            case(g[8:0] % 16)
                0,1,2,3,4: gen={cond,2'b00,h[25],h[24:21],h[20],h[19:16],h[15:12],h[11:0]};
                5,6: gen={cond,2'b01,h[25],h[24:20],h[19:16],h[15:12],h[11:0]};
                7: gen={cond,3'b100,h[24:20],h[19:16],h[15:0]};
                8: gen={cond,3'b101,h[24],19'd0,h[4:0]};
                9: gen={cond,4'b0000,h[23:20],h[19:16],h[15:12],h[11:8],4'b1001,h[3:0]};
                10: begin
                    case(g[15:13]) 0:mode=5'h10; 1:mode=5'h11; 2:mode=5'h12; 3:mode=5'h13;
                        4:mode=5'h17; 5:mode=5'h1b; 6:mode=5'h1f; default:mode=h[4:0]; endcase
                    gen=g[16] ? {cond,5'b00010,h[22],6'b001111,h[15:12],12'd0} :
                        {cond,5'b00110,g[17],2'b10,h[19:16]|4'b0001,4'b1111,4'd0,g[18],g[19],1'b0,mode};
                end
                11: gen={cond,24'h12fff1,h[3:0]};
                12: gen={cond,4'hf,h[23:0]};
                13: gen={cond,3'b000,h[24:20],h[19:16],h[15:12],h[11:8],1'b1,h[6:5],1'b1,h[3:0]};
                14: gen={cond,5'b00010,h[22],2'b00,h[19:16],h[15:12],8'b00001001,h[3:0]};
                default: gen=h;
            endcase
            end
        end
    endfunction
    function automatic [31:0] merge(input [31:0] old_word,new_data,input [1:0] size_value,input [1:0] lane);
        case(size_value)
            2'd0: begin merge=old_word; merge[lane*8+:8]=new_data[lane*8+:8]; end
            2'd1: begin merge=old_word; merge[lane[1]*16+:16]=new_data[lane[1]*16+:16]; end
            default: merge=new_data;
        endcase
    endfunction
    initial begin ready=1;irq=0;enable=1;frozen=0;gated=0; end
    reg [31:0] data[0:65535];
    reg [29:0] tag[0:65535];
    reg held[0:65535];
    assign rdata=held[addr[17:2]] && tag[addr[17:2]]==addr[31:2] ? data[addr[17:2]] : gen(addr>>2);

    // Event streams, read by the comparator.
    reg [66:0] bus_q[$];
    reg [16*32+32+32+8-1:0] exec_q[$];
    reg [31:0] instr_q[$];
    integer transactions=0,executed=0,stall=0,waited=0,settle=0,irq_entries=0,retry_at=0;
    reg irq_target,irq_target_prev,irq_wanted;
    function automatic valid_mode(input [4:0] mode);
        valid_mode=mode==5'h10 || mode==5'h11 || mode==5'h12 || mode==5'h13 || mode==5'h17 || mode==5'h1b || mode==5'h1f;
    endfunction
    task clear;
        begin
            for(integer i=0;i<65536;i=i+1) held[i]=0;
            bus_q.delete(); exec_q.delete(); instr_q.delete();
            transactions=0;executed=0;stall=0;waited=0;settle=0;frozen=0;ready=1;irq=0;enable=1;gated=0;
            irq_target_prev=0;irq_wanted=0;irq_entries=0;retry_at=0;
        end
    endtask
    // Stimulus is set at the falling edge from this core's own progress.
    always @(negedge clk) if(!reset) begin
        ready=!valid || waited>=(mix(transactions*32'h9e3779b9+1)%4==0 ? 1+mix(transactions)%3 : 0);
        // IRQs: when this core's IRQ schedule (a function of its own
        // executed count) asks for one, it is gated to idle. The top-level
        // coordinator then single-steps whichever core is behind until both
        // have executed the same number of instructions, and raises the IRQ
        // on both if interrupts are enabled (otherwise both retry 40
        // instructions later). Both cores therefore enter it at the same
        // instruction boundary whatever their clocks per instruction. Needs
        // the scheduler gate: untimed runs have no IRQs.
        irq_target=TIMED && mix(32'h5bd1e995+(executed/300))%4==0;
        if(irq_target && !irq_target_prev) irq_wanted=1;
        irq_target_prev=irq_target;
        if(raise_cmd) begin irq=1; settle=3; irq_wanted=0;
`ifdef STREAM_IRQ_TRACE
            $display("side %0d raise at executed %0d transactions %0d pc %h",SIDE,executed,transactions,regs[15*32+:32]);
`endif
        end
        if(retry_cmd) retry_at=executed+40;
        gated=irq_wanted && executed>=retry_at;
        if(step_cmd) enable=1;
        else if(gated || settle>0) enable=0;
        else enable=mix(executed*131+stall*7+3)%5!=0;
        if(settle>0 && !raise_cmd) settle=settle-1;
    end
    always @(posedge clk) if(!reset && !frozen) begin
        if(valid && ready) begin
            bus_q.push_back({write,size,addr,write ? wdata : 32'd0});
            transactions=transactions+1;waited=0;
            if(write) begin
                data[addr[17:2]]<=merge(rdata,wdata,size,addr[1:0]);
                tag[addr[17:2]]<=addr[31:2];held[addr[17:2]]<=1;
            end
        end else if(valid) waited=waited+1;
        if(irq_charge) begin irq<=0; irq_entries=irq_entries+1;
`ifdef STREAM_IRQ_TRACE
            $display("side %0d entry at executed %0d transactions %0d pc %h",SIDE,executed,transactions,regs[15*32+:32]);
`endif
        end
        if(exec) begin
            // Invalid modes are unpredictable: stop this side's streams.
            if(!valid_mode(cpsr[4:0])) frozen<=1;
            else begin exec_q.push_back({regs,cpsr,regs[15*32+:32],code,thumb,irq_charge,refill,internal}); instr_q.push_back(instr); end
            executed=executed+1;stall=0;
        end else stall=stall+1;
    end
endmodule

module arm7tdmi_stream_tb #(parameter integer SEED=1, parameter integer CLOCKS=5000,
    parameter integer RUNS=200, parameter bit TIMED=1);
    reg clk=0,reset=1;
    always #5 clk=~clk;
    reg [31:0] salt=SEED;

    wire ref_valid,ref_write,dut_valid,dut_write,ref_ready,dut_ready,ref_irq,dut_irq,ref_enable,dut_enable;
    wire [1:0] ref_size,dut_size;
    wire [31:0] ref_addr,dut_addr,ref_wdata,dut_wdata,ref_rdata,dut_rdata;
    wire ref_code,ref_thumb,ref_exec,ref_irq_t,dut_code,dut_thumb,dut_exec,dut_irq_t,ref_refill,dut_refill;
    wire [3:0] ref_internal,dut_internal;
    wire ref_frozen,dut_frozen;
    arm7tdmi_core_ref #(.TIMED_EXECUTION(TIMED)) ref_cpu(.clk,.reset,.halt(1'b0),
        .state_request(1'b0),.state_write(1'b0),.state_shift(1'b0),.state_restore(1'b0),
        .state_addr(6'd0),.state_wdata(32'd0),.state_quiescent(),.state_valid(),
        .state_rdata(),.execution_enable(TIMED ? ref_enable : 1'b1),.research_fetch_pc(),
        .timing_code(ref_code),.timing_thumb(ref_thumb),.timing_exec(ref_exec),.timing_irq(ref_irq_t),
        .timing_internal_cycles(ref_internal),.timing_refill(ref_refill),
        .bus_valid(ref_valid),.bus_write(ref_write),.bus_lock(),.bus_size(ref_size),
        .bus_addr(ref_addr),.bus_wdata(ref_wdata),.bus_rdata(ref_rdata),.bus_ready(ref_ready),.irq(ref_irq_delayed));
    arm7tdmi_core #(.TIMED_EXECUTION(TIMED)) dut(.clk,.reset,.halt(1'b0),
        .state_request(1'b0),.state_write(1'b0),.state_shift(1'b0),.state_restore(1'b0),
        .state_addr(6'd0),.state_wdata(32'd0),.state_quiescent(),.state_valid(),
        .state_rdata(),.execution_enable(TIMED ? dut_enable : 1'b1),.research_fetch_pc(),
        .timing_code(dut_code),.timing_thumb(dut_thumb),.timing_exec(dut_exec),.timing_irq(dut_irq_t),
        .timing_internal_cycles(dut_internal),.timing_refill(dut_refill),
        .bus_valid(dut_valid),.bus_write(dut_write),.bus_lock(),.bus_size(dut_size),
        .bus_addr(dut_addr),.bus_wdata(dut_wdata),.bus_rdata(dut_rdata),.bus_ready(dut_ready),.irq(dut_irq));

    // The new core registers its IRQ input; the reference sees the same delay.
    reg ref_irq_delayed=0;
    always @(posedge clk) ref_irq_delayed<=!reset && ref_irq;
    wire ref_idle=!ref_valid && !ref_cpu.exec_pending && !ref_cpu.data_cycle && !ref_cpu.block_cycle && !ref_cpu.instr_fetch_pending;
    wire dut_idle=!dut_valid && !dut.exec_pending && !dut.decode_pending && !dut.data_cycle && !dut.block_cycle && !dut.instr_fetch_pending &&
        !dut.load_finish && !dut.block_finish && !dut.beat_valid;
    // IRQ coordinator: evaluated just after each rising edge; the sides
    // read its one-clock commands at the falling edge.
    reg ref_step=0,dut_step=0,irq_raise=0,irq_retry=0;
    integer irq_align_target;
    always @(posedge clk) begin
        #2;
        ref_step=0;dut_step=0;irq_raise=0;irq_retry=0;
        if(!reset && ref_side.gated && dut_side.gated && ref_idle && dut_idle) begin
            irq_align_target=ref_side.executed>dut_side.executed ? ref_side.executed : dut_side.executed;
            if(ref_side.executed<irq_align_target) ref_step=1;
            else if(dut_side.executed<irq_align_target) dut_step=1;
            else if(!ref_cpu.cpsr[7]) irq_raise=1;
            else irq_retry=1;
        end
    end
    wire [16*32-1:0] ref_regs,dut_regs;
    genvar gi;
    generate for(gi=0;gi<16;gi=gi+1) begin: regs_view
        assign ref_regs[gi*32+:32]=ref_cpu.r[gi];
        assign dut_regs[gi*32+:32]=dut.rf_view[gi];
    end endgenerate
    arm7tdmi_stream_side #(0,TIMED) ref_side(.clk,.reset,.idle(ref_idle),.step_cmd(ref_step),.raise_cmd(irq_raise),.retry_cmd(irq_retry),.salt,.valid(ref_valid),.write(ref_write),.size(ref_size),
        .addr(ref_addr),.wdata(ref_wdata),.exec(ref_exec),.code(ref_code),.thumb(ref_thumb),.irq_charge(ref_irq_t),
        .refill(ref_refill),.internal(ref_internal),.cpsr(ref_cpu.cpsr),.instr(ref_cpu.instr_reg),.regs(ref_regs),
        .ready(ref_ready),.irq(ref_irq),.enable(ref_enable),.rdata(ref_rdata),.frozen(ref_frozen),.gated());
    arm7tdmi_stream_side #(1,TIMED) dut_side(.clk,.reset,.idle(dut_idle),.step_cmd(dut_step),.raise_cmd(irq_raise),.retry_cmd(irq_retry),.salt,.valid(dut_valid),.write(dut_write),.size(dut_size),
        .addr(dut_addr),.wdata(dut_wdata),.exec(dut_exec),.code(dut_code),.thumb(dut_thumb),.irq_charge(dut_irq_t),
        .refill(dut_refill),.internal(dut_internal),.cpsr(dut.cpsr),.instr(dut.instr_reg),.regs(dut_regs),
        .ready(dut_ready),.irq(dut_irq),.enable(dut_enable),.rdata(dut_rdata),.frozen(dut_frozen),.gated());

    integer errors=0,bus_matched=0,exec_matched=0,overlap_clocks=0,thumb_execs=0,run_clocks=0,total_clocks=0;
    integer ref_clocks_per=0,dut_clocks_per=0,irq_total=0;
    reg [66:0] rb,db;
    reg [16*32+32+32+8-1:0] re,de;
    reg [31:0] ri,di,prev_instr=0,prev_pc=0;
    task automatic report_exec(input [16*32+32+32+8-1:0] a,b);
        begin
            $display("MISMATCH exec %0d: ref pc=%h cpsr=%h charge=%h | dut pc=%h cpsr=%h charge=%h",exec_matched,
                a[8+:32],a[40+:32],a[7:0],b[8+:32],b[40+:32],b[7:0]);
            for(integer i=0;i<15;i=i+1) if(a[72+i*32+:32]!==b[72+i*32+:32])
                $display("    r%0d ref=%h dut=%h",i,a[72+i*32+:32],b[72+i*32+:32]);
        end
    endtask
    always @(negedge clk) if(!reset) begin
        while(ref_side.bus_q.size()>0 && dut_side.bus_q.size()>0) begin
            rb=ref_side.bus_q.pop_front(); db=dut_side.bus_q.pop_front();
            if(rb!==db) begin
                errors=errors+1;
                if(errors<=4) $display("MISMATCH bus %0d: ref w=%b size=%0d addr=%h wdata=%h | dut w=%b size=%0d addr=%h wdata=%h",
                    bus_matched,rb[66],rb[65:64],rb[63:32],rb[31:0],db[66],db[65:64],db[63:32],db[31:0]);
            end
            bus_matched=bus_matched+1;
        end
        while(ref_side.exec_q.size()>0 && dut_side.exec_q.size()>0) begin
            re=ref_side.exec_q.pop_front(); de=dut_side.exec_q.pop_front();
            ri=ref_side.instr_q.pop_front(); di=dut_side.instr_q.pop_front();
            if(re!==de || ri!==di) begin errors=errors+1; if(errors<=4) begin
                report_exec(re,de);
                $display("    instr ref=%h dut=%h; previous instruction %h at %h",ri,di,prev_instr,prev_pc);
            end end
            prev_instr=ri; prev_pc=re[8+:32];
            if(re[6]) thumb_execs=thumb_execs+1;
            exec_matched=exec_matched+1;
        end
        if(ref_side.bus_q.size()>2000 || dut_side.bus_q.size()>2000) begin
            $display("FAIL: progress diverged (bus queues %0d/%0d)",ref_side.bus_q.size(),dut_side.bus_q.size()); $finish;
        end
        if(dut.overlap_issue) overlap_clocks=overlap_clocks+1;
        if(errors>4) begin $display("FAIL: stopping after mismatches (seed %0d)",SEED); $finish; end
    end
    integer seed=SEED;
    initial begin
        for(integer run=0;run<RUNS;run=run+1) begin
            reset=1; salt=$urandom(seed);
            ref_side.clear(); dut_side.clear();
            repeat(3) @(posedge clk); #1 reset=0;
            for(integer c=0;c<CLOCKS && !(ref_frozen && dut_frozen);c=c+1) @(posedge clk);
            total_clocks=total_clocks+CLOCKS;
            ref_clocks_per=ref_clocks_per+ref_side.executed; dut_clocks_per=dut_clocks_per+dut_side.executed;
            irq_total=irq_total+dut_side.irq_entries;
            @(negedge clk);
        end
        if(errors) $display("FAIL: %0d mismatches",errors);
        else $display("PASS: %0d instructions and %0d bus transactions matched, %0d Thumb, %0d overlap clocks (TIMED=%0d seed=%0d)",
            exec_matched,bus_matched,thumb_execs,overlap_clocks,TIMED,SEED);
        $display("executed: ref %0d dut %0d, dut IRQ entries %0d",ref_clocks_per,dut_clocks_per,irq_total);
        $finish;
    end
endmodule

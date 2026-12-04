`timescale 1ns/1ps
// Lockstep differential check of the CPU against the 0.4.0 reference core
// (arm7tdmi_core_ref). Both cores run from reset on identical deterministic
// pseudo-random memory, so random words become random ARM/Thumb programs and
// data, with the same IRQ, execution-enable and bus wait patterns. Every
// clock the bus outputs, the scheduler timing outputs, CPSR and the logical
// register view r[0..15] must match exactly. Each run restarts the cores
// several times with fresh memory contents for coverage.
module arm7tdmi_differential_tb #(parameter integer SEED=1, parameter integer CLOCKS=200000,
    parameter integer RUNS=8, parameter bit TIMED=1);
    reg clk=0,reset=1;
    always #5 clk=~clk;
    reg irq=0,execution_enable=1,ready_gate=1;
    reg [31:0] salt=SEED;

    // Deterministic pseudo-random memory with a store map, one per core.
    function automatic [31:0] mix(input [31:0] x);
        reg [31:0] h;
        begin
            h=x^salt;h=h^(h>>16);h=h*32'h7feb352d;h=h^(h>>15);h=h*32'h846ca68b;h=h^(h>>16);
            mix=h;
        end
    endfunction
    // Structured random ARM words: mostly always-execute templates covering
    // data processing, single/halfword/signed transfers, block transfers
    // (including ^), multiplies, short branches, BX, MSR mode/IRQ changes,
    // MRS, SWI and SWP. Thumb fetches see the same words as halfwords.
    function automatic [31:0] gen(input [31:0] word_address);
        reg [31:0] h,g; reg [3:0] cond; reg [4:0] mode;
        begin
            h=mix(word_address); g=mix(~word_address);
            // Exception vectors return to the interrupted code: MOVS PC,LR
            // for undefined/SWI/aborts, SUBS PC,LR,#4 for IRQ and FIQ.
            if(word_address<8) begin
                gen=word_address==0 ? 32'hea000006 : word_address>=6 ? 32'he25ef004 : 32'he1b0f00e;
            end else begin
            cond=h[27:25]==0 ? h[31:28] : 4'he;
            case(g[8:0] % 16)
                0,1,2,3,4: gen={cond,2'b00,h[25],h[24:21],h[20],h[19:16],h[15:12],h[11:0]};
                5,6: gen={cond,2'b01,h[25],h[24:20],h[19:16],h[15:12],h[11:0]};
                7: gen={cond,3'b100,h[24:20],h[19:16],h[15:0]};
                // Forward only: a short backward branch can trap the run in a loop.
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
    function automatic [31:0] merge(input [31:0] old_word,new_data,input [1:0] size,input [1:0] lane);
        case(size)
            2'd0: begin merge=old_word; merge[lane*8+:8]=new_data[lane*8+:8]; end
            2'd1: begin merge=old_word; merge[lane[1]*16+:16]=new_data[lane[1]*16+:16]; end
            default: merge=new_data;
        endcase
    endfunction
    // Direct-mapped store with full-address tags; identical for both cores.
    reg [31:0] ref_data[0:65535],dut_data[0:65535];
    reg [29:0] ref_tag[0:65535],dut_tag[0:65535];
    reg ref_held[0:65535],dut_held[0:65535];
    function automatic [31:0] ref_read(input [31:0] a);
        ref_read=ref_held[a[17:2]] && ref_tag[a[17:2]]==a[31:2] ? ref_data[a[17:2]] : gen(a>>2);
    endfunction
    function automatic [31:0] dut_read(input [31:0] a);
        dut_read=dut_held[a[17:2]] && dut_tag[a[17:2]]==a[31:2] ? dut_data[a[17:2]] : gen(a>>2);
    endfunction

    wire ref_valid,ref_write,dut_valid,dut_write,ref_lock,dut_lock;
    wire [1:0] ref_size,dut_size;
    wire [31:0] ref_addr,dut_addr,ref_wdata,dut_wdata;
    wire ref_code,ref_thumb,ref_exec,ref_irq_t,dut_code,dut_thumb,dut_exec,dut_irq_t;
    wire [3:0] ref_internal,dut_internal;
    wire ref_refill,dut_refill;
    reg [31:0] ref_rdata,dut_rdata;
    always @* ref_rdata=ref_read(ref_addr);
    always @* dut_rdata=dut_read(dut_addr);
    wire ref_quiescent,ref_state_valid,dut_quiescent,dut_state_valid;
    wire [31:0] ref_state_rdata,dut_state_rdata,ref_fetch_pc,dut_fetch_pc;

    arm7tdmi_core_ref #(.TIMED_EXECUTION(TIMED)) ref_cpu(.clk,.reset,.halt(1'b0),
        .state_request(1'b0),.state_write(1'b0),.state_shift(1'b0),.state_restore(1'b0),
        .state_addr(6'd0),.state_wdata(32'd0),.state_quiescent(ref_quiescent),.state_valid(ref_state_valid),
        .state_rdata(ref_state_rdata),.execution_enable,.research_fetch_pc(ref_fetch_pc),
        .timing_code(ref_code),.timing_thumb(ref_thumb),.timing_exec(ref_exec),.timing_irq(ref_irq_t),
        .timing_internal_cycles(ref_internal),.timing_refill(ref_refill),
        .bus_valid(ref_valid),.bus_write(ref_write),.bus_lock(ref_lock),.bus_size(ref_size),
        .bus_addr(ref_addr),.bus_wdata(ref_wdata),.bus_rdata(ref_rdata),.bus_ready(ready_gate),.irq);
    arm7tdmi_core #(.TIMED_EXECUTION(TIMED)) dut(.clk,.reset,.halt(1'b0),
        .state_request(1'b0),.state_write(1'b0),.state_shift(1'b0),.state_restore(1'b0),
        .state_addr(6'd0),.state_wdata(32'd0),.state_quiescent(dut_quiescent),.state_valid(dut_state_valid),
        .state_rdata(dut_state_rdata),.execution_enable,.research_fetch_pc(dut_fetch_pc),
        .timing_code(dut_code),.timing_thumb(dut_thumb),.timing_exec(dut_exec),.timing_irq(dut_irq_t),
        .timing_internal_cycles(dut_internal),.timing_refill(dut_refill),
        .bus_valid(dut_valid),.bus_write(dut_write),.bus_lock(dut_lock),.bus_size(dut_size),
        .bus_addr(dut_addr),.bus_wdata(dut_wdata),.bus_rdata(dut_rdata),.bus_ready(ready_gate),.irq);

    integer errors=0,clocks=0,executed=0,thumb_clocks=0,irq_entries=0,writes=0,modes_seen=0;
    reg [31:0] mode_mask=0;
    always @(posedge clk) if(!reset) begin
        if(ref_valid && ready_gate && ref_write) begin
            ref_data[ref_addr[17:2]]<=merge(ref_rdata,ref_wdata,ref_size,ref_addr[1:0]);
            ref_tag[ref_addr[17:2]]<=ref_addr[31:2];ref_held[ref_addr[17:2]]<=1;
        end
        if(dut_valid && ready_gate && dut_write) begin
            dut_data[dut_addr[17:2]]<=merge(dut_rdata,dut_wdata,dut_size,dut_addr[1:0]);
            dut_tag[dut_addr[17:2]]<=dut_addr[31:2];dut_held[dut_addr[17:2]]<=1;
        end
    end
    task automatic compare;
        reg bad;
        begin
            bad=0;
            if({ref_valid,ref_lock}!=={dut_valid,dut_lock}) bad=1;
            if(ref_valid && ({ref_write,ref_size,ref_addr}!=={dut_write,dut_size,dut_addr})) bad=1;
            if(ref_valid && ref_write && ref_wdata!==dut_wdata) bad=1;
            if({ref_code,ref_thumb,ref_exec,ref_irq_t,ref_internal,ref_refill}!==
               {dut_code,dut_thumb,dut_exec,dut_irq_t,dut_internal,dut_refill}) bad=1;
            if(ref_cpu.cpsr!==dut.cpsr) bad=1;
            for(integer i=0;i<16;i=i+1) if(ref_cpu.r[i]!==dut.r[i]) bad=1;
            if(bad) begin
                errors=errors+1;
                if(errors<=4) begin
                    $display("MISMATCH clock %0d: ref valid=%b w=%b size=%0d addr=%h wdata=%h cpsr=%h pc=%h exec=%b",
                        clocks,ref_valid,ref_write,ref_size,ref_addr,ref_wdata,ref_cpu.cpsr,ref_cpu.r[15],ref_exec);
                    $display("                 dut valid=%b w=%b size=%0d addr=%h wdata=%h cpsr=%h pc=%h exec=%b",
                        dut_valid,dut_write,dut_size,dut_addr,dut_wdata,dut.cpsr,dut.r[15],dut_exec);
                    for(integer i=0;i<15;i=i+1) if(ref_cpu.r[i]!==dut.r[i])
                        $display("                 r%0d ref=%h dut=%h",i,ref_cpu.r[i],dut.r[i]);
                end
            end
        end
    endtask
    integer seed=SEED;
    initial begin
        for(integer run=0;run<RUNS;run=run+1) begin
            reset=1; salt=$urandom(seed);
            for(integer i=0;i<65536;i=i+1) begin ref_held[i]=0; dut_held[i]=0; end
            repeat(3) @(posedge clk); #1 reset=0;
            for(integer c=0;c<CLOCKS;c=c+1) begin
                @(negedge clk);
                // Identical stimulus to both cores: wait states, IRQ level and,
                // in timed mode, the scheduler's execution enable.
                ready_gate=$urandom(seed)%4!=0;
                if($urandom(seed)%2000==0) irq=!irq;
                if(TIMED) execution_enable=$urandom(seed)%5!=0;
                #1 compare();
                clocks=clocks+1;
                if(ref_exec) executed=executed+1;
                if(ref_cpu.thumb) thumb_clocks=thumb_clocks+1;
                if(!mode_mask[ref_cpu.cpsr[4:0]]) begin mode_mask[ref_cpu.cpsr[4:0]]=1; modes_seen=modes_seen+1; end
                if(ref_valid && ready_gate && ref_write) writes=writes+1;
                if(errors>4) begin $display("FAIL: stopping after mismatches (seed %0d run %0d)",SEED,run); $finish; end
            end
        end
        if(errors) $display("FAIL: %0d mismatching clocks",errors);
        else $display("PASS: lockstep over %0d clocks, %0d instruction clocks, %0d Thumb clocks, %0d stores, %0d modes seen (TIMED=%0d seed=%0d)",
            clocks,executed,thumb_clocks,writes,modes_seen,TIMED,SEED);
        $finish;
    end
endmodule

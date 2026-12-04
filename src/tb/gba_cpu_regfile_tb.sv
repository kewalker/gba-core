`timescale 1ns/1ps
// Randomized check of gba_cpu_regfile against a flip-flop model: six read
// ports, main and aux writes (aux wins on a shared index), out-of-range
// indexes, and reset clearing every register to zero.
module gba_cpu_regfile_tb;
    localparam integer PORTS=6;
    reg clk=0,reset=1;
    always #5 clk=~clk;
    reg [PORTS*5-1:0] read_index=0;
    wire [PORTS*32-1:0] read_data;
    reg main_enable=0,aux_enable=0;
    reg [4:0] main_index=0,aux_index=0;
    reg [31:0] main_data=0,aux_data=0;
    gba_cpu_regfile #(.READ_PORTS(PORTS)) dut(.clk,.reset,.read_index,.read_data,
        .main_enable,.main_index,.main_data,.aux_enable,.aux_index,.aux_data);
    reg [31:0] model[0:31];
    integer errors=0,checks=0,seed=7;
    task automatic check_reads;
        for(integer p=0;p<PORTS;p=p+1) begin
            reg [4:0] idx; reg [31:0] expect_value;
            idx=read_index[p*5+:5];
            expect_value=idx<30 ? model[idx] : 32'd0;
            checks=checks+1;
            if(read_data[p*32+:32]!==expect_value) begin
                errors=errors+1;
                if(errors<6) $display("port %0d index %0d got %h expected %h",p,idx,read_data[p*32+:32],expect_value);
            end
        end
    endtask
    initial begin
        for(integer i=0;i<32;i=i+1) model[i]=0;
        repeat(2) @(posedge clk); reset=0;
        for(integer step=0;step<200000;step=step+1) begin
            @(negedge clk);
            if(step==100000) begin reset=1; end
            if(step==100002) reset=0;
            for(integer p=0;p<PORTS;p=p+1) read_index[p*5+:5]=$urandom(seed)%32;
            #1 check_reads();
            main_enable=$urandom(seed)%3==0; aux_enable=$urandom(seed)%5==0;
            main_index=$urandom(seed)%32; aux_index=$urandom(seed)%4==0 ? main_index : $urandom(seed)%32;
            main_data=$urandom(seed); aux_data=$urandom(seed);
            @(posedge clk); #1;
            if(reset) begin for(integer i=0;i<32;i=i+1) model[i]=0; end
            else begin
                if(main_enable && main_index<30 && !(aux_enable && aux_index==main_index)) model[main_index]=main_data;
                if(aux_enable && aux_index<30) model[aux_index]=aux_data;
            end
            main_enable=0;aux_enable=0;
        end
        if(errors) begin $display("FAIL: %0d of %0d reads wrong",errors,checks); $finish; end
        $display("PASS: register file matches model over %0d reads, both write ports, reset",checks);
        $finish;
    end
endmodule

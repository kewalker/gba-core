`timescale 1ns/1ps
// Output low-pass, fed as the APU feeds it (the 10-bit mix scaled by 16):
// steady inputs including both extremes settle to within one 10-bit step
// above the input, a step settles monotonically without overshooting that
// band, held enables freeze the output, an alternating full-scale input at
// the guest cycle rate is strongly attenuated, and reset clears the state.
module gba_audio_lowpass_tb;
    reg clk=0,reset=1,enable=0;
    reg signed [15:0] in_left=0,in_right=0;
    wire signed [15:0] out_left,out_right;
    always #5 clk=~clk;
    gba_audio_lowpass dut(.clk,.reset,.enable,.in_left,.in_right,.out_left,.out_right);
    localparam integer STEP=16; // one 10-bit step in output units
    function automatic signed [15:0] mix(input integer value); // 10-bit mix -> input units
        mix=16'(value*STEP);
    endfunction
    task run(input integer cycles);
        repeat(cycles) begin @(negedge clk); enable=1; @(posedge clk); #1; enable=0; end
    endtask
    // From a steady state a step moves toward the target and never past its
    // settling band [target, target+STEP-1].
    task check_step(input string side,input signed [15:0] target,previous,now);
        if((target>=previous && (now<previous || now>target+STEP-1)) ||
           (target<previous && (now>previous || now<target)))
            $fatal(1,"%s step not monotone: %0d -> %0d (target %0d)",side,previous,now,target);
    endtask
    task settle_to(input signed [15:0] l,r,input monotone=1);
        reg signed [15:0] previous_l,previous_r;
        begin
            in_left=l;in_right=r;
            for(integer i=0;i<8000;i=i+1) begin
                previous_l=out_left;previous_r=out_right;
                run(1);
                if(monotone) begin check_step("left",l,previous_l,out_left);check_step("right",r,previous_r,out_right); end
            end
            if(out_left<l || out_left>l+STEP-1 || out_right<r || out_right>r+STEP-1)
                $fatal(1,"steady %0d/%0d settled at %0d/%0d",l,r,out_left,out_right);
        end
    endtask
    integer peak;
    reg signed [15:0] held_l,held_r;
    initial begin
        repeat(3) @(negedge clk); reset=0;
        settle_to(mix(62),mix(-62));
        settle_to(mix(511),mix(-512));
        settle_to(mix(-512),mix(511));
        settle_to(mix(0),mix(0));
        settle_to(mix(3),mix(-3));
        // Held enable: the output does not move.
        held_l=out_left;held_r=out_right;
        in_left=mix(500);in_right=mix(500);
        repeat(50) @(negedge clk);
        if(out_left!==held_l || out_right!==held_r) $fatal(1,"output moved without enable");
        // A step needs time: one guest cycle moves well under 1/64 of it.
        run(1);
        if(out_left>held_l+16'sd128) $fatal(1,"output jumped on one cycle: %0d -> %0d",held_l,out_left);
        // After a one-cycle pulse the second stage first rises, then decays.
        settle_to(mix(0),mix(0),1'b0);
        // Alternating full scale every guest cycle is removed almost entirely:
        // the first stage passes about 1/255 of it, and the half-rate second
        // stage sees one phase, leaving a small offset (-44 dB of full scale).
        peak=0;
        for(integer i=0;i<2000;i=i+1) begin
            in_left=(i%2) ? mix(500) : mix(-500);in_right=-in_left;
            run(1);
            if(i>1000) begin
                if(out_left>peak) peak=out_left;
                if(-out_left>peak) peak=-out_left;
            end
        end
        if(peak>64) $fatal(1,"alternating input leaks %0d",peak);
        // Reset clears.
        settle_to(mix(250),mix(-375));
        @(negedge clk); reset=1; @(negedge clk); reset=0;
        if(out_left!==0 || out_right!==0) $fatal(1,"reset did not clear the filter");
        $display("PASS: audio low-pass settles steady inputs within one 10-bit step, monotonically, holds without enable, removes cycle-rate alternation (peak %0d) and resets",peak);
        $finish;
    end
endmodule

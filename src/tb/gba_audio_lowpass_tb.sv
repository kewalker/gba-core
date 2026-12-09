`timescale 1ns/1ps
// Output low-pass: steady inputs (including both extremes) are reproduced
// exactly, a step settles monotonically without overshoot, held enables
// freeze the output, an alternating full-scale input near the guest cycle
// rate is strongly attenuated, and reset clears the state.
module gba_audio_lowpass_tb;
    reg clk=0,reset=1,enable=0;
    reg signed [15:0] in_left=0,in_right=0;
    wire signed [15:0] out_left,out_right;
    always #5 clk=~clk;
    gba_audio_lowpass dut(.clk,.reset,.enable,.in_left,.in_right,.out_left,.out_right);
    task run(input integer cycles);
        repeat(cycles) begin @(negedge clk); enable=1; @(posedge clk); #1; enable=0; end
    endtask
    task settle_to(input signed [15:0] l,r,input monotone=1);
        reg signed [15:0] previous_l,previous_r;
        begin
            in_left=l;in_right=r;
            for(integer i=0;i<8000;i=i+1) begin
                previous_l=out_left;previous_r=out_right;
                run(1);
                // From a steady state a step is monotone: never away or past.
                if(monotone && ((l>=previous_l && (out_left<previous_l || out_left>l)) ||
                   (l<previous_l && (out_left>previous_l || out_left<l))))
                    $fatal(1,"left step not monotone: %0d -> %0d (target %0d)",previous_l,out_left,l);
                if(monotone && ((r>=previous_r && (out_right<previous_r || out_right>r)) ||
                   (r<previous_r && (out_right>previous_r || out_right<r))))
                    $fatal(1,"right step not monotone: %0d -> %0d (target %0d)",previous_r,out_right,r);
            end
            if(out_left!==l || out_right!==r) $fatal(1,"steady %0d/%0d reproduced as %0d/%0d",l,r,out_left,out_right);
        end
    endtask
    integer peak;
    initial begin
        repeat(3) @(negedge clk); reset=0;
        settle_to(16'sd1000,-16'sd1000);
        settle_to(16'sd32767,-16'sd32768);
        settle_to(-16'sd32768,16'sd32767);
        settle_to(16'sd0,16'sd0);
        settle_to(16'sd3,-16'sd3);
        // Held enable: the output does not move.
        in_left=16'sd20000;in_right=16'sd20000;
        repeat(50) @(negedge clk);
        if(out_left!==16'sd3 || out_right!==-16'sd3) $fatal(1,"output moved without enable");
        // A step needs time: one guest cycle moves well under 1/64 of it.
        run(1);
        if(out_left>16'sd320) $fatal(1,"output jumped on one cycle: %0d",out_left);
        // After a one-cycle pulse the second stage first rises, then decays.
        settle_to(16'sd0,16'sd0,1'b0);
        // Alternating full scale every guest cycle is removed almost entirely:
        // the first stage passes about 1/255 of it, and the half-rate second
        // stage sees one phase, leaving at most a -54 dBFS offset.
        peak=0;
        for(integer i=0;i<2000;i=i+1) begin
            in_left=(i%2) ? 16'sd16000 : -16'sd16000;in_right=-in_left;
            run(1);
            if(i>1000) begin
                if(out_left>peak) peak=out_left;
                if(-out_left>peak) peak=-out_left;
            end
        end
        if(peak>64) $fatal(1,"alternating input leaks %0d",peak);
        // Reset clears.
        settle_to(16'sd12345,16'sd23456);
        @(negedge clk); reset=1; @(negedge clk); reset=0;
        if(out_left!==0 || out_right!==0) $fatal(1,"reset did not clear the filter");
        $display("PASS: audio low-pass reproduces steady inputs exactly, settles monotonically, holds without enable, removes cycle-rate alternation (peak %0d) and resets",peak);
        $finish;
    end
endmodule

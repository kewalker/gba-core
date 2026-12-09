// Output low-pass for the GBA mix. The APU's output is a staircase: Direct
// Sound samples change at the game's mix rate and the PSG channels are
// square waves. The 48 kHz output point-samples it, so harmonics above
// 24 kHz fold back as grit and each step lands up to a sample early or late.
// Games commonly mix Direct Sound at about 13 kHz, so the held steps also
// carry mirror images of the music between about 6 and 13 kHz.
// Two cascaded one-pole stages smooth the mix before it is sampled. The
// cutoff was chosen by ear on hardware, not measured from a GBA's analog
// output, which differs between models and between speaker and headphones.
// Real hardware also requantizes the mix to 9 bits at 32.768 kHz (PWM);
// that stage is not modelled, so this output is somewhat cleaner.
//
// Each stage moves 1/128 of the way to its input per update: y += x - y/128
// on a value kept with seven fraction bits. The first stage updates every
// guest cycle (enable), a pole of about 20.9 kHz at 16.777216 MHz; the
// second updates every other guest cycle, about 10.4 kHz, which costs no
// extra state width. The pair is about -3 dB at 8.7 kHz, -5 dB at 12 kHz
// and -12 dB at 24 kHz. Running on guest cycles keeps the response tied to
// guest time in fast-forward. A steady input is reproduced exactly.
module gba_audio_lowpass (
    input wire clk,reset,enable,
    input wire signed [15:0] in_left,in_right,
    output wire signed [15:0] out_left,out_right
);
    localparam integer SHIFT=7;
    localparam integer W=16+SHIFT;
    reg signed [W-1:0] left_a=0,left_b=0,right_a=0,right_b=0;
    reg second_turn=0;
    wire signed [15:0] left_a_out=16'(left_a>>>SHIFT),right_a_out=16'(right_a>>>SHIFT);
    assign out_left=16'(left_b>>>SHIFT);
    assign out_right=16'(right_b>>>SHIFT);
    function automatic signed [W-1:0] pole(input signed [W-1:0] state,input signed [15:0] sample);
        pole=state-(state>>>SHIFT)+W'(sample);
    endfunction
    always @(posedge clk) begin
        if(reset) begin
            left_a<=0;left_b<=0;right_a<=0;right_b<=0;second_turn<=0;
        end else if(enable) begin
            second_turn<=!second_turn;
            left_a<=pole(left_a,in_left);
            right_a<=pole(right_a,in_right);
            if(second_turn) begin
                left_b<=pole(left_b,left_a_out);
                right_b<=pole(right_b,right_a_out);
            end
        end
    end
endmodule

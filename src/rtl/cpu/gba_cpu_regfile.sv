// Physical ARM register file for the CPU clock raise (milestone 1).
//
// 30 physical general registers (R0-R7, R8-R12 user and FIQ, R13/R14 for
// User/System, FIQ, IRQ, SVC, ABT and UND) in LUT-RAM, addressed by
// gba_cpu_regfile_index(). PC stays outside. READ_PORTS combinational read
// ports; two write ports, main and aux, where aux wins on the same index.
//
// Each write port owns one LUT-RAM bank, copied once per read port; a
// 30-entry live-value table records which bank last wrote each register.
// A register not written since reset reads as zero, as the flip-flop file
// it replaces was cleared by reset.
module gba_cpu_regfile #(parameter integer READ_PORTS=6) (
    input wire clk,reset,
    input wire [READ_PORTS*5-1:0] read_index,
    output wire [READ_PORTS*32-1:0] read_data,
    input wire main_enable,
    input wire [4:0] main_index,
    input wire [31:0] main_data,
    input wire aux_enable,
    input wire [4:0] aux_index,
    input wire [31:0] aux_data
);
    reg [29:0] written=0,aux_newest=0;
    wire main_write=main_enable && main_index<30 && !(aux_enable && aux_index==main_index);
    wire aux_write=aux_enable && aux_index<30;
    always @(posedge clk) begin
        if(reset) begin
            written<=0;aux_newest<=0;
        end else begin
            if(main_write) begin written[main_index]<=1;aux_newest[main_index]<=0; end
            if(aux_write) begin written[aux_index]<=1;aux_newest[aux_index]<=1; end
        end
    end
    genvar port;
    generate for(port=0;port<READ_PORTS;port=port+1) begin : read_ports
        (* ramstyle="MLAB, no_rw_check" *) reg [31:0] main_bank[0:31];
        (* ramstyle="MLAB, no_rw_check" *) reg [31:0] aux_bank[0:31];
        always @(posedge clk) begin
            if(main_write) main_bank[main_index]<=main_data;
            if(aux_write) aux_bank[aux_index]<=aux_data;
        end
        wire [4:0] index=read_index[port*5+:5];
        wire live=index<30 && written[index];
        assign read_data[port*32+:32]=!live ? 32'd0 : aux_newest[index] ? aux_bank[index] : main_bank[index];
    end endgenerate
endmodule


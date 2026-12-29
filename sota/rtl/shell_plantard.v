`timescale 1ns/1ps
`default_nettype none
module registered(input wire clk,rst_n,input wire [1:0] mode_sel,
 input wire [23:0] data_a,input wire [55:0] data_bp,output reg [23:0] data_out);
 reg [23:0] a; reg [55:0] bp; reg [1:0] m; wire [23:0] y;
 always @(posedge clk) begin a<=data_a; bp<=data_bp; m<=mode_sel; data_out<=y; end
 `DUT core(clk,rst_n,m,a,bp,y);
endmodule
`default_nettype wire

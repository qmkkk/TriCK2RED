`timescale 1ns/1ps
`default_nettype none
module registered(input wire clk,rst_n,bypass_canon,input wire [1:0] mode_sel,
 input wire [49:0] data_in, output reg [23:0] data_out);
 reg [49:0] x;
 reg [1:0] m;
 reg b;
 wire [23:0] y;
 always @(posedge clk) begin
   x<=data_in; m<=mode_sel;b<=bypass_canon;data_out<=y;
 end
 `DUT core(clk,rst_n,m,b,x,y);
endmodule
`default_nettype wire

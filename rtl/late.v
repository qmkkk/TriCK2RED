`timescale 1ns/1ps
`default_nettype none
// One physical carry chain with a programmable guard column.
module late_guard #(parameter H=12, SUB=0)(
 input wire split,input wire [2*H-1:0] a,b,output wire [2*H-1:0] y);
 wire [2*H:0] u = {a[2*H-1:H],(SUB!=0),a[H-1:0]};
 wire [2*H:0] v = {b[2*H-1:H],(SUB!=0 ? split : ~split),b[H-1:0]};
 wire [2*H:0] z = u + v + {{(2*H){1'b0}},(SUB!=0)};
 assign y={z[2*H:H+1],z[H-1:0]};
endmodule

// PRE: capture 3*l for K and the high word. P: finish k*l-s.
// T: sign extend P and subtract h. Each stage accepts one word per cycle.
module late_fold #(parameter SECOND=0, W=SECOND?34:50, H=SECOND?12:17)(
 input wire clk,rst_n,input wire [1:0] m,input wire bp,input wire [W-1:0] x,
 output reg [2*H-1:0] t,output reg [1:0] mo, output reg bo);
 localparam L=W/2;
 wire [7:0] l0=x[7:0],l1=x[L+7:L];
 reg [W-1:0] x1,x2;
 wire signed [W-1:0] dx = x2;
 wire signed [L-1:0] kx0=x2[L-1:0],kx1=x2[W-1:L];
 localparam FW=SECOND?17:29;
 wire signed [FW-1:0] fx=x2[FW-1:0];
 wire signed [2*H-1:0] hd=$signed(dx[W-1:13]);
 wire signed [H-1:0] hk0=$signed(kx0[L-1:8]),hk1=$signed(kx1[L-1:8]);
 wire signed [H-1:0] hf=$signed(fx[FW-1:12]);
 reg [9:0] triple0,triple1;
 reg [12:0] low;
 reg [7:0] upper;
 reg sign1;
 wire [2*H-1:0] h2=m2==1 ? {hk1,hk0} : m2==2 ? {{H{hf[H-1]}},hf} : hd;
 reg [1:0] m1,m2;
 reg b1,b2;
 wire kem=m1==1,fal=m1==2;
 wire [23:0] d = kem ? {{2{triple1[9]}},triple1,{2{triple0[9]}},triple0} :
                 fal ? {{12{low[11]}},low[11:0]} : {{11{low[12]}},low};
 wire [23:0] shift = kem ? {upper,3'd0,~upper[7],low[7:0],3'd0,~low[7]} :
                 fal ? {{10{low[11]}},low[11:0],1'b0,~low[11]} :
                       {low[12],low,9'd0,~low[12]};
 wire [23:0] a = {shift[23:1],sign1};
 wire [23:0] p;
 late_guard #(12,0) pre(kem,a,~d,p);
 reg [23:0] prod;
 wire [2*H-1:0] lp = m2==1 ? {{(H-12){prod[23]}},prod[23:12],{(H-12){prod[11]}},prod[11:0]} :
                            {{(2*H-24){prod[23]}},prod};
 wire [2*H-1:0] raw;
 late_guard #(H,1) main(m2==1,lp,~h2,raw);
 always @(posedge clk) begin
   triple0 <= {{2{l0[7]}},l0}+{l0[7],l0,1'b0};
   triple1 <= {{2{l1[7]}},l1}+{l1[7],l1,1'b0};
   low<=x[12:0]; upper<=l1;
   sign1<=~(m==1?x[7]:m==2?x[11]:x[12]);
   x1<=x; x2<=x1; prod<=p;
   t<=raw;
   b1<=bp; b2<=b1; bo<=b2;
 end
 always @(posedge clk or negedge rst_n)
   if(!rst_n) begin m1<=3; m2<=3; mo<=3;end
   else begin m1<=m; m2<=m1; mo<=m2;end
endmodule

module late7(input wire clk,rst_n,input wire [1:0] m,input wire bp,input wire [49:0] x,output wire [23:0] y);
 wire [33:0] t;
 wire [23:0] r,z;
 wire [1:0] m1,m2;
 wire b1,b2;
 late_fold #(0) f1(clk,rst_n,m,bp,x,t,m1,b1);
 late_fold #(1) f2(clk,rst_n,m1,b1,t,r,m2,b2);
 wire k=m2==1,f=m2==2;
 wire [23:0] bias = b2 ? 24'd0 :
       k ? {r[23]?12'd3329:12'd0,r[11]?12'd3329:12'd0} :
       f ? (r[13]?24'd12289:24'd0) : (r[23]?24'd8380417:24'd0);
 late_guard #(12,0) corr(k,r,bias,z);
 assign y=m2==3 ? 24'b0 : f ? {10'd0,z[13:0]} : z;
endmodule
`default_nettype wire


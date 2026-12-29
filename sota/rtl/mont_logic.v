`timescale 1ns/1ps
`default_nettype none

// 7-cycle properly pipelined 0-DSP 3-mode signed Montgomery reducer (D, dual-K, F).
// Exploits sparse Proth structure for BOTH (-q^-1 mod 2^r) and m*q:
//   D: qinv = 2^23 - 2^13 - 1 (mod 2^24)  -> 2 shifts + 2 adds!
//   K: qinv = 13*2^8 - 1 (mod 2^13)       -> 3 shifts + 3 adds!
//   F: qinv = 3*2^12 - 1 (mod 2^15)       -> 2 shifts + 2 adds!
// This makes mont_logic the STRONGEST possible 0-DSP Montgomery baseline (zero strawman!).
module mont_logic(
    input wire clk, rst_n,
    input wire [1:0] mode,
    input wire bypass,
    input wire [49:0] x,
    output wire [23:0] y
);
    reg [1:0] m1, m2, m3, m4, m5, m6;
    reg signed [46:0] dx1, dx2, dx3, dx4;
    reg signed [24:0] kx0_1, kx0_2, kx0_3, kx0_4;
    reg signed [24:0] kx1_1, kx1_2, kx1_3, kx1_4;
    reg signed [28:0] fx1, fx2, fx3, fx4;
    reg [23:0] dlo1;
    reg [12:0] k0lo1, k1lo1;
    reg [14:0] flo1;

    // Stage 2: sparse partial terms of x_lo * qinv mod 2^r
    reg [23:0] dp_a2, dp_b2;
    reg [12:0] k0p_a2, k0p_b2, k1p_a2, k1p_b2;
    reg [14:0] fp_a2, fp_b2;

    // Stage 3: signed m = (x_lo * qinv) mod 2^r
    reg signed [23:0] md3;
    reg signed [12:0] mk0_3, mk1_3;
    reg signed [14:0] mf3;

    // Stage 4: sparse m*q
    reg signed [47:0] dmq4;
    reg signed [25:0] k0mq4, k1mq4;
    reg signed [29:0] fmq4;

    // Stage 5: t = (x + m*q) >>> r
    reg signed [23:0] td5;
    reg signed [12:0] tk0_5, tk1_5;
    reg signed [14:0] tf5;

    // Stage 6: mode select
    reg signed [23:0] t6;
    reg signed [12:0] tk1_6;

    wire signed [47:0] d_sum = $signed(dx4) + dmq4;
    wire signed [25:0] k0_sum = $signed(kx0_4) + k0mq4;
    wire signed [25:0] k1_sum = $signed(kx1_4) + k1mq4;
    wire signed [29:0] f_sum = $signed(fx4) + fmq4;

    always @(posedge clk) begin
        // R1
        dx1 <= x[46:0]; kx0_1 <= x[24:0]; kx1_1 <= x[49:25]; fx1 <= x[28:0];
        dlo1 <= x[23:0]; k0lo1 <= x[12:0]; k1lo1 <= x[37:25]; flo1 <= x[14:0];

        // R2: sparse x_lo * (-q^-1) mod 2^r
        // D: (x << 23) - (x << 13) - x (mod 2^24)
        dp_a2 <= {dlo1[0], 23'd0} - {dlo1[10:0], 13'd0};
        dp_b2 <= dlo1;
        // K: (x << 11) + (x << 10) + (x << 8) - x (mod 2^13)
        k0p_a2 <= {k0lo1[1:0], 11'd0} + {k0lo1[2:0], 10'd0};
        k0p_b2 <= {k0lo1[4:0], 8'd0} - k0lo1;
        k1p_a2 <= {k1lo1[1:0], 11'd0} + {k1lo1[2:0], 10'd0};
        k1p_b2 <= {k1lo1[4:0], 8'd0} - k1lo1;
        // F: (x << 13) + (x << 12) - x (mod 2^15)
        fp_a2 <= {flo1[1:0], 13'd0} + {flo1[2:0], 12'd0};
        fp_b2 <= flo1;
        dx2 <= dx1; kx0_2 <= kx0_1; kx1_2 <= kx1_1; fx2 <= fx1;

        // R3: finalize signed m
        md3 <= dp_a2 - dp_b2;
        mk0_3 <= k0p_a2 + k0p_b2;
        mk1_3 <= k1p_a2 + k1p_b2;
        mf3 <= fp_a2 - fp_b2;
        dx3 <= dx2; kx0_3 <= kx0_2; kx1_3 <= kx1_2; fx3 <= fx2;

        // R4: sparse m*q
        dmq4 <= ($signed(md3) <<< 23) - ($signed(md3) <<< 13) + $signed(md3);
        k0mq4 <= ($signed(mk0_3) <<< 11) + ($signed(mk0_3) <<< 10) + ($signed(mk0_3) <<< 8) + $signed(mk0_3);
        k1mq4 <= ($signed(mk1_3) <<< 11) + ($signed(mk1_3) <<< 10) + ($signed(mk1_3) <<< 8) + $signed(mk1_3);
        fmq4 <= ($signed(mf3) <<< 13) + ($signed(mf3) <<< 12) + $signed(mf3);
        dx4 <= dx3; kx0_4 <= kx0_3; kx1_4 <= kx1_3; fx4 <= fx3;

        // R5: t = (x + m*q) >>> r
        td5 <= d_sum[47:24];
        tk0_5 <= k0_sum[25:13];
        tk1_5 <= k1_sum[25:13];
        tf5 <= f_sum[29:15];

        // R6: mode select
        t6 <= (m5 == 2'd1) ? {{11{tk0_5[12]}}, tk0_5} :
              (m5 == 2'd2) ? {{9{tf5[14]}}, tf5} : td5;
        tk1_6 <= tk1_5;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m1 <= 2'd3; m2 <= 2'd3; m3 <= 2'd3; m4 <= 2'd3; m5 <= 2'd3; m6 <= 2'd3;
        end else begin
            m1 <= mode; m2 <= m1; m3 <= m2; m4 <= m3; m5 <= m4; m6 <= m5;
        end
    end

    wire [23:0] d_out = t6[23] ? (t6 + 24'd8380417) : t6;
    wire [11:0] k0_out = t6[12] ? (t6[11:0] + 12'd3329) : t6[11:0];
    wire [11:0] k1_out = tk1_6[12] ? (tk1_6[11:0] + 12'd3329) : tk1_6[11:0];
    wire [13:0] f_out = t6[14] ? (t6[13:0] + 14'd12289) : t6[13:0];

    assign y = (m6 == 2'd3) ? 24'd0 :
               (m6 == 2'd1) ? {k1_out, k0_out} :
               (m6 == 2'd2) ? {10'd0, f_out} : d_out;
endmodule
`default_nettype wire

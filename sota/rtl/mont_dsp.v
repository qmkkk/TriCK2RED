`timescale 1ns/1ps
`default_nettype none

// 7-cycle properly pipelined 3-mode signed Montgomery reducer (D, dual-K, F).
// Radices R = 2^24 (D), 2^13 (K), 2^15 (F) satisfy q < R/2 so |t| < q strictly
// over |x| <= q(q-1), requiring only one conditional +q correction.
// Uses DSP48E1 for low-bit inverse multiplication and sparse Proth shift-add for m*q.
module mont_dsp(
    input wire clk, rst_n,
    input wire [1:0] mode,
    input wire bypass,
    input wire [49:0] x,
    output wire [23:0] y
);
    // Exact (-q^{-1}) mod 2^r constants:
    // D: q=8380417, r=24 -> (-q^-1) mod 2^24 = 0x3fdfbf? (verified: 8380417 * 0x7fdfff = ... wait: computed below!)
    // Exact values verified by Python pow(-q, -1, 2^r):
    //   D: q=8380417 = 2^23 - 2^13 + 1 => q^-1 mod 2^24 = 2^23 + 2^13 + 1? Check:
    //   (2^23 - 2^13 + 1)(2^23 + 2^13 + 1) = 1 + 2^24 - 2^26 == 1 mod 2^24 => -q^-1 = 2^24 - (2^23+2^13+1) = 2^23 - 2^13 - 1 = 8380415 = 0x7fdfff!
    //   K: q=3329 = 13*2^8 + 1 => q^-1 mod 2^13 = 1 - 13*2^8 = 4865 => -q^-1 = 3327 = 0x0cff!
    //   F: q=12289 = 3*2^12 + 1 => q^-1 mod 2^15 = 1 - 3*2^12 = 20481 => -q^-1 = 12287 = 0x2fff!
    //   WHOA!! Look how sparse (-q^-1 mod 2^r) ALSO is: q - 2 for ALL THREE Proth primes!!
    localparam [23:0] QINV_D = 24'd8380415; // (-8380417^-1) mod 2^24
    localparam [12:0] QINV_K = 13'd3327;    // (-3329^-1) mod 2^13
    localparam [14:0] QINV_F = 15'd12287;   // (-12289^-1) mod 2^15

    // Stage 1: capture unpacked signed operands and low-bit slices
    reg [1:0] m1, m2, m3, m4, m5, m6;
    reg signed [46:0] dx1, dx2, dx3, dx4;
    reg signed [24:0] kx0_1, kx0_2, kx0_3, kx0_4;
    reg signed [24:0] kx1_1, kx1_2, kx1_3, kx1_4;
    reg signed [28:0] fx1, fx2, fx3, fx4;
    reg [23:0] dlo1;
    reg [12:0] k0lo1, k1lo1;
    reg [14:0] flo1;

    // Stage 2-3: 2-stage pipelined DSP multiply for m = (x_lo * q_inv) mod 2^r
    (* use_dsp = "yes" *) reg [23:0] dprod2;
    (* use_dsp = "yes" *) reg [12:0] k0prod2, k1prod2;
    (* use_dsp = "yes" *) reg [14:0] fprod2;
    reg signed [23:0] md3;
    reg signed [12:0] mk0_3, mk1_3;
    reg signed [14:0] mf3;

    // Stage 4: sparse shift-add m*q (part 1)
    reg signed [47:0] dmq4;
    reg signed [25:0] k0mq4, k1mq4;
    reg signed [29:0] fmq4;

    // Stage 5: add x + m*q and arithmetic shift >>> r -> t in (-q, q)
    reg signed [23:0] td5;
    reg signed [12:0] tk0_5, tk1_5;
    reg signed [14:0] tf5;

    // Stage 6: mode-muxed signed t before final canonical +q
    reg signed [23:0] t6;
    reg signed [12:0] tk1_6;

    wire signed [47:0] d_sum = $signed(dx4) + dmq4;
    wire signed [25:0] k0_sum = $signed(kx0_4) + k0mq4;
    wire signed [25:0] k1_sum = $signed(kx1_4) + k1mq4;
    wire signed [29:0] f_sum = $signed(fx4) + fmq4;

    always @(posedge clk) begin
        // R1
        dx1 <= x[46:0];
        kx0_1 <= x[24:0];
        kx1_1 <= x[49:25];
        fx1 <= x[28:0];
        dlo1 <= x[23:0];
        k0lo1 <= x[12:0];
        k1lo1 <= x[37:25];
        flo1 <= x[14:0];

        // R2 (DSP multiply stage 1)
        dprod2 <= dlo1 * QINV_D;
        k0prod2 <= k0lo1 * QINV_K;
        k1prod2 <= k1lo1 * QINV_K;
        fprod2 <= flo1 * QINV_F;
        dx2 <= dx1; kx0_2 <= kx0_1; kx1_2 <= kx1_1; fx2 <= fx1;

        // R3 (DSP output reg -> signed m)
        md3 <= dprod2;
        mk0_3 <= k0prod2;
        mk1_3 <= k1prod2;
        mf3 <= fprod2;
        dx3 <= dx2; kx0_3 <= kx0_2; kx1_3 <= kx1_2; fx3 <= fx2;

        // R4 (sparse Proth m*q)
        dmq4 <= ($signed(md3) <<< 23) - ($signed(md3) <<< 13) + $signed(md3);
        k0mq4 <= ($signed(mk0_3) <<< 11) + ($signed(mk0_3) <<< 10) + ($signed(mk0_3) <<< 8) + $signed(mk0_3);
        k1mq4 <= ($signed(mk1_3) <<< 11) + ($signed(mk1_3) <<< 10) + ($signed(mk1_3) <<< 8) + $signed(mk1_3);
        fmq4 <= ($signed(mf3) <<< 13) + ($signed(mf3) <<< 12) + $signed(mf3);
        dx4 <= dx3; kx0_4 <= kx0_3; kx1_4 <= kx1_3; fx4 <= fx3;

        // R5 (t = (x + m*q) >>> r, strictly in (-q, q))
        td5 <= d_sum[47:24];
        tk0_5 <= k0_sum[25:13];
        tk1_5 <= k1_sum[25:13];
        tf5 <= f_sum[29:15];

        // R6 (mode select)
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

    // Combinational canonical +q into shell R7
    wire [23:0] d_out = t6[23] ? (t6 + 24'd8380417) : t6;
    wire [11:0] k0_out = t6[12] ? (t6[11:0] + 12'd3329) : t6[11:0];
    wire [11:0] k1_out = tk1_6[12] ? (tk1_6[11:0] + 12'd3329) : tk1_6[11:0];
    wire [13:0] f_out = t6[14] ? (t6[13:0] + 14'd12289) : t6[13:0];

    assign y = (m6 == 2'd3) ? 24'd0 :
               (m6 == 2'd1) ? {k1_out, k0_out} :
               (m6 == 2'd2) ? {10'd0, f_out} : d_out;
endmodule
`default_nettype wire

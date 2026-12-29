`timescale 1ns/1ps
`default_nettype none

// 7-cycle properly pipelined 0-DSP KaLi-style unified D + dual-K direct reducer.
// Exploits 2^23 == 2^13 - 1 (mod q_D) and 2^12 == 2^9 + 2^8 - 1 (mod q_K)
// with shared bit-12 carry-muxed final canonical correction (D + dual-K only, no F).
module kali_shared(
    input wire clk, rst_n,
    input wire [1:0] mode,
    input wire bypass,
    input wire [49:0] x,
    output wire [23:0] y
);
    reg [1:0] m1, m2, m3, m4, m5, m6;

    // D path: 47-bit signed x -> 3 shift-add folds -> (-q_D, 2*q_D)
    // Fold 1: x = hi[23:0]*2^23 + lo[22:0] -> t1 = lo + (hi<<13) - hi (38b signed)
    // Fold 2: t1 = hi1[14:0]*2^23 + lo1[22:0] -> t2 = lo1 + (hi1<<13) - hi1 (29b signed)
    // Fold 3: t2 = hi2[5:0]*2^23 + lo2[22:0] -> t3 = lo2 + (hi2<<13) - hi2 (25b signed, in (-q_D, 2*q_D))
    reg signed [23:0] d_hi1;
    reg [22:0] d_lo1;
    reg signed [37:0] d_t1_2;
    reg signed [14:0] d_hi3;
    reg [22:0] d_lo3;
    reg signed [28:0] d_t2_4;
    reg signed [25:0] d_t3_5;
    reg signed [24:0] d_t4_6;

    // Dual-K path: 25-bit signed x_k -> 3 folds using 2^12 == 767 = 512 + 256 - 1 (mod 3329) + small LUT
    // Fold 1: x_k = hi[12:0]*2^12 + lo[11:0] -> s1 = lo + 767*hi (23b signed, |s1| <= 3,145,728)
    // Fold 2: s1 = hi1[10:0]*2^12 + lo1[11:0] -> s2 = lo1 + 767*hi1 (21b signed, |s2| <= 593,000)
    // Fold 3: s2 = hi2[8:0]*2^12 + lo2[11:0] -> s3 = lo2 + 767*hi2 (18b signed, |s3| <= 115,000)
    // Fold 4: s3 = hi3[5:0]*2^12 + lo3[11:0] -> s4 = lo3 + 767*hi3 (16b signed, |s4| <= 24,576)
    // Fold 5: s4 = hi4[3:0]*2^12 + lo4[11:0] -> s5 = lo4 + 767*hi4 (14b signed, in (-5000, +8000) -> +/-q or +/-2q)
    // Wait: let's do s5 -> single exact reduction in R6 so R6 output is in (-q_K, q_K) or (-q_K, 2*q_K)!
    // Check: |hi4| <= 6 => 767*6 = 4602, lo4 in [0,4095], so s5 in [-4602, 8697] -> at most +2q or -2q!
    // Even cleaner: in R5, hi4 in [-6, 6] has ONLY 13 values! A 4-bit LUT maps (hi4 * 4096) mod 3329 in [0, 3328],
    // so s5 = lo4 + LUT(hi4) in [0, 4095 + 3328] = [0, 7423] < 3*3329, and if >= 6658 sub 6658, else if >= 3329 sub 3329!
    reg signed [12:0] k0_hi1, k1_hi1;
    reg [11:0] k0_lo1, k1_lo1;
    reg signed [22:0] k0_s1_2, k1_s1_2;
    reg signed [20:0] k0_s2_3, k1_s2_3;
    reg signed [17:0] k0_s3_4, k1_s3_4;
    reg signed [15:0] k0_s4_5, k1_s4_5;
    reg [13:0] k0_s5_6, k1_s5_6;

    function [11:0] k_hi4_mod;
        input signed [3:0] h;
        begin
            case (h)
                -4'sd8: k_hi4_mod = 12'd522;
                -4'sd7: k_hi4_mod = 12'd1289;
                -4'sd6: k_hi4_mod = 12'd2056;
                -4'sd5: k_hi4_mod = 12'd2823;
                -4'sd4: k_hi4_mod = 12'd261;
                -4'sd3: k_hi4_mod = 12'd1028;
                -4'sd2: k_hi4_mod = 12'd1795;
                -4'sd1: k_hi4_mod = 12'd2562;
                 4'sd0: k_hi4_mod = 12'd0;
                 4'sd1: k_hi4_mod = 12'd767;
                 4'sd2: k_hi4_mod = 12'd1534;
                 4'sd3: k_hi4_mod = 12'd2301;
                 4'sd4: k_hi4_mod = 12'd3068;
                 4'sd5: k_hi4_mod = 12'd506;
                 4'sd6: k_hi4_mod = 12'd1273;
                 4'sd7: k_hi4_mod = 12'd2040;
            endcase
        end
    endfunction

    wire signed [10:0] k0_h1 = k0_s1_2[22:12];
    wire signed [10:0] k1_h1 = k1_s1_2[22:12];
    wire signed [8:0]  k0_h2 = k0_s2_3[20:12];
    wire signed [8:0]  k1_h2 = k1_s2_3[20:12];
    wire signed [5:0]  k0_h3 = k0_s3_4[17:12];
    wire signed [5:0]  k1_h3 = k1_s3_4[17:12];
    wire signed [3:0]  k0_h4 = k0_s4_5[15:12];
    wire signed [3:0]  k1_h4 = k1_s4_5[15:12];
    wire signed [5:0]  d_h2  = d_t2_4[28:23];

    // Reduce d_t3_5 (in [-262144, 8642559] subset (-q_D, 2*q_D)) cleanly in R6
    wire signed [25:0] d_adj = (d_t3_5 < 0) ? (d_t3_5 + 26'sd8380417) :
                               (d_t3_5 >= 26'sd8380417) ? (d_t3_5 - 26'sd8380417) : d_t3_5;

    always @(posedge clk) begin
        // R1: unpack
        d_hi1 <= x[46:23];
        d_lo1 <= x[22:0];
        k0_hi1 <= x[24:12];
        k0_lo1 <= x[11:0];
        k1_hi1 <= x[49:37];
        k1_lo1 <= x[36:25];

        // R2: Fold 1
        d_t1_2 <= $signed({1'b0, d_lo1}) + ($signed(d_hi1) <<< 13) - $signed(d_hi1);
        k0_s1_2 <= $signed({1'b0, k0_lo1}) + ($signed(k0_hi1) <<< 9) + ($signed(k0_hi1) <<< 8) - $signed(k0_hi1);
        k1_s1_2 <= $signed({1'b0, k1_lo1}) + ($signed(k1_hi1) <<< 9) + ($signed(k1_hi1) <<< 8) - $signed(k1_hi1);

        // R3: D capture for fold 2; K fold 2
        d_hi3 <= d_t1_2[37:23];
        d_lo3 <= d_t1_2[22:0];
        k0_s2_3 <= $signed({1'b0, k0_s1_2[11:0]}) + ($signed(k0_h1) <<< 9) + ($signed(k0_h1) <<< 8) - $signed(k0_h1);
        k1_s2_3 <= $signed({1'b0, k1_s1_2[11:0]}) + ($signed(k1_h1) <<< 9) + ($signed(k1_h1) <<< 8) - $signed(k1_h1);

        // R4: D fold 2; K fold 3
        d_t2_4 <= $signed({1'b0, d_lo3}) + ($signed(d_hi3) <<< 13) - $signed(d_hi3);
        k0_s3_4 <= $signed({1'b0, k0_s2_3[11:0]}) + ($signed(k0_h2) <<< 9) + ($signed(k0_h2) <<< 8) - $signed(k0_h2);
        k1_s3_4 <= $signed({1'b0, k1_s2_3[11:0]}) + ($signed(k1_h2) <<< 9) + ($signed(k1_h2) <<< 8) - $signed(k1_h2);

        // R5: D fold 3; K fold 4
        d_t3_5 <= $signed({1'b0, d_t2_4[22:0]}) + ($signed(d_h2) <<< 13) - $signed(d_h2);
        k0_s4_5 <= $signed({1'b0, k0_s3_4[11:0]}) + ($signed(k0_h3) <<< 9) + ($signed(k0_h3) <<< 8) - $signed(k0_h3);
        k1_s4_5 <= $signed({1'b0, k1_s3_4[11:0]}) + ($signed(k1_h3) <<< 9) + ($signed(k1_h3) <<< 8) - $signed(k1_h3);

        // R6: D pre-correction; K LUT fold -> [0, 7423]
        d_t4_6 <= d_adj[24:0];
        k0_s5_6 <= {2'b0, k0_s4_5[11:0]} + {2'b0, k_hi4_mod(k0_h4)};
        k1_s5_6 <= {2'b0, k1_s4_5[11:0]} + {2'b0, k_hi4_mod(k1_h4)};
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m1 <= 2'd3; m2 <= 2'd3; m3 <= 2'd3; m4 <= 2'd3; m5 <= 2'd3; m6 <= 2'd3;
        end else begin
            m1 <= mode; m2 <= m1; m3 <= m2; m4 <= m3; m5 <= m4; m6 <= m5;
        end
    end

    // Shared bit-12 carry-muxed final canonical adjustment (KaLi-style bit-12 carry break)
    wire is_k = (m6 == 2'd1);
    wire k0_ge2q = (k0_s5_6 >= 14'd6658);
    wire k0_ge1q = (k0_s5_6 >= 14'd3329);
    wire k1_ge2q = (k1_s5_6 >= 14'd6658);
    wire k1_ge1q = (k1_s5_6 >= 14'd3329);
    wire d_neg = d_t4_6[24];
    wire d_ge = (!d_neg) && (d_t4_6 >= 25'sd8380417);

    wire [11:0] lo_a = is_k ? k0_s5_6[11:0] : d_t4_6[11:0];
    wire [11:0] hi_a = is_k ? k1_s5_6[11:0] : d_t4_6[23:12];
    wire [11:0] lo_b = is_k ? (k0_ge2q ? 12'd1534 : k0_ge1q ? 12'd767 : 12'd0) :
                       (d_neg ? 12'h001 : d_ge ? 12'hfff : 12'd0);
    wire [11:0] hi_b = is_k ? (k1_ge2q ? 12'd1534 : k1_ge1q ? 12'd767 : 12'd0) :
                       (d_neg ? 12'h7fe : d_ge ? 12'h801 : 12'd0);
    // Note: for K, subtracting 3329 mod 2^12 == adding (4096 - 3329) = 767; subtracting 6658 mod 2^12 == adding 1534!
    // For D, +8380417 = 24'h7fe001; -8380417 (2's comp) = 24'h801fff!
    wire [12:0] sum_lo = {1'b0, lo_a} + {1'b0, lo_b};
    wire c_hi = is_k ? 1'b0 : sum_lo[12];
    wire [11:0] sum_hi = hi_a + hi_b + {11'd0, c_hi};

    assign y = (m6 == 2'd3) ? 24'd0 : {sum_hi, sum_lo[11:0]};
endmodule
`default_nettype wire

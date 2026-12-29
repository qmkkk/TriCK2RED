`timescale 1ns/1ps
`default_nettype none

// 10-cycle properly pipelined Unified Improved Plantard Modular Multiplier
// (Huang et al., TCHES 2022 / Chen et al., IEEE TC 2026).
// Shares exactly 4 DSP48E1 blocks between:
//   - D mode:      23 x 48 (low 48b) with l=24, alpha=1 (q_D = 8,380,417)
//   - Dual-K mode: 2 x (12 x 28, low 28b) with l=14, alpha=1 (q_K = 3,329)
// Reduction tail ((P >> l) + 2) * q >> l uses 0-DSP sparse Proth shift-add.
// Total latency: R0 (shell) + 8 internal stages (R1..R8 -> combinational -> R9/R10)
// Wait: let's match EXACT 10-cycle latency of center4/6 and lookup4/6:
//   shell_plantard captures inputs at R0 (1 cycle) and registers data_out at R10 (1 cycle),
//   so plantard_core has 8 internal register stages (R1..R8 -> R9? Let's verify in TB:
//   center4/lookup4: shell.v has x<=data_in (R1), a0/b0<=x (R2), p0<=a0*b0 (R3), core has 6 regs (R4..R9), data_out<=out (R10) = 10 cycles!).
//   Therefore shell_plantard (R0 + data_out = 2 regs) + plantard_core (8 internal regs) = EXACTLY 10 CYCLES!
module plantard4(input wire clk, rst_n, input wire [1:0] mode, input wire [23:0] a, input wire [55:0] bp, output wire [23:0] y);
    plantard_core u_core(clk, rst_n, mode, a, bp, y);
endmodule

module plantard6(input wire clk, rst_n, input wire [1:0] mode, input wire [23:0] a, input wire [55:0] bp, output wire [23:0] y);
    plantard_core u_core(clk, rst_n, mode, a, bp, y);
endmodule

module plantard_core(
    input wire clk, rst_n,
    input wire [1:0] mode,
    input wire [23:0] a,
    input wire [55:0] bp,
    output wire [23:0] y
);
    // 8 internal pipeline stages (s1..s8) + 2 shell registers = 10 cycles total
    reg k1, k2, k3, k4, k5, k6, k7, k8;

    // Stage 1: mux operands into 4 shared 17x24 DSP48E1 lanes
    reg [16:0] da0_1, da1_1, da2_1, da3_1;
    reg [23:0] db0_1, db1_1, db2_1, db3_1;

    // Stage 2-3: 2-stage pipelined DSP48E1 products (M-reg + P-reg)
    (* use_dsp = "yes" *) reg [40:0] p0_2, p1_2, p2_2, p3_2;
    reg [40:0] p0_3, p1_3, p2_3, p3_3;

    // Stage 4: partial product accumulation (stage 1)
    reg [47:0] d_acc_a4, d_acc_b4;
    reg [27:0] k0_p4, k1_p4;

    // Stage 5: finalize low-2l product high half -> t = (P >> l) + 2
    reg [24:0] d_t5;
    reg [14:0] k0_t5, k1_t5;

    // Stage 6: 0-DSP sparse shift-add t * q (part 1)
    reg [48:0] d_q_a6;
    reg [24:0] d_t6;
    reg [28:0] k0_q_a6, k0_q_b6, k1_q_a6, k1_q_b6;

    // Stage 7: finalize r = (t * q) >> l
    reg [24:0] d_r7;
    reg [14:0] k0_r7, k1_r7;

    // Stage 8: conditional canonical subtraction r >= q ? r - q : r
    reg [23:0] y8;

    wire [47:0] d_prod_w = d_acc_a4 + d_acc_b4;
    wire [48:0] d_tq_w = d_q_a6 - {11'd0, d_t6, 13'd0};
    wire [28:0] k0_tq_w = k0_q_a6 + k0_q_b6;
    wire [28:0] k1_tq_w = k1_q_a6 + k1_q_b6;

    wire [23:0] d_can = (d_r7 >= 25'd8380417) ? (d_r7 - 25'd8380417) : d_r7[23:0];
    wire [11:0] k0_can = (k0_r7 >= 15'd3329) ? (k0_r7 - 15'd3329) : k0_r7[11:0];
    wire [11:0] k1_can = (k1_r7 >= 15'd3329) ? (k1_r7 - 15'd3329) : k1_r7[11:0];

    always @(posedge clk) begin
        // S1: 4-DSP operand sharing
        // D: a = {a[22:17](6b), a[16:0](17b)}, bp = {bp[47:24](24b), bp[23:0](24b)}
        // K: a0[11:0]*{bp0[27:16](12b), bp0[15:0](16b)}, a1[11:0]*{bp1[27:16](12b), bp1[15:0](16b)}
        if (!mode[0]) begin
            da0_1 <= a[16:0];            db0_1 <= bp[23:0];
            da1_1 <= a[16:0];            db1_1 <= bp[47:24];
            da2_1 <= {11'd0, a[22:17]};  db2_1 <= bp[23:0];
            da3_1 <= {11'd0, a[22:17]};  db3_1 <= bp[47:24];
        end else begin
            da0_1 <= {5'd0, a[11:0]};    db0_1 <= {8'd0, bp[15:0]};
            da1_1 <= {5'd0, a[11:0]};    db1_1 <= {12'd0, bp[27:16]};
            da2_1 <= {5'd0, a[23:12]};   db2_1 <= {8'd0, bp[43:28]};
            da3_1 <= {5'd0, a[23:12]};   db3_1 <= {12'd0, bp[55:44]};
        end

        // S2: DSP multiply stage 1
        p0_2 <= da0_1 * db0_1;
        p1_2 <= da1_1 * db1_1;
        p2_2 <= da2_1 * db2_1;
        p3_2 <= da3_1 * db3_1;

        // S3: DSP output register stage 2
        p0_3 <= p0_2; p1_3 <= p1_2; p2_3 <= p2_2; p3_3 <= p3_2;

        // S4: partial product combine (mod 2^48 for D; mod 2^28 for each K lane)
        d_acc_a4 <= {7'd0, p0_3} + {p1_3[23:0], 24'd0};
        d_acc_b4 <= {p2_3[30:0], 17'd0} + {p3_3[6:0], 41'd0};
        k0_p4 <= p0_3[27:0] + {p1_3[11:0], 16'd0};
        k1_p4 <= p2_3[27:0] + {p3_3[11:0], 16'd0};

        // S5: t = (P >> l) + 2
        d_t5 <= {1'b0, d_prod_w[47:24]} + 25'd2;
        k0_t5 <= {1'b0, k0_p4[27:14]} + 15'd2;
        k1_t5 <= {1'b0, k1_p4[27:14]} + 15'd2;

        // S6: sparse t * q (part 1)
        // D: (t << 23) + t - (t << 13)
        d_q_a6 <= {1'b0, d_t5, 23'd0} + {24'd0, d_t5};
        d_t6 <= d_t5;
        // K: (t << 11) + (t << 10) + (t << 8) + t
        k0_q_a6 <= {3'd0, k0_t5, 11'd0} + {4'd0, k0_t5, 10'd0};
        k0_q_b6 <= {6'd0, k0_t5, 8'd0} + {14'd0, k0_t5};
        k1_q_a6 <= {3'd0, k1_t5, 11'd0} + {4'd0, k1_t5, 10'd0};
        k1_q_b6 <= {6'd0, k1_t5, 8'd0} + {14'd0, k1_t5};

        // S7: r = (t * q) >> l
        d_r7 <= d_tq_w[48:24];
        k0_r7 <= k0_tq_w[28:14];
        k1_r7 <= k1_tq_w[28:14];

        // S8: canonical correction
        y8 <= k7 ? {k1_can, k0_can} : d_can;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            k1 <= 1'b0; k2 <= 1'b0; k3 <= 1'b0; k4 <= 1'b0;
            k5 <= 1'b0; k6 <= 1'b0; k7 <= 1'b0; k8 <= 1'b0;
        end else begin
            k1 <= mode[0]; k2 <= k1; k3 <= k2; k4 <= k3;
            k5 <= k4; k6 <= k5; k7 <= k6; k8 <= k7;
        end
    end

    assign y = y8;
endmodule
`default_nettype wire

//=============================================================================
// File    : sa_postproc.v
// Project : sa_int8_45nm v2
// Type    : Per-column post-processing lane: bias, requant, ReLU, bypass
//
//   P1 : s   = acc + bias                               (33 bit, exact)
//   P2 : pl  = s * M[7:0],  ph = s * M[15:8]            (two 33x9 products)
//        byp = sat32(s), ReLU -> max(byp, 0)            (BYPASS result)
//   P3 : t   = pl + (ph << 8) + rnd,  rnd = S ? 1 << (S-1) : 0
//        (rnd is decoded once per commit in sa_core: cfg_rnd. Decoding it
//         here from S put a 5-bit decoder in front of the 50-bit adder,
//         the critical path of the first synthesis trial)
//   P4 : (combinational, registered by sa_outbuf)
//        y8  = clamp((t >>> S) + ZP, lo, 127),  lo = ReLU ? ZP : -128
//        y   = BYPASS ? byp : sign-extended y8
//
// Spec: M unsigned 16 bit, S = 0..31, ZP signed 8 bit, round half up.
// cfg_* come from the active configuration registers in sa_core: they only
// change while the core is idle (no row inside this pipeline).
// Datapath flops have no reset; the valid bits do.
//=============================================================================
`timescale 1ns/1ps
`default_nettype none

module sa_postproc #(
    parameter integer ACC_W = 19,
    parameter integer OUT_W = 32
) (
    input  wire                    clk,
    input  wire                    rst_n,
    input  wire                    en,
    input  wire                    in_v,
    input  wire [ACC_W-1:0]        acc,        // signed column result
    input  wire [31:0]             cfg_bias,   // signed
    input  wire [15:0]             cfg_mult,   // unsigned M
    input  wire [4:0]              cfg_shift,  // S
    input  wire [30:0]             cfg_rnd,    // S ? 1 << (S-1) : 0 (pre-decoded)
    input  wire [7:0]              cfg_zp,     // signed
    input  wire                    cfg_relu,
    input  wire                    cfg_bypass,
    output wire                    out_v,      // y is valid (P3 holds a row)
    output wire [OUT_W-1:0]        y
);

    localparam integer SW = 33;           // s width: 32-bit bias + 19-bit acc
    localparam integer PW = SW + 9;       // s * 9-bit signed {0, M byte}
    localparam integer TW = SW + 17;      // s * 17-bit signed {0, M}

    //-------------------------------------------------------------------------
    // P1: bias
    //-------------------------------------------------------------------------
    reg              v1, v2, v3;
    reg signed [SW-1:0] s_q;

    wire signed [SW-1:0] acc_x  = {{(SW-ACC_W){acc[ACC_W-1]}}, acc};
    wire signed [SW-1:0] bias_x = {cfg_bias[31], cfg_bias};

    always @(posedge clk) begin
        if (en && in_v) s_q <= acc_x + bias_x;
    end

    //-------------------------------------------------------------------------
    // P2: two partial products + bypass value
    //-------------------------------------------------------------------------
    reg signed [PW-1:0] pl_q;
    reg signed [PW-1:0] ph_q;
    reg        [31:0]   byp2_q;

    // operands extended to the product width (explicit, lint-clean)
    wire signed [PW-1:0] s_xp = {{(PW-SW){s_q[SW-1]}}, s_q};
    wire signed [PW-1:0] m_lo = {{(PW-8){1'b0}}, cfg_mult[7:0]};
    wire signed [PW-1:0] m_hi = {{(PW-8){1'b0}}, cfg_mult[15:8]};

    // saturate the 33-bit sum to int32, optional ReLU
    wire        s_pos_ovf = !s_q[SW-1] &&  s_q[SW-2];   // > 2^31 - 1
    wire        s_neg_ovf =  s_q[SW-1] && !s_q[SW-2];   // < -2^31
    wire [31:0] s_sat     = s_pos_ovf ? 32'h7FFF_FFFF :
                            s_neg_ovf ? 32'h8000_0000 : s_q[31:0];
    wire [31:0] byp_val   = (cfg_relu && s_sat[31]) ? 32'd0 : s_sat;

    always @(posedge clk) begin
        if (en && v1) begin
            pl_q   <= s_xp * m_lo;
            ph_q   <= s_xp * m_hi;
            byp2_q <= byp_val;
        end
    end

    //-------------------------------------------------------------------------
    // P3: combine + rounding constant
    //-------------------------------------------------------------------------
    reg signed [TW-1:0] t_q;
    reg        [31:0]   byp3_q;

    wire signed [TW-1:0] pl_x = {{(TW-PW){pl_q[PW-1]}}, pl_q};
    wire signed [TW-1:0] ph_x = {ph_q, 8'd0};      // PW + 8 = TW, no extension needed
    wire signed [TW-1:0] rnd  = {{(TW-31){1'b0}}, cfg_rnd};

    always @(posedge clk) begin
        if (en && v2) begin
            t_q    <= pl_x + ph_x + rnd;
            byp3_q <= byp2_q;
        end
    end

    //-------------------------------------------------------------------------
    // P4 (combinational): shift, zero point, clamp
    //-------------------------------------------------------------------------
    wire signed [TW-1:0] r    = t_q >>> cfg_shift;

    // Narrow clamp (bit-exact with clamp(r + ZP, lo, 127) on the full width):
    //   r in [-512, 511]  -> 11-bit add of ZP, then clamp
    //   r >  511          -> r + ZP > 383 > 127        -> 127
    //   r < -512          -> r + ZP < -385 < lo (>= -128) -> lo
    // Replaces a 51-bit add + two 51-bit compares (critical path of trial 2).
    localparam integer KW = 10;                       // r kept in KW bits
    wire                 r_neg   = r[TW-1];
    wire                 r_fits  = (r[TW-1:KW-1] == {(TW-KW+1){r_neg}});
    wire signed [KW:0]   rz      = {r[KW-1], r[KW-1:0]} + {{(KW-7){cfg_zp[7]}}, cfg_zp};
    wire signed [KW:0]   lo      = cfg_relu ? {{(KW-7){cfg_zp[7]}}, cfg_zp}
                                            : -{{(KW-7){1'b0}}, 8'd128};
    wire signed [KW:0]   hi      = {{(KW-7){1'b0}}, 8'd127};
    wire signed [KW:0]   yc      = !r_fits ? (r_neg ? lo : hi) :
                                   (rz < lo) ? lo : (rz > hi) ? hi : rz;
    wire        [7:0]    y8   = yc[7:0];

    assign y     = cfg_bypass ? byp3_q[OUT_W-1:0] : {{(OUT_W-8){y8[7]}}, y8};
    assign out_v = v3;

    //-------------------------------------------------------------------------
    // valid pipeline
    //-------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            v1 <= 1'b0;
            v2 <= 1'b0;
            v3 <= 1'b0;
        end else if (en) begin
            v1 <= in_v;
            v2 <= v1;
            v3 <= v2;
        end
    end

endmodule

`default_nettype wire

//=============================================================================
// File    : sa_pe.v
// Project : sa_int8_45nm v2  (8x8 INT8 weight-stationary systolic array)
// Type    : Processing Element - one MAC + double-buffered weight
//
//   a_in --> [ PE ] --> a_out        a  : int8 activation, moves RIGHT
//               |                    ps : ACC_W partial sum, moves DOWN
//               v                    ps_out = ps_in + a_in * W[a_bank]
//            ps_out, w_out
//
// Kept from v1 (Gemmini WS PE): two weight banks, the bank bit travels with
// the activation, weights shift down the column while w_load = 1.
//
// New in v2:
//   * a_v (valid) travels with the activation. Data registers only load when
//     the row is valid -> Genus turns the enables into clock gates and an
//     idle PE does not toggle (replaces the v1 "force a to 0" isolation).
//   * en = global stall (0 = whole core frozen, also a clock gate).
//   * Datapath flops have no reset; only valid / bank bits are reset.
//   * MAC_ARCH selects the multiply-accumulate structure (spec section 5):
//       0 : p_q = a*w registered, then ps_out = ps_in + p_q
//       1 : multiply split in two partial products (w low nibble unsigned,
//           w high nibble signed) registered, then a 3-input add
//       2 : as 1, but the partial sum travels down the column in
//           carry-save form (ps_out = sum, ps_c_out = carry); each PE is
//           two 3:2 compressor rows, no carry-propagate adder. sa_array
//           resolves sum + carry once below the last row.
//     All three are bit-exact (mod 2^ACC_W, and ACC_W = 19 never wraps).
//   Every architecture has exactly one register stage before the add, so
//   the systolic timing is the same as v1 MAC_PIPE = 1.
//=============================================================================
`timescale 1ns/1ps
`default_nettype none

module sa_pe #(
    parameter integer DW       = 8,     // activation / weight width (signed)
    parameter integer ACC_W    = 19,    // partial-sum width (signed)
    parameter integer MAC_ARCH = 0
) (
    input  wire                     clk,
    input  wire                     rst_n,
    input  wire                     en,          // global stall, 1 = run
    // activation path (left -> right)
    input  wire signed [DW-1:0]     a_in,
    input  wire                     a_v_in,
    input  wire                     a_bank_in,   // weight bank used by this row
    output reg  signed [DW-1:0]     a_out,
    output reg                      a_v_out,
    output reg                      a_bank_out,
    // partial-sum path (top -> bottom); ps_c_* only used by MAC_ARCH = 2
    input  wire        [ACC_W-1:0]  ps_in,
    input  wire        [ACC_W-1:0]  ps_c_in,
    output reg         [ACC_W-1:0]  ps_out,
    output wire        [ACC_W-1:0]  ps_c_out,
    output reg                      ps_v_out,    // ps_out holds a valid row
    // weight preload path (top -> bottom)
    input  wire        [DW-1:0]     w_in,
    input  wire                     w_load,      // shift enable (broadcast)
    input  wire                     w_bank,      // bank being loaded (broadcast)
    output wire        [DW-1:0]     w_out
);

    localparam integer H  = DW / 2;        // low part of the weight (unsigned)
    localparam integer PW = DW + H + 1;    // partial-product width (signed)

    //-------------------------------------------------------------------------
    // Double-buffered weights (no reset: never used before being loaded)
    //-------------------------------------------------------------------------
    reg [DW-1:0] w_bank0;
    reg [DW-1:0] w_bank1;

    always @(posedge clk) begin
        if (en && w_load && !w_bank) w_bank0 <= w_in;
        if (en && w_load &&  w_bank) w_bank1 <= w_in;
    end

    assign w_out = w_bank ? w_bank1 : w_bank0;

    wire signed [DW-1:0] w_act = a_bank_in ? $signed(w_bank1) : $signed(w_bank0);

    // operands sign-extended to the product width (explicit, lint-clean)
    wire signed [2*DW-1:0] a_x2 = {{DW{a_in[DW-1]}}, a_in};
    wire signed [2*DW-1:0] w_x2 = {{DW{w_act[DW-1]}}, w_act};

    //-------------------------------------------------------------------------
    // Control bits travel with the data (reset)
    //-------------------------------------------------------------------------
    reg v1;   // stage-1 (product) register holds a valid row

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            a_v_out    <= 1'b0;
            a_bank_out <= 1'b0;
            v1         <= 1'b0;
            ps_v_out   <= 1'b0;
        end else if (en) begin
            a_v_out    <= a_v_in;
            a_bank_out <= a_bank_in;
            v1         <= a_v_in;
            ps_v_out   <= v1;
        end
    end

    always @(posedge clk) begin
        if (en && a_v_in) a_out <= a_in;
    end

    //-------------------------------------------------------------------------
    // MAC
    //-------------------------------------------------------------------------
    generate
        if (MAC_ARCH == 0) begin : g_arch0
            reg signed [2*DW-1:0] p_q;
            wire       [ACC_W-1:0] p_ext = {{(ACC_W-2*DW){p_q[2*DW-1]}}, p_q};

            always @(posedge clk) begin
                if (en && a_v_in) p_q    <= a_x2 * w_x2;
                if (en && v1)     ps_out <= ps_in + p_ext;
            end

            assign ps_c_out = {ACC_W{1'b0}};   // carry output not used

        end else begin : g_arch12
            // a*w = a*w[H-1:0] (unsigned) + (a*w[DW-1:H] (signed)) << H
            wire signed [H:0]      w_lo = $signed({1'b0, w_act[H-1:0]});
            wire signed [DW-H-1:0] w_hi = w_act[DW-1:H];
            reg  signed [PW-1:0]   p_lo_q;
            reg  signed [PW-1:0]   p_hi_q;
            wire signed [PW-1:0]   a_xp  = {{(PW-DW){a_in[DW-1]}}, a_in};
            wire signed [PW-1:0]   wl_xp = {{(PW-H-1){1'b0}}, w_lo};
            wire signed [PW-1:0]   wh_xp = {{(PW-DW+H){w_hi[DW-H-1]}}, w_hi};

            always @(posedge clk) begin
                if (en && a_v_in) begin
                    p_lo_q <= a_xp * wl_xp;
                    p_hi_q <= a_xp * wh_xp;
                end
            end

            wire [ACC_W-1:0] x = {{(ACC_W-PW){p_lo_q[PW-1]}}, p_lo_q};
            wire [ACC_W-1:0] y = {{(ACC_W-PW-H){p_hi_q[PW-1]}}, p_hi_q, {H{1'b0}}};

            if (MAC_ARCH == 1) begin : g_arch1
                always @(posedge clk) begin
                    if (en && v1) ps_out <= ps_in + x + y;
                end
                assign ps_c_out = {ACC_W{1'b0}};   // carry output not used

            end else begin : g_arch2
                // two rows of 3:2 compressors: (ps, ps_c, x) -> (s1, c1); (s1, c1, y) -> (s2, c2)
                // (carry weight 2: shift left by one, the MSB carry is dropped = mod 2^ACC_W)
                wire [ACC_W-1:0] s1 = ps_in ^ ps_c_in ^ x;
                wire [ACC_W-1:0] m1 = (ps_in & ps_c_in) | (ps_in & x) | (ps_c_in & x);
                wire [ACC_W-1:0] c1 = {m1[ACC_W-2:0], 1'b0};
                wire [ACC_W-1:0] s2 = s1 ^ c1 ^ y;
                wire [ACC_W-1:0] m2 = (s1 & c1) | (s1 & y) | (c1 & y);
                wire [ACC_W-1:0] c2 = {m2[ACC_W-2:0], 1'b0};

                reg [ACC_W-1:0] psc_q;
                always @(posedge clk) begin
                    if (en && v1) begin
                        ps_out <= s2;
                        psc_q  <= c2;
                    end
                end
                assign ps_c_out = psc_q;
            end
        end
    endgenerate

endmodule

`default_nettype wire

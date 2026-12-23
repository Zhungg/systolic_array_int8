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
//   * MAC: p_q = a*w registered, then ps_out = ps_in + p_q (one register
//     stage before the add: same systolic timing as v1 MAC_PIPE = 1).
//     This is MAC_ARCH 0 of the S2 trials (decision D3); the two other
//     variants (split multiplier, carry-save column) are kept in git at tag
//     s2-mac-trials and were removed from the frozen RTL.
//=============================================================================
`timescale 1ns/1ps
`default_nettype none

module sa_pe #(
    parameter integer DW       = 8,     // activation / weight width (signed)
    parameter integer ACC_W    = 19     // partial-sum width (signed)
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
    // partial-sum path (top -> bottom)
    input  wire        [ACC_W-1:0]  ps_in,
    output reg         [ACC_W-1:0]  ps_out,
    output reg                      ps_v_out,    // ps_out holds a valid row
    // weight preload path (top -> bottom)
    input  wire        [DW-1:0]     w_in,
    input  wire                     w_load,      // shift enable (broadcast)
    input  wire                     w_bank,      // bank being loaded (broadcast)
    output wire        [DW-1:0]     w_out
);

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
    reg  signed [2*DW-1:0] p_q;
    wire        [ACC_W-1:0] p_ext = {{(ACC_W-2*DW){p_q[2*DW-1]}}, p_q};

    always @(posedge clk) begin
        if (en && a_v_in) p_q    <= a_x2 * w_x2;
        if (en && v1)     ps_out <= ps_in + p_ext;
    end

endmodule

`default_nettype wire

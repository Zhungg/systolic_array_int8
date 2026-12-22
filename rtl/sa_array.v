//=============================================================================
// File    : sa_array.v
// Project : sa_int8_45nm v2
// Type    : N x N grid of sa_pe (pure structure, no control)
//
//   a_row[0] -> PE(0,0) -> PE(0,1) -> ... -> PE(0,N-1)
//     ...         |          |                 |
//   a_row[N-1]-> PE(N-1,0)  ...            PE(N-1,N-1) -> exit_v / exit_bank
//                 |          |                 |
//              ps_col[0]  ps_col[1]   ...  ps_col[N-1]   (+ ps_v_col)
//
// * Row r carries A[m][r]; column c accumulates sum_r A[m][r] * W[r][c].
// * The partial sum entering the top row is 0. The bias is added below the
//   array (sa_postproc), so ps is only ACC_W = 19 bits wide (spec Q1).
// * Inputs must already be skewed (row r delayed by r cycles) - sa_core.
// * MAC_ARCH = 2: the column carries (sum, carry); the carry-propagate add
//   is done once here, after the bottom-row registers.
// * exit_v / exit_bank: the row leaving PE(N-1,N-1) - after this, no PE
//   needs that row's weight bank any more (sa_bank_ctl uses it).
//
// Buses are flattened: element i occupies bits [i*WIDTH +: WIDTH].
//=============================================================================
`timescale 1ns/1ps
`default_nettype none

module sa_array #(
    parameter integer N        = 8,
    parameter integer DW       = 8,
    parameter integer ACC_W    = 19,
    parameter integer MAC_ARCH = 0
) (
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 en,
    input  wire [N*DW-1:0]      a_row,       // skewed activations, one per row
    input  wire [N-1:0]         a_v_row,     // valid bit per row (skewed too)
    input  wire [N-1:0]         a_bank_row,  // bank bit per row (skewed too)
    input  wire [N*DW-1:0]      w_col,       // weight preload, one per column
    input  wire                 w_load,
    input  wire                 w_bank,
    output wire [N*ACC_W-1:0]   ps_col,      // bottom-row partial sums
    output wire [N-1:0]         ps_v_col,    // ps_col[c] is a valid row
    output wire                 exit_v,
    output wire                 exit_bank
);

    wire [DW-1:0]    a_out    [0:N*N-1];
    wire             v_out    [0:N*N-1];
    wire             bank_out [0:N*N-1];
    wire [ACC_W-1:0] ps_out   [0:N*N-1];
    wire [ACC_W-1:0] psc_out  [0:N*N-1];
    wire             psv_out  [0:N*N-1];
    wire [DW-1:0]    w_out    [0:N*N-1];

    genvar r, c;
    generate
        for (r = 0; r < N; r = r + 1) begin : g_row
            for (c = 0; c < N; c = c + 1) begin : g_col

                wire [DW-1:0]    a_i;
                wire             v_i;
                wire             bank_i;
                wire [ACC_W-1:0] ps_i;
                wire [ACC_W-1:0] psc_i;
                wire [DW-1:0]    w_i;

                if (c == 0) begin : g_left_edge
                    assign a_i    = a_row[r*DW +: DW];
                    assign v_i    = a_v_row[r];
                    assign bank_i = a_bank_row[r];
                end else begin : g_left_pe
                    assign a_i    = a_out[r*N + c - 1];
                    assign v_i    = v_out[r*N + c - 1];
                    assign bank_i = bank_out[r*N + c - 1];
                end

                if (r == 0) begin : g_top_edge
                    assign ps_i  = {ACC_W{1'b0}};
                    assign psc_i = {ACC_W{1'b0}};
                    assign w_i   = w_col[c*DW +: DW];
                end else begin : g_top_pe
                    assign ps_i  = ps_out[(r-1)*N + c];
                    assign psc_i = psc_out[(r-1)*N + c];
                    assign w_i   = w_out[(r-1)*N + c];
                end

                sa_pe #(.DW(DW), .ACC_W(ACC_W), .MAC_ARCH(MAC_ARCH)) u_pe (
                    .clk        (clk),
                    .rst_n      (rst_n),
                    .en         (en),
                    .a_in       (a_i),
                    .a_v_in     (v_i),
                    .a_bank_in  (bank_i),
                    .a_out      (a_out[r*N + c]),
                    .a_v_out    (v_out[r*N + c]),
                    .a_bank_out (bank_out[r*N + c]),
                    .ps_in      (ps_i),
                    .ps_c_in    (psc_i),
                    .ps_out     (ps_out[r*N + c]),
                    .ps_c_out   (psc_out[r*N + c]),
                    .ps_v_out   (psv_out[r*N + c]),
                    .w_in       (w_i),
                    .w_load     (w_load),
                    .w_bank     (w_bank),
                    .w_out      (w_out[r*N + c])
                );
            end
        end

        // bottom row -> outputs
        for (c = 0; c < N; c = c + 1) begin : g_out
            if (MAC_ARCH == 2) begin : g_cpa
                assign ps_col[c*ACC_W +: ACC_W] = ps_out[(N-1)*N + c] + psc_out[(N-1)*N + c];
            end else begin : g_direct
                assign ps_col[c*ACC_W +: ACC_W] = ps_out[(N-1)*N + c];
            end
            assign ps_v_col[c] = psv_out[(N-1)*N + c];
        end
    endgenerate

    assign exit_v    = v_out[N*N - 1];
    assign exit_bank = bank_out[N*N - 1];

endmodule

`default_nettype wire

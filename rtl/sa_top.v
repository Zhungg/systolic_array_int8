//=============================================================================
// File    : sa_top.v
// Project : sa_int8_45nm v2  (8x8 INT8 weight-stationary systolic array, gpdk045)
// Type    : TOP LEVEL for synthesis and place & route (wiring only)
//
//   APB (PCLK) --> sa_csr_apb --(CDC: quasi-static cfg + toggle handshakes)--> sa_core (clk)
//   A / W streams (valid/ready) ------------------------------------------------^   |
//   C stream (valid/ready) <--------------------------------------------------------+
//
// Two asynchronous clock domains, each with its own reset synchronizer
// (asynchronous assert, synchronous deassert; bypassed by test_mode).
// Cross reset (RDC): both synchronizers take rst_n AND PRESETn, so either
// reset puts BOTH domains in reset and the toggle handshakes can never see
// one side reset while the other keeps its old toggle state. The AND is in
// front of the synchronizers: assertion stays asynchronous, each domain
// still deasserts synchronously to its own clock.
// Scan ports are added by Genus DFT.
// Specification: docs/SPEC_v2.md
//=============================================================================
`timescale 1ns/1ps
`default_nettype none

module sa_top #(
    parameter integer N        = 8,
    parameter integer DW       = 8,
    parameter integer ACC_W    = 19,
    parameter integer OUT_W    = 32,
    parameter integer MAC_ARCH = 0
) (
    // core clock domain
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 a_valid,
    output wire                 a_ready,
    input  wire [N*DW-1:0]      a_data,     // a_data[k*8 +: 8] = A[m][k]
    input  wire                 a_bank,
    input  wire                 w_valid,
    output wire                 w_ready,
    input  wire [N*DW-1:0]      w_data,     // w_data[c*8 +: 8] = W[r][c], bottom row first
    input  wire                 w_bank,
    output wire                 c_valid,
    input  wire                 c_ready,
    output wire [N*OUT_W-1:0]   c_data,     // c_data[c*32 +: 32] = C[m][c]
    // APB clock domain
    input  wire                 PCLK,
    input  wire                 PRESETn,
    input  wire                 PSEL,
    input  wire                 PENABLE,
    input  wire                 PWRITE,
    input  wire [11:0]          PADDR,
    input  wire [31:0]          PWDATA,
    output wire [31:0]          PRDATA,
    output wire                 PREADY,
    output wire                 PSLVERR,
    output wire                 irq,
    // test
    input  wire                 test_mode
);

    localparam integer CFG_W = N*32 + N*21 + 8 + 2;

    wire rst_core_n, rst_apb_n;
    wire rst_any_n = rst_n & PRESETn;    // cross reset, see header

    sa_rst_sync u_rst_core (.clk(clk),  .rst_in_n(rst_any_n), .test_mode(test_mode), .rst_out_n(rst_core_n));
    sa_rst_sync u_rst_apb  (.clk(PCLK), .rst_in_n(rst_any_n), .test_mode(test_mode), .rst_out_n(rst_apb_n));

    wire             enable;
    wire [CFG_W-1:0] cfg_shadow;
    wire             cfg_req_tgl, cfg_ack_tgl;
    wire [3:0]       cmd_op;
    wire             cmd_req_tgl, cmd_ack_tgl;
    wire             busy;
    wire [1:0]       err;
    wire [5*32-1:0]  perf_snap;

    sa_csr_apb #(.N(N), .CFG_W(CFG_W)) u_csr (
        .PCLK          (PCLK),
        .PRESETn       (rst_apb_n),
        .PSEL          (PSEL),
        .PENABLE       (PENABLE),
        .PWRITE        (PWRITE),
        .PADDR         (PADDR),
        .PWDATA        (PWDATA),
        .PRDATA        (PRDATA),
        .PREADY        (PREADY),
        .PSLVERR       (PSLVERR),
        .irq           (irq),
        .enable        (enable),
        .cfg_shadow    (cfg_shadow),
        .cfg_req_tgl   (cfg_req_tgl),
        .cmd_op        (cmd_op),
        .cmd_req_tgl   (cmd_req_tgl),
        .cfg_ack_tgl_a (cfg_ack_tgl),
        .cmd_ack_tgl_a (cmd_ack_tgl),
        .busy_a        (busy),
        .err_a         (err),
        .perf_snap_a   (perf_snap)
    );

    sa_core #(.N(N), .DW(DW), .ACC_W(ACC_W), .OUT_W(OUT_W),
              .MAC_ARCH(MAC_ARCH), .CFG_W(CFG_W)) u_core (
        .clk           (clk),
        .rst_n         (rst_core_n),
        .a_valid       (a_valid),
        .a_ready       (a_ready),
        .a_data        (a_data),
        .a_bank        (a_bank),
        .w_valid       (w_valid),
        .w_ready       (w_ready),
        .w_data        (w_data),
        .w_bank        (w_bank),
        .c_valid       (c_valid),
        .c_ready       (c_ready),
        .c_data        (c_data),
        .enable_a      (enable),
        .cfg_shadow_a  (cfg_shadow),
        .cfg_req_tgl_a (cfg_req_tgl),
        .cmd_op_a      (cmd_op),
        .cmd_req_tgl_a (cmd_req_tgl),
        .cfg_ack_tgl   (cfg_ack_tgl),
        .cmd_ack_tgl   (cmd_ack_tgl),
        .busy          (busy),
        .err           (err),
        .perf_snap     (perf_snap)
    );

endmodule

`default_nettype wire

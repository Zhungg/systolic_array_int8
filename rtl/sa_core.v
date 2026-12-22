//=============================================================================
// File    : sa_core.v
// Project : sa_int8_45nm v2
// Type    : Core clock domain (clk): streams, array, post-processing,
//           stall control, bank interlock, active config, perf counters
//
//   A --[in reg]--[skew]--> sa_array --[deskew]--> sa_postproc x N --> sa_outbuf --> C
//   W --[in reg]-------------^
//
// Stall: en_q (one flop) enables every register from the input registers
// to the post-processing. a_ready = en_q, w_ready = en_q & !busy[w_bank].
// en_q <= enable & (outbuf occupancy after this cycle <= 1), see sa_outbuf.
//
// CDC inputs from the PCLK domain (sa_csr_apb):
//   enable_a              level            -> sa_sync2
//   cfg_req_tgl_a         toggle           -> sa_sync2; cfg_shadow_a is
//                         quasi-static (frozen by the CSR while pending)
//                         and is copied into cfg_active only when idle
//   cmd_req_tgl_a         toggle           -> sa_sync2; cmd_op_a quasi-static
// Outputs to the PCLK domain: cfg_ack_tgl, cmd_ack_tgl (toggles), busy,
//   err (levels), perf_snap (quasi-static: only changes on a snapshot
//   command, read by PCLK after the ack).
//=============================================================================
`timescale 1ns/1ps
`default_nettype none

module sa_core #(
    parameter integer N        = 8,
    parameter integer DW       = 8,
    parameter integer ACC_W    = 19,
    parameter integer OUT_W    = 32,
    parameter integer MAC_ARCH = 0,
    parameter integer CFG_W    = N*32 + N*21 + 8 + 2    // bias, scale, zp, mode
) (
    input  wire                 clk,
    input  wire                 rst_n,         // already synchronized
    // A stream
    input  wire                 a_valid,
    output wire                 a_ready,
    input  wire [N*DW-1:0]      a_data,
    input  wire                 a_bank,
    // W stream
    input  wire                 w_valid,
    output wire                 w_ready,
    input  wire [N*DW-1:0]      w_data,
    input  wire                 w_bank,
    // C stream
    output wire                 c_valid,
    input  wire                 c_ready,
    output wire [N*OUT_W-1:0]   c_data,
    // from the PCLK domain
    input  wire                 enable_a,
    input  wire [CFG_W-1:0]     cfg_shadow_a,
    input  wire                 cfg_req_tgl_a,
    input  wire [3:0]           cmd_op_a,      // {err_clr[1:0], snap, clear}
    input  wire                 cmd_req_tgl_a,
    // to the PCLK domain
    output reg                  cfg_ack_tgl,
    output reg                  cmd_ack_tgl,
    output wire                 busy,
    output wire [1:0]           err,
    output reg  [5*32-1:0]      perf_snap      // {rows_w, rows_c, rows_a, cyc_stall, cyc_busy}
);

    //=========================================================================
    // 0) CDC synchronizers
    //=========================================================================
    wire enable_s, cfg_req_s, cmd_req_s;

    sa_sync2 u_sync_enable  (.clk(clk), .rst_n(rst_n), .d(enable_a),      .q(enable_s));
    sa_sync2 u_sync_cfg_req (.clk(clk), .rst_n(rst_n), .d(cfg_req_tgl_a), .q(cfg_req_s));
    sa_sync2 u_sync_cmd_req (.clk(clk), .rst_n(rst_n), .d(cmd_req_tgl_a), .q(cmd_req_s));

    //=========================================================================
    // 1) Stall control and handshakes
    //=========================================================================
    reg        en_q;
    wire [1:0] ob_cnt_next;
    wire [1:0] bank_busy;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) en_q <= 1'b0;
        else        en_q <= enable_s && (ob_cnt_next <= 2'd1);
    end

    assign a_ready = en_q;
    assign w_ready = en_q && !bank_busy[w_bank];

    wire a_fire = a_valid && a_ready;
    wire w_fire = w_valid && w_ready;

    //=========================================================================
    // 2) Input registers
    //=========================================================================
    reg [N*DW-1:0] a_q;
    reg            a_v_q, a_bank_q;
    reg [N*DW-1:0] w_q;
    reg            w_load_q, w_bank_q;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            a_v_q    <= 1'b0;
            a_bank_q <= 1'b0;
            w_load_q <= 1'b0;
            w_bank_q <= 1'b0;
        end else if (en_q) begin
            a_v_q    <= a_fire;
            a_bank_q <= a_bank;
            w_load_q <= w_fire;
            w_bank_q <= w_bank;
        end
    end

    always @(posedge clk) begin
        if (a_fire) a_q <= a_data;
        if (w_fire) w_q <= w_data;
    end

    //=========================================================================
    // 3) Input skew: row r delayed by r cycles ({v, bank} reset, data not)
    //=========================================================================
    wire [N*DW-1:0] a_skew;
    wire [N-1:0]    v_skew, bank_skew;

    genvar r, c;
    generate
        for (r = 0; r < N; r = r + 1) begin : g_skew
            if (r == 0) begin : g_nodelay
                assign a_skew[0 +: DW] = a_q[0 +: DW];
                assign v_skew[0]       = a_v_q;
                assign bank_skew[0]    = a_bank_q;
            end else begin : g_delay
                reg [DW-1:0] sr_d [0:r-1];
                reg [r-1:0]  sr_v;
                reg [r-1:0]  sr_b;
                integer i;
                // shift left: bit 0 = newest, bit r-1 = oldest
                wire [r:0] v_shift = {sr_v, a_v_q};
                wire [r:0] b_shift = {sr_b, a_bank_q};
                always @(posedge clk or negedge rst_n) begin
                    if (!rst_n) begin
                        sr_v <= {r{1'b0}};
                        sr_b <= {r{1'b0}};
                    end else if (en_q) begin
                        sr_v <= v_shift[r-1:0];
                        sr_b <= b_shift[r-1:0];
                    end
                end
                always @(posedge clk) begin
                    if (en_q && a_v_q) sr_d[0] <= a_q[r*DW +: DW];
                    for (i = 1; i < r; i = i + 1)
                        if (en_q && sr_v[i-1]) sr_d[i] <= sr_d[i-1];
                end
                assign a_skew[r*DW +: DW] = sr_d[r-1];
                assign v_skew[r]          = sr_v[r-1];
                assign bank_skew[r]       = sr_b[r-1];
            end
        end
    endgenerate

    //=========================================================================
    // 4) Array
    //=========================================================================
    wire [N*ACC_W-1:0] ps_col;
    wire [N-1:0]       ps_v_col;
    wire               exit_v, exit_bank;

    sa_array #(.N(N), .DW(DW), .ACC_W(ACC_W), .MAC_ARCH(MAC_ARCH)) u_array (
        .clk        (clk),
        .rst_n      (rst_n),
        .en         (en_q),
        .a_row      (a_skew),
        .a_v_row    (v_skew),
        .a_bank_row (bank_skew),
        .w_col      (w_q),
        .w_load     (w_load_q),
        .w_bank     (w_bank_q),
        .ps_col     (ps_col),
        .ps_v_col   (ps_v_col),
        .exit_v     (exit_v),
        .exit_bank  (exit_bank)
    );

    //=========================================================================
    // 5) Output deskew: column c delayed by N-1-c cycles
    //=========================================================================
    wire [N*ACC_W-1:0] acc_row;
    wire               acc_v;

    generate
        for (c = 0; c < N; c = c + 1) begin : g_deskew
            if (c == N-1) begin : g_nodelay
                assign acc_row[c*ACC_W +: ACC_W] = ps_col[c*ACC_W +: ACC_W];
            end else begin : g_delay
                localparam integer D = N - 1 - c;
                reg [ACC_W-1:0] sr_d [0:D-1];
                reg [D-1:0]     sr_v;
                integer i;
                wire [D:0] v_shift = {sr_v, ps_v_col[c]};
                always @(posedge clk or negedge rst_n) begin
                    if (!rst_n)    sr_v <= {D{1'b0}};
                    else if (en_q) sr_v <= v_shift[D-1:0];
                end
                always @(posedge clk) begin
                    if (en_q && ps_v_col[c]) sr_d[0] <= ps_col[c*ACC_W +: ACC_W];
                    for (i = 1; i < D; i = i + 1)
                        if (en_q && sr_v[i-1]) sr_d[i] <= sr_d[i-1];
                end
                assign acc_row[c*ACC_W +: ACC_W] = sr_d[D-1];
            end
        end
    endgenerate

    assign acc_v = ps_v_col[N-1];    // last column: all columns aligned here

    //=========================================================================
    // 6) Active configuration (copied from the CSR shadow when idle)
    //=========================================================================
    reg  [CFG_W-1:0] cfg;
    reg  [5:0]       rows_inside;    // accepted rows not yet in sa_outbuf
    wire             idle    = (rows_inside == 6'd0);
    wire             cfg_new = (cfg_req_s != cfg_ack_tgl);
    wire             cfg_apply = cfg_new && idle;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cfg         <= {CFG_W{1'b0}};
            cfg_ack_tgl <= 1'b0;
        end else if (cfg_apply) begin
            cfg         <= cfg_shadow_a;     // quasi-static bus, see header
            cfg_ack_tgl <= cfg_req_s;
        end
    end

    // cfg layout (must match sa_csr_apb): {mode[1:0], zp[7:0], scale[N*21], bias[N*32]}
    wire [N*32-1:0] cfg_bias  = cfg[0 +: N*32];
    wire [N*21-1:0] cfg_scale = cfg[N*32 +: N*21];
    wire [7:0]      cfg_zp    = cfg[N*53 +: 8];
    wire [N*21-1:0] shd_scale = cfg_shadow_a[N*32 +: N*21];   // shadow (being applied)
    wire            cfg_relu  = cfg[N*53 + 8];
    wire            cfg_byp   = cfg[N*53 + 9];

    //=========================================================================
    // 7) Post-processing lanes
    //=========================================================================
    wire [N-1:0]       pp_v;
    wire [N*OUT_W-1:0] pp_y;

    generate
        for (c = 0; c < N; c = c + 1) begin : g_pp
            // rounding constant decoded once per commit (static afterwards)
            wire [4:0]  s_new = shd_scale[c*21 + 16 +: 5];
            reg  [30:0] rnd_c;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n)         rnd_c <= 31'd0;
                else if (cfg_apply) rnd_c <= (s_new == 5'd0) ? 31'd0 : (31'd1 << (s_new - 5'd1));
            end

            sa_postproc #(.ACC_W(ACC_W), .OUT_W(OUT_W)) u_pp (
                .clk        (clk),
                .rst_n      (rst_n),
                .en         (en_q),
                .in_v       (acc_v),
                .acc        (acc_row[c*ACC_W +: ACC_W]),
                .cfg_bias   (cfg_bias[c*32 +: 32]),
                .cfg_mult   (cfg_scale[c*21 +: 16]),
                .cfg_shift  (cfg_scale[c*21 + 16 +: 5]),
                .cfg_rnd    (rnd_c),
                .cfg_zp     (cfg_zp),
                .cfg_relu   (cfg_relu),
                .cfg_bypass (cfg_byp),
                .out_v      (pp_v[c]),
                .y          (pp_y[c*OUT_W +: OUT_W])
            );
        end
    endgenerate

    //=========================================================================
    // 8) Output buffer
    //=========================================================================
    wire ob_push = en_q && pp_v[0];     // all lanes carry the same valid
    wire ob_pop, ob_overflow;

    sa_outbuf #(.W(N*OUT_W)) u_outbuf (
        .clk      (clk),
        .rst_n    (rst_n),
        .in_v     (ob_push),
        .in_d     (pp_y),
        .c_valid  (c_valid),
        .c_data   (c_data),
        .c_ready  (c_ready),
        .cnt_next (ob_cnt_next),
        .pop      (ob_pop),
        .overflow (ob_overflow)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) rows_inside <= 6'd0;
        else        rows_inside <= rows_inside + {5'd0, a_fire} - {5'd0, ob_push};
    end

    //=========================================================================
    // 9) Bank interlock
    //=========================================================================
    wire [1:0] err_clr;
    wire       cmd_new = (cmd_req_s != cmd_ack_tgl);

    assign err_clr = cmd_new ? cmd_op_a[3:2] : 2'b00;

    sa_bank_ctl #(.N(N)) u_bank (
        .clk       (clk),
        .rst_n     (rst_n),
        .en        (en_q),
        .a_fire    (a_fire),
        .a_bank    (a_bank),
        .w_fire    (w_fire),
        .w_bank    (w_bank),
        .exit_v    (exit_v),
        .exit_bank (exit_bank),
        .err_clr   (err_clr),
        .busy      (bank_busy),
        .err       (err)
    );

    //=========================================================================
    // 10) Performance counters + command handshake (snapshot / clear / err_clr)
    //=========================================================================
    reg [31:0] cyc_busy, cyc_stall, rows_a, rows_c, rows_w;

    assign busy = !idle || c_valid;

    wire do_clear = cmd_new && cmd_op_a[0];
    wire do_snap  = cmd_new && cmd_op_a[1];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cyc_busy  <= 32'd0;
            cyc_stall <= 32'd0;
            rows_a    <= 32'd0;
            rows_c    <= 32'd0;
            rows_w    <= 32'd0;
        end else if (do_clear) begin
            cyc_busy  <= 32'd0;
            cyc_stall <= 32'd0;
            rows_a    <= 32'd0;
            rows_c    <= 32'd0;
            rows_w    <= 32'd0;
        end else begin
            if (busy)                      cyc_busy  <= cyc_busy  + 1'b1;
            if (busy && enable_s && !en_q) cyc_stall <= cyc_stall + 1'b1;
            if (a_fire)                    rows_a    <= rows_a    + 1'b1;
            if (ob_pop)                    rows_c    <= rows_c    + 1'b1;
            if (w_fire)                    rows_w    <= rows_w    + 1'b1;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            perf_snap   <= {5*32{1'b0}};
            cmd_ack_tgl <= 1'b0;
        end else if (cmd_new) begin
            if (do_snap) perf_snap <= {rows_w, rows_c, rows_a, cyc_stall, cyc_busy};
            cmd_ack_tgl <= cmd_req_s;
        end
    end

`ifndef SYNTHESIS
    // the stall rule guarantees this never happens
    always @(posedge clk) begin
        if (rst_n && ob_overflow) $display("ERROR %0t sa_core: output buffer overflow", $time);
    end
`endif

endmodule

`default_nettype wire

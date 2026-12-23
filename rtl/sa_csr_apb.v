//=============================================================================
// File    : sa_csr_apb.v
// Project : sa_int8_45nm v2
// Type    : APB3 slave CSR block - PCLK domain
//
// Register map (PADDR[11:0], 32-bit, see docs/SPEC_v2.md section 7)
//   0x000 ID          RO   0x5A08_0200
//   0x004 CTRL        RW   [0] enable            (always writable)
//   0x008 STATUS      RO   [0] busy [1] cfg_pending
//                    W1C   [8] err_not_loaded [9] err_partial
//   0x00C IRQ_EN      RW   [1:0] mask for STATUS[9:8]
//   0x010 CFG_COMMIT  WO   [0] 1 = copy shadow config to the core
//   0x014 OUT_ZP      RW   [7:0]
//   0x018 MODE        RW   [0] relu [1] bypass
//   0x020+4c BIAS[c]  RW   int32
//   0x040+4c SCALE[c] RW   [15:0] M, [20:16] S
//   0x060 PERF_CTRL   WO   [0] clear [1] snapshot
//   0x064..0x074      RO   CYC_BUSY CYC_STALL ROWS_A ROWS_C ROWS_W (snapshot)
// PSLVERR: unmapped address, write to RO, read of WO, write to a config
//   register (OUT_ZP, MODE, BIAS, SCALE, CFG_COMMIT) while cfg_pending.
// PREADY low (wait states): STATUS write and PERF_CTRL write go through the
//   command handshake to the clk domain; PREADY rises when the ack is back.
//
// CDC (towards sa_core):
//   cfg_shadow   quasi-static: cannot change while cfg_pending = 1
//   cfg_req_tgl  toggle, cfg_pending = (cfg_req_tgl != synchronized ack)
//   cmd_op       quasi-static during a command, cmd_req_tgl toggle
//   enable       level
// From sa_core: busy / err (levels, 2FF), acks (toggles, 2FF),
//   perf_snap (quasi-static): captured into PCLK flops perf_q in the cycle
//   the snapshot command completes (synchronized ack = enable of a
//   mux-recirculation register). PRDATA only reads perf_q, so there is no
//   combinational logic on the crossing.
//=============================================================================
`timescale 1ns/1ps
`default_nettype none

module sa_csr_apb #(
    parameter integer N     = 8,
    parameter integer CFG_W = N*32 + N*21 + 8 + 2
) (
    input  wire               PCLK,
    input  wire               PRESETn,      // already synchronized
    input  wire               PSEL,
    input  wire               PENABLE,
    input  wire               PWRITE,
    input  wire [11:0]        PADDR,
    input  wire [31:0]        PWDATA,
    output reg  [31:0]        PRDATA,
    output wire               PREADY,
    output wire               PSLVERR,
    output reg                irq,
    // to sa_core
    output reg                enable,
    output wire [CFG_W-1:0]   cfg_shadow,
    output reg                cfg_req_tgl,
    output reg  [3:0]         cmd_op,       // {err_clr[1:0], snap, clear}
    output reg                cmd_req_tgl,
    // from sa_core (clk domain)
    input  wire               cfg_ack_tgl_a,
    input  wire               cmd_ack_tgl_a,
    input  wire               busy_a,
    input  wire [1:0]         err_a,
    input  wire [5*32-1:0]    perf_snap_a
);

    localparam [31:0] ID_VALUE = 32'h5A08_0200;
    localparam [9:0]  NW       = N;          // lanes, as a 10-bit word count

    //-------------------------------------------------------------------------
    // synchronizers
    //-------------------------------------------------------------------------
    wire cfg_ack_s, cmd_ack_s, busy_s;
    wire [1:0] err_s;

    sa_sync2         u_sync_cfg_ack (.clk(PCLK), .rst_n(PRESETn), .d(cfg_ack_tgl_a), .q(cfg_ack_s));
    sa_sync2         u_sync_cmd_ack (.clk(PCLK), .rst_n(PRESETn), .d(cmd_ack_tgl_a), .q(cmd_ack_s));
    sa_sync2         u_sync_busy    (.clk(PCLK), .rst_n(PRESETn), .d(busy_a),        .q(busy_s));
    sa_sync2 #(.W(2)) u_sync_err    (.clk(PCLK), .rst_n(PRESETn), .d(err_a),         .q(err_s));

    wire cfg_pending = (cfg_req_tgl != cfg_ack_s);
    wire cmd_busy    = (cmd_req_tgl != cmd_ack_s);

    //-------------------------------------------------------------------------
    // registers
    //-------------------------------------------------------------------------
    reg [1:0]      irq_en;
    reg [7:0]      zp;
    reg [1:0]      mode;
    reg [N*32-1:0] bias;
    reg [N*21-1:0] scale;

    assign cfg_shadow = {mode, zp, scale, bias};

    //-------------------------------------------------------------------------
    // address decode
    //-------------------------------------------------------------------------
    wire [9:0] widx   = PADDR[11:2];
    wire       a_id     = (widx == 10'h000);
    wire       a_ctrl   = (widx == 10'h001);
    wire       a_status = (widx == 10'h002);
    wire       a_irqen  = (widx == 10'h003);
    wire       a_commit = (widx == 10'h004);
    wire       a_zp     = (widx == 10'h005);
    wire       a_mode   = (widx == 10'h006);
    wire       a_bias   = (widx >= 10'h008) && (widx < 10'h008 + NW);
    wire       a_scale  = (widx >= 10'h010) && (widx < 10'h010 + NW);
    wire       a_pctrl  = (widx == 10'h018);
    wire       a_perf   = (widx >= 10'h019) && (widx <= 10'h01D);
    wire [2:0] lane     = widx[2:0];

    wire a_cfgreg  = a_zp || a_mode || a_bias || a_scale || a_commit;
    wire readable  = a_id || a_ctrl || a_status || a_irqen || a_zp || a_mode ||
                     a_bias || a_scale || a_perf;
    wire writable  = a_ctrl || a_status || a_irqen || a_commit || a_zp ||
                     a_mode || a_bias || a_scale || a_pctrl;

    wire access    = PSEL && PENABLE;
    wire bad       = PWRITE ? (!writable || (a_cfgreg && cfg_pending)) : !readable;
    wire needs_cmd = PWRITE && (a_status || a_pctrl) && !bad;

    //-------------------------------------------------------------------------
    // wait states for the command handshake
    //-------------------------------------------------------------------------
    reg cmd_started;     // the command of the current transfer was sent

    assign PREADY  = !needs_cmd || (cmd_started && !cmd_busy);
    assign PSLVERR = access && bad;      // bad implies !needs_cmd, so PREADY = 1

    wire do_write = access && PREADY && PWRITE && !bad;

    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            cmd_started <= 1'b0;
            cmd_req_tgl <= 1'b0;
            cmd_op      <= 4'd0;
        end else if (access && needs_cmd && !cmd_started) begin
            cmd_op      <= a_status ? {PWDATA[9:8], 2'b00} : {2'b00, PWDATA[1:0]};
            cmd_req_tgl <= ~cmd_req_tgl;
            cmd_started <= 1'b1;
        end else if (access && PREADY) begin
            cmd_started <= 1'b0;
        end
    end

    //-------------------------------------------------------------------------
    // performance snapshot, copied into the PCLK domain
    //   sa_core updates perf_snap and toggles cmd_ack_tgl on the same clk
    //   edge; when the toggle has passed the 2FF (cmd_busy = 0) perf_snap_a
    //   has been stable for >= 2 PCLK edges and stays stable until the next
    //   snapshot command, which cannot start before this one completes.
    //-------------------------------------------------------------------------
    reg  [5*32-1:0] perf_q;
    wire            snap_done = cmd_started && !cmd_busy && cmd_op[1];

    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn)       perf_q <= {5*32{1'b0}};
        else if (snap_done) perf_q <= perf_snap_a;
    end

    //-------------------------------------------------------------------------
    // writes
    //-------------------------------------------------------------------------
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            enable      <= 1'b0;
            irq_en      <= 2'b00;
            zp          <= 8'd0;
            mode        <= 2'b00;
            bias        <= {N*32{1'b0}};
            scale       <= {N*21{1'b0}};
            cfg_req_tgl <= 1'b0;
        end else if (do_write) begin
            if (a_ctrl)   enable <= PWDATA[0];
            if (a_irqen)  irq_en <= PWDATA[1:0];
            if (a_zp)     zp     <= PWDATA[7:0];
            if (a_mode)   mode   <= PWDATA[1:0];
            if (a_commit && PWDATA[0]) cfg_req_tgl <= ~cfg_req_tgl;
            if (a_bias)   bias[lane*32 +: 32]  <= PWDATA;          // lane = widx[2:0]
            if (a_scale)  scale[lane*21 +: 21] <= PWDATA[20:0];
        end
    end

    //-------------------------------------------------------------------------
    // read mux (combinational during the access phase)
    //-------------------------------------------------------------------------
    always @(*) begin
        PRDATA = 32'd0;
        if (access && !PWRITE) begin             // the decodes are mutually exclusive
            if      (a_id)     PRDATA = ID_VALUE;
            else if (a_ctrl)   PRDATA = {31'd0, enable};
            else if (a_status) PRDATA = {22'd0, err_s, 6'd0, cfg_pending, busy_s};
            else if (a_irqen)  PRDATA = {30'd0, irq_en};
            else if (a_zp)     PRDATA = {24'd0, zp};
            else if (a_mode)   PRDATA = {30'd0, mode};
            else if (a_bias)   PRDATA = bias[lane*32 +: 32];
            else if (a_scale)  PRDATA = {11'd0, scale[lane*21 +: 21]};
            else if (a_perf)   PRDATA = perf_q[(widx - 10'h019)*32 +: 32];
        end
    end

    //-------------------------------------------------------------------------
    // interrupt (registered, no glitch)
    //-------------------------------------------------------------------------
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) irq <= 1'b0;
        else          irq <= |(err_s & irq_en);
    end

endmodule

`default_nettype wire

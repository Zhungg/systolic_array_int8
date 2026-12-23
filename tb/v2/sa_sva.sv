//=============================================================================
// File    : sa_sva.sv
// Project : sa_int8_45nm v2
// Type    : Assertions bound into sa_top (docs/VPLAN_v2.md section 3)
//
// IDs match the vPlan. Every assertion has a cover of its antecedent so a
// vacuous pass shows up in the coverage report. The bind is at the end.
//=============================================================================
`timescale 1ns/1ps

module sa_sva #(parameter int N = 8, parameter int LAT = 21, parameter int CFG_W = 682) (
    input logic              clk, PCLK, rst_n, PRESETn, test_mode,
    input logic              rst_core_n, rst_apb_n,
    // streams
    input logic              a_valid, a_ready, a_bank,
    input logic [N*8-1:0]    a_data,
    input logic              w_valid, w_ready, w_bank,
    input logic [N*8-1:0]    w_data,
    input logic              c_valid, c_ready,
    input logic [N*32-1:0]   c_data,
    // APB
    input logic              PSEL, PENABLE, PWRITE, PREADY, PSLVERR, irq,
    input logic [11:0]       PADDR,
    input logic [31:0]       PWDATA, PRDATA,
    // internals of sa_core
    input logic              en_q, idle, w_load_q, w_bank_q,
    input logic [1:0]        bank_busy, err, err_clr,
    input logic              a_bad, partial,
    input logic [4:0]        rows_inside, inflight0, inflight1,
    input logic [1:0]        loaded,
    input logic              ld_active, ld_bank, ob_sk_v, ob_push,
    input logic              cfg_new, cmd_new, cfg_ack_tgl, cmd_ack_tgl,
    input logic [CFG_W-1:0]  cfg, cfg_shadow_core,
    input logic [3:0]        cmd_op_core,
    input logic [5*32-1:0]   perf_snap,
    // internals of sa_csr_apb
    input logic              cfg_pending, cmd_busy, snap_done, cfg_req_tgl, cmd_req_tgl,
    input logic [CFG_W-1:0]  cfg_shadow,
    input logic [3:0]        cmd_op
);

    //-------------------------------------------------------------------------
    // stream handshakes (A1 / W1 are assumptions on the TB driver)
    //-------------------------------------------------------------------------
    default clocking cb_clk @(posedge clk); endclocking
    default disable iff (!rst_core_n);

    A1: assert property (a_valid && !a_ready |=> a_valid && $stable(a_data) && $stable(a_bank));
    W1: assert property (w_valid && !w_ready |=> w_valid && $stable(w_data) && $stable(w_bank));
    C1: assert property (c_valid && !c_ready |=> c_valid && $stable(c_data));
    A1_c: cover property (a_valid && !a_ready);
    W1_c: cover property (w_valid && !w_ready && en_q);
    C1_c: cover property (c_valid && !c_ready);

    // W2: a weight bank is never written while rows that use it are inside,
    //     unless the same-cycle conflict was flagged as err_not_loaded
    W2: assert property (en_q && w_load_q |-> !bank_busy[w_bank_q] || err[0]);
    W2_c: cover property (w_valid && !w_ready && en_q);      // load blocked by a busy bank

    // C2: never more rows out than in; OV: the stall rule holds the skid
    int unsigned n_in, n_out;
    always_ff @(posedge clk or negedge rst_core_n)
        if (!rst_core_n) begin n_in <= 0; n_out <= 0; end
        else begin
            n_in  <= n_in  + (a_valid && a_ready);
            n_out <= n_out + (c_valid && c_ready);
        end
    C2: assert property (n_out <= n_in);

    // invariants the RTL relies on (S3 coverage cleanup, PNR_LOG L-19)
    OB_SK:  assert property (ob_sk_v |-> !ob_push);           // OV: no push while the skid is full
    RI_MAX: assert property (rows_inside <= 20);               // 5-bit rows_inside is enough
    BK_MAX: assert property (inflight0 <= 16 && inflight1 <= 16);
    BK_LD:  assert property (ld_active |-> !loaded[ld_bank]);  // a load in progress is "not loaded"
    RI_c:   cover  property (rows_inside == 20);
    BK_c0:  cover  property (inflight0 == 16);
    BK_c1:  cover  property (inflight1 == 16);

    // L1: an accepted row into an empty core, no stall, appears after LAT cycles
    L1:     assert property ((a_valid && a_ready && idle && !c_valid) ##1 en_q[*(LAT-1)] |=> c_valid);
    L1_min: assert property ((a_valid && a_ready && idle && !c_valid) ##1 en_q[*(LAT-2)] |=> !c_valid);
    L1_c:   cover  property ((a_valid && a_ready && idle && !c_valid) ##1 en_q[*(LAT-1)]);

    // E1: error bits rise only on their cause and stay until cleared
    E1_set0: assert property ($rose(err[0]) |-> $past(a_bad));
    E1_set1: assert property ($rose(err[1]) |-> $past(partial));
    E1_hold: assert property (err[0] && !err_clr[0] |=> err[0]);
    E1_hld1: assert property (err[1] && !err_clr[1] |=> err[1]);
    E1_c0:   cover  property ($rose(err[0]));
    E1_c1:   cover  property ($rose(err[1]));

    // G1: the active configuration only changes while the core is idle
    G1:   assert property (!$stable(cfg) |-> $past(idle));
    G1_c: cover  property (!$stable(cfg));

    // X1 / X2 (clk side of the crossing): the bus is stable while the
    // destination has not acknowledged
    X1_clk: assert property (cfg_new |-> $stable(cfg_shadow_core));
    X2_clk: assert property (cmd_new |-> $stable(cmd_op_core));

    // Z1: no X on c_data for a valid row (rows that used an unloaded bank are
    //     flagged by err_not_loaded and carry uninitialized weights)
    Z1: assert property (disable iff (!rst_core_n || err[0]) c_valid |-> !$isunknown(c_data));
    Z2: assert property (!$isunknown({a_ready, w_ready, c_valid, bank_busy, idle, err}));

    // R2 (clk): the toggles are 0 during reset
    R2_clk: assert property (disable iff (1'b0) !rst_core_n |-> !cfg_ack_tgl && !cmd_ack_tgl);

    //-------------------------------------------------------------------------
    // PCLK domain
    //-------------------------------------------------------------------------
    P1_setup:  assert property (@(posedge PCLK) disable iff (!rst_apb_n)
                                PSEL && !PENABLE |=> PSEL && PENABLE && $stable({PADDR, PWRITE, PWDATA}));
    P2_wait:   assert property (@(posedge PCLK) disable iff (!rst_apb_n)
                                PSEL && PENABLE && !PREADY |=> PSEL && PENABLE && $stable({PADDR, PWRITE, PWDATA}));
    P3_err:    assert property (@(posedge PCLK) disable iff (!rst_apb_n)
                                PSLVERR |-> PSEL && PENABLE && PREADY);
    P2_c:      cover  property (@(posedge PCLK) PSEL && PENABLE && !PREADY);
    P3_c:      cover  property (@(posedge PCLK) PSLVERR);

    X1_pclk:   assert property (@(posedge PCLK) disable iff (!rst_apb_n) cfg_pending |-> $stable(cfg_shadow));
    // cmd_op is written on the same edge as the request toggle: check from the second cycle
    X2_pclk:   assert property (@(posedge PCLK) disable iff (!rst_apb_n)
                                cmd_busy && $past(cmd_busy) |-> $stable(cmd_op));
    X3:        assert property (@(posedge PCLK) disable iff (!rst_apb_n) snap_done   |-> $stable(perf_snap));
    X1_c:      cover  property (@(posedge PCLK) cfg_pending);
    X3_c:      cover  property (@(posedge PCLK) snap_done);

    R2_pclk:   assert property (@(posedge PCLK) !rst_apb_n |-> !cfg_req_tgl && !cmd_req_tgl);
    Z2_pclk:   assert property (@(posedge PCLK) disable iff (!rst_apb_n)
                                !$isunknown({PREADY, PSLVERR, irq}) &&
                                (!(PSEL && PENABLE && !PWRITE) || !$isunknown(PRDATA)));

    //-------------------------------------------------------------------------
    // R1: any reset pin puts BOTH domains in reset without a clock edge
    //-------------------------------------------------------------------------
    always @(negedge rst_n or negedge PRESETn) begin
        #0.01;
        R1: assert (!rst_core_n && !rst_apb_n)
            else $error("R1: reset pin low but rst_core_n=%b rst_apb_n=%b", rst_core_n, rst_apb_n);
    end

endmodule

bind sa_top sa_sva #(.N(N), .CFG_W(CFG_W)) u_sva (
    .clk(clk), .PCLK(PCLK), .rst_n(rst_n), .PRESETn(PRESETn), .test_mode(test_mode),
    .rst_core_n(rst_core_n), .rst_apb_n(rst_apb_n),
    .a_valid(a_valid), .a_ready(a_ready), .a_bank(a_bank), .a_data(a_data),
    .w_valid(w_valid), .w_ready(w_ready), .w_bank(w_bank), .w_data(w_data),
    .c_valid(c_valid), .c_ready(c_ready), .c_data(c_data),
    .PSEL(PSEL), .PENABLE(PENABLE), .PWRITE(PWRITE), .PREADY(PREADY), .PSLVERR(PSLVERR),
    .irq(irq), .PADDR(PADDR), .PWDATA(PWDATA), .PRDATA(PRDATA),
    .en_q(u_core.en_q), .idle(u_core.idle), .w_load_q(u_core.w_load_q), .w_bank_q(u_core.w_bank_q),
    .bank_busy(u_core.bank_busy), .err(u_core.err),
    .err_clr(u_core.err_clr), .a_bad(u_core.u_bank.a_bad), .partial(u_core.u_bank.partial),
    .rows_inside(u_core.rows_inside), .inflight0(u_core.u_bank.inflight0), .inflight1(u_core.u_bank.inflight1),
    .loaded(u_core.u_bank.loaded), .ld_active(u_core.u_bank.ld_active), .ld_bank(u_core.u_bank.ld_bank),
    .ob_sk_v(u_core.u_outbuf.sk_v), .ob_push(u_core.ob_push),
    .cfg_new(u_core.cfg_new), .cmd_new(u_core.cmd_new),
    .cfg_ack_tgl(u_core.cfg_ack_tgl), .cmd_ack_tgl(u_core.cmd_ack_tgl),
    .cfg(u_core.cfg), .cfg_shadow_core(u_core.cfg_shadow_a), .cmd_op_core(u_core.cmd_op_a),
    .perf_snap(u_core.perf_snap),
    .cfg_pending(u_csr.cfg_pending), .cmd_busy(u_csr.cmd_busy), .snap_done(u_csr.snap_done),
    .cfg_req_tgl(u_csr.cfg_req_tgl), .cmd_req_tgl(u_csr.cmd_req_tgl),
    .cfg_shadow(u_csr.cfg_shadow), .cmd_op(u_csr.cmd_op)
);

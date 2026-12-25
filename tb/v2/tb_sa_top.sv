//=============================================================================
// File    : tb_sa_top.sv
// Project : sa_int8_45nm v2
// Type    : S3 verification testbench for sa_top (docs/VPLAN_v2.md)
//
// One TB, the test is chosen at run time:  +TEST=<name> +SEED=<n>
//   t_smoke t_rand_gemm t_corner_values t_postproc_sweep t_backpressure
//   t_bank t_errors t_csr_access t_cfg_commit_busy t_perf t_reset_mid
//   t_clk_ratio t_test_mode
// Optional: +RDY=<% c_ready high> +RATIO=<PCLK/clk period ratio x100>
//
// Components (vPlan section 1): APB master, A/W drivers, C sink with random
// stall bursts, golden model (sa_tb_pkg), in-order bit-exact scoreboard,
// perf model, covergroups. Assertions: sa_sva.sv (bind).
// Drivers change inputs DLY after a clock edge; the DUT samples at the edge.
//=============================================================================
`timescale 1ns/1ps

module tb_sa_top;
    import sa_tb_pkg::*;

`ifdef TB_TCLK
    localparam real TCLK = `TB_TCLK;   // core clock override (S4d: the SDC period)
`else
    localparam real TCLK = 2.4;        // core clock (S2 synthesis target)
`endif
`ifdef TB_DLY
    localparam real DLY  = `TB_DLY;     // input drive delay override (S7c timed GLS: between
                                        // set_input_delay -min 0.34 and -max 0.68 of the SDC)
`else
    localparam real DLY  = 0.1;
`endif
`ifdef GLS_SDF
    localparam real TRST = 1.0;         // t_test_mode: reset pin pulse and settle time (S7c timed
                                        // GLS: reset pin -> rst_*_n > 50 ps, RN min width 133 ps)
`else
    localparam real TRST = 0.05;
`endif
    localparam int  LAT  = 21;

    real   tpclk, ratio;
    localparam real RATIO_LIST [7] = '{0.3, 0.45, 0.8, 1.0, 1.7, 3.0, 5.0};   // t_clk_ratio
    string test;
    int    seed, rdy_pct, errors;

    //-------------------------------------------------------------------------
    // DUT
    //-------------------------------------------------------------------------
    logic clk = 0, PCLK = 0, rst_n = 1, PRESETn = 1, test_mode = 0;
    logic a_valid = 0, a_bank = 0, w_valid = 0, w_bank = 0, c_ready = 0;
    logic [N*8-1:0] a_data = '0, w_data = '0;
    wire  a_ready, w_ready, c_valid;
    wire  [N*32-1:0] c_data;
    logic PSEL = 0, PENABLE = 0, PWRITE = 0;
    logic [11:0] PADDR = '0;
    logic [31:0] PWDATA = '0;
    wire  [31:0] PRDATA;
    wire  PREADY, PSLVERR, irq;

    sa_top dut (
        .clk(clk), .rst_n(rst_n),
        .a_valid(a_valid), .a_ready(a_ready), .a_data(a_data), .a_bank(a_bank),
        .w_valid(w_valid), .w_ready(w_ready), .w_data(w_data), .w_bank(w_bank),
        .c_valid(c_valid), .c_ready(c_ready), .c_data(c_data),
        .PCLK(PCLK), .PRESETn(PRESETn), .PSEL(PSEL), .PENABLE(PENABLE),
        .PWRITE(PWRITE), .PADDR(PADDR), .PWDATA(PWDATA), .PRDATA(PRDATA),
        .PREADY(PREADY), .PSLVERR(PSLVERR), .irq(irq),
`ifdef GLS
        // scan netlist (Genus DFT): scan ports held in functional mode
        .scan_en(1'b0),
        .scan_in_0(1'b0), .scan_in_1(1'b0), .scan_in_2(1'b0), .scan_in_3(1'b0),
        .scan_in_4(1'b0), .scan_in_5(1'b0), .scan_in_6(1'b0), .scan_in_7(1'b0),
        .scan_in_8(1'b0),
        .scan_out_0(), .scan_out_1(), .scan_out_2(), .scan_out_3(), .scan_out_4(),
        .scan_out_5(), .scan_out_6(), .scan_out_7(), .scan_out_8(),
`endif
        .test_mode(test_mode)
    );

    // white-box probes (perf model, commit point, coverage only)
`ifdef GLS
    // gate-level netlist: RTL-internal wires that synthesis removed are
    // rebuilt from nets / flop outputs that the netlist keeps (S4c).
    // A kept net name does not guarantee the RTL polarity: the net cmd_q[0]
    // is the QN pin of cmd_q_reg[0] (PNR_LOG L-27), so flop bits are probed
    // on the Q pin of the flop instance.
    wire       p_rst_core_n = dut.rst_core_n;
    wire       p_rst_apb_n  = dut.rst_apb_n;
    wire       p_busy       = dut.u_core.busy_c;
    wire       p_idle       = (dut.u_core.rows_inside == 5'd0);    // RTL: idle = (rows_inside == 0)
    wire       p_en_q       = dut.u_core.en_q_reg.Q;
    wire       p_enable_s   = dut.u_core.enable_s;
    wire       p_cfg_apply  = dut.u_core.cfg_apply;
    wire       p_do_clear   = dut.u_core.cmd_go & dut.u_core.\cmd_q_reg[0] .Q;   // RTL: do_clear
    wire       p_do_snap    = dut.u_core.do_snap;
    wire [1:0] p_bank_busy  = dut.u_core.bank_busy;
`else
    wire       p_rst_core_n = dut.rst_core_n;
    wire       p_rst_apb_n  = dut.rst_apb_n;
    wire       p_busy       = dut.u_core.busy_c;
    wire       p_idle       = dut.u_core.idle;
    wire       p_en_q       = dut.u_core.en_q;
    wire       p_enable_s   = dut.u_core.enable_s;
    wire       p_cfg_apply  = dut.u_core.cfg_apply;
    wire       p_do_clear   = dut.u_core.do_clear;
    wire       p_do_snap    = dut.u_core.do_snap;
    wire [1:0] p_bank_busy  = dut.u_core.bank_busy;
`endif

    //-------------------------------------------------------------------------
    // clocks: PCLK period = ratio x clk period, random phase (seed)
    //-------------------------------------------------------------------------
    initial begin
        int r100;
        if (!$value$plusargs("TEST=%s", test)) test = "t_smoke";
        if (!$value$plusargs("SEED=%d", seed)) seed = 1;
        void'($urandom(seed));
        if ($value$plusargs("RATIO=%d", r100)) ratio = r100 / 100.0;
        else if (test == "t_clk_ratio") begin
            ratio = RATIO_LIST[seed % 7];
        end else ratio = $urandom_range(30, 500) / 100.0;
        tpclk = TCLK * ratio;
        fork
            forever #(TCLK/2) clk = ~clk;
            begin #(tpclk * $urandom_range(0, 99) / 100.0); forever #(tpclk/2) PCLK = ~PCLK; end
        join_none
    end

    //-------------------------------------------------------------------------
    // models
    //-------------------------------------------------------------------------
    sa_cfg      sh, pend, act;           // shadow (written), committed, active
    wmat_t      m_w [2];
    bit         m_loaded [2];
    exp_row_t   exp_q [$];
    int unsigned rows_sent, rows_got, wrows_sent;
    bit         sink_hold;
    bit         verbose = $test$plusargs("VERBOSE");
    int         stall_max = 20;

    function automatic sa_cfg zero_cfg();
        sa_cfg g = new();
        foreach (g.bias[c]) begin g.bias[c] = 0; g.mult[c] = 0; g.shift[c] = 0; end
        g.zp = 0; g.relu = 0; g.byp = 0;
        return g;
    endfunction

    // configuration a row accepted on this edge uses (spec 7: rows accepted
    // from the commit-effective cycle on use the new configuration)
    function automatic sa_cfg cur_cfg();
        return p_cfg_apply ? pend : act;
    endfunction

    always @(posedge clk) if (p_rst_core_n && p_cfg_apply) act = pend;

    function automatic logic signed [7:0] rnd8(int mode);
        int k = $urandom_range(0, 99);
        if (mode == 1) begin                       // corner-heavy
            case (k % 6)
                0: return -128;  1: return -1;  2: return 0;
                3: return 1;     4: return 127; default: return $urandom_range(0, 255);
            endcase
        end
        if (k < 8)  return -128;
        if (k < 16) return 127;
        return $urandom_range(0, 255);
    endfunction

    function automatic wmat_t rand_wmat(int mode);
        wmat_t w;
        foreach (w[r, c]) w[r][c] = rnd8(mode);
        return w;
    endfunction

    function automatic int rand_gap();
        int k = $urandom_range(0, 99);
        if (k < 50) return 0;
        if (k < 70) return 1;
        if (k < 90) return $urandom_range(2, 7);
        return $urandom_range(8, 12);
    endfunction

    //-------------------------------------------------------------------------
    // functional coverage (vPlan section 4)
    //-------------------------------------------------------------------------
    covergroup cg_values with function sample(logic signed [7:0] v, bit is_w);
        option.per_instance = 1;
        cp_a: coverpoint v iff (!is_w) { bins m128 = {-128}; bins m1 = {-1}; bins zero = {0};
                                         bins p1 = {1}; bins p127 = {127};
                                         bins other = {[-127:-2], [2:126]}; }
        cp_w: coverpoint v iff (is_w)  { bins m128 = {-128}; bins m1 = {-1}; bins zero = {0};
                                         bins p1 = {1}; bins p127 = {127};
                                         bins other = {[-127:-2], [2:126]}; }
    endgroup

    covergroup cg_acc with function sample(longint acc);
        option.per_instance = 1;
        cp_acc: coverpoint acc { bins min = {-130048}; bins neg = {[-130047:-1]}; bins zero = {0};
                                 bins pos = {[1:131071]}; bins max = {131072}; }
    endgroup

    covergroup cg_postproc with function sample(int s, logic [15:0] m, logic signed [7:0] zp,
                                                bit relu, bit byp, logic [3:0] info);
        option.per_instance = 1;
        cp_s:     coverpoint s iff (!byp)        { bins s[] = {[0:31]}; }
        cp_zp:    coverpoint zp iff (!byp)       { bins neg = {[-128:-1]}; bins zero = {0}; bins pos = {[1:127]}; }
        cp_m:     coverpoint m iff (!byp)        { bins zero = {0}; bins one = {1}; bins mid = {[2:65534]};
                                                   bins max = {65535}; }
        cp_clamp: coverpoint info[1:0] iff (!byp) { bins in_range = {0}; bins lo = {1}; bins hi = {2}; }
        cp_mode:  coverpoint {relu, byp}         { bins int8 = {0}; bins int8_relu = {2};
                                                   bins bypass = {1}; bins bypass_relu = {3}; }
    endgroup

    covergroup cg_bias with function sample(logic signed [31:0] b, bit byp, logic [3:0] info);
        option.per_instance = 1;
        cp_bias: coverpoint b { bins min = {32'sh8000_0000}; bins neg = {[-2147483647:-1]};
                                bins zero = {0}; bins pos = {[1:2147483646]}; bins max = {2147483647}; }
        cp_sat:  coverpoint info[3:2] iff (byp) { bins none = {0}; bins pos = {1}; bins neg = {2}; }
    endgroup

    covergroup cg_stream with function sample(int kind, int v);
        option.per_instance = 1;
        cp_a_gap: coverpoint v iff (kind == 0) { bins g0 = {0}; bins g1 = {1}; bins g2_7 = {[2:7]}; bins g8 = {[8:$]}; }
        cp_w_gap: coverpoint v iff (kind == 1) { bins g0 = {0}; bins g1 = {1}; bins g2_7 = {[2:7]}; bins g8 = {[8:$]}; }
        cp_stall: coverpoint v iff (kind == 2) { bins l1 = {1}; bins l2 = {2}; bins l3_7 = {[3:7]}; bins l8 = {[8:$]}; }
        cp_pos:   coverpoint v iff (kind == 3) { bins first = {0}; bins middle = {1}; bins last = {2}; }
    endgroup

    covergroup cg_bank with function sample(int ev);
        option.per_instance = 1;
        cp_ev: coverpoint ev { bins a_bank0 = {0}; bins a_bank1 = {1}; bins w_bank0 = {2}; bins w_bank1 = {3};
                               bins load_other_inflight = {4}; bins load_blocked = {5}; }
    endgroup

    covergroup cg_err with function sample(int typ, int act_k, bit irq_en);
        option.per_instance = 1;
        cp_typ: coverpoint typ   { bins not_loaded = {0}; bins partial = {1}; }
        cp_act: coverpoint act_k { bins set = {0}; bins w1c = {1}; }
        cp_irq: coverpoint irq_en;
        x_all:  cross cp_typ, cp_act, cp_irq;
    endgroup

    // code = class*4 + write*2 + pslverr, only the legal combinations
    covergroup cg_csr with function sample(int code);
        option.per_instance = 1;
        cp_acc: coverpoint code {
            bins id_r = {0};          bins id_w_err = {3};
            bins ctrl_r = {4};        bins ctrl_w = {6};
            bins status_r = {8};      bins status_w = {10};
            bins irqen_r = {12};      bins irqen_w = {14};
            bins commit_r_err = {17}; bins commit_w = {18};  bins commit_w_pend = {19};
            bins zp_r = {20};         bins zp_w = {22};      bins zp_w_pend = {23};
            bins mode_r = {24};       bins mode_w = {26};    bins mode_w_pend = {27};
            bins bias_r = {28};       bins bias_w = {30};    bins bias_w_pend = {31};
            bins scale_r = {32};      bins scale_w = {34};   bins scale_w_pend = {35};
            bins pctrl_r_err = {37};  bins pctrl_w = {38};
            bins perf_r = {40};       bins perf_w_err = {43};
            bins unmapped_r = {45};   bins unmapped_w = {47};
        }
    endgroup

    covergroup cg_commit with function sample(int k);
        option.per_instance = 1;
        cp_k: coverpoint k { bins idle = {0}; bins busy = {1}; bins back_to_back = {2}; }
    endgroup

    covergroup cg_reset with function sample(int kind, int state);
        option.per_instance = 1;
        cp_kind:  coverpoint kind  { bins rst_n = {0}; bins presetn = {1}; bins both = {2}; }
        cp_state: coverpoint state { bins idle = {0}; bins streaming = {1}; bins cfg_hs = {2}; bins cmd_hs = {3}; }
        x_all:    cross cp_kind, cp_state;
    endgroup

    covergroup cg_clk with function sample(int r);
        option.per_instance = 1;
        cp_ratio: coverpoint r { bins lt_0p5 = {0}; bins r0p5_1 = {1}; bins r1_2 = {2}; bins gt_2 = {3}; }
    endgroup

    cg_values   cov_values   = new();
    cg_acc      cov_acc      = new();
    cg_postproc cov_postproc = new();
    cg_bias     cov_bias     = new();
    cg_stream   cov_stream   = new();
    cg_bank     cov_bank     = new();
    cg_err      cov_err      = new();
    cg_csr      cov_csr      = new();
    cg_commit   cov_commit   = new();
    cg_reset    cov_reset    = new();
    cg_clk      cov_clk      = new();

    //-------------------------------------------------------------------------
    // APB master
    //-------------------------------------------------------------------------
    semaphore apb_sem = new(1);              // several processes may use the APB

    task automatic apb_xfer(input bit wr, input logic [11:0] addr, input logic [31:0] wdata,
                            output logic [31:0] rdata, output bit slverr);
        apb_sem.get(1);
        repeat ($urandom_range(0, 2)) @(posedge PCLK);
        @(posedge PCLK); #DLY;
        PSEL = 1; PENABLE = 0; PWRITE = wr; PADDR = addr; PWDATA = wdata;
        @(posedge PCLK); #DLY;
        PENABLE = 1;
        do @(posedge PCLK); while (!PREADY);
        rdata = PRDATA; slverr = PSLVERR;
        cov_csr.sample(int'(addr_class(addr)) * 4 + wr * 2 + slverr);
        #DLY; PSEL = 0; PENABLE = 0; PWRITE = 0; PWDATA = $urandom();
        apb_sem.put(1);
    endtask

    task automatic apb_wr(input logic [11:0] addr, input logic [31:0] d, input bit exp_err = 0);
        logic [31:0] rd; bit e;
        apb_xfer(1, addr, d, rd, e);
        if (e !== exp_err) begin
            errors++; $display("ERROR %0t APB write 0x%03h: PSLVERR=%0b expected %0b", $time, addr, e, exp_err);
        end
    endtask

    task automatic apb_rd(input logic [11:0] addr, output logic [31:0] d, input bit exp_err = 0);
        bit e;
        apb_xfer(0, addr, 32'd0, d, e);
        if (e !== exp_err) begin
            errors++; $display("ERROR %0t APB read 0x%03h: PSLVERR=%0b expected %0b", $time, addr, e, exp_err);
        end
    endtask

    task automatic apb_chk(input logic [11:0] addr, input logic [31:0] exp, input string what);
        logic [31:0] d;
        apb_rd(addr, d);
        if (d !== exp) begin
            errors++; $display("ERROR %0t %s: read 0x%03h = 0x%08h expected 0x%08h", $time, what, addr, d, exp);
        end
    endtask

    task automatic wait_idle();
        logic [31:0] st;
        do apb_rd(A_STATUS, st); while (st[0] || exp_q.size() != 0);
    endtask

    task automatic write_cfg(sa_cfg g);
        for (int c = 0; c < N; c++) begin
            apb_wr(A_BIAS0  + 4*c, g.bias[c]);
            apb_wr(A_SCALE0 + 4*c, {11'd0, g.shift[c], g.mult[c]});
        end
        apb_wr(A_ZP,   {24'd0, g.zp});
        apb_wr(A_MODE, {30'd0, g.byp, g.relu});
        sh = g.copy();
    endtask

    // commit and wait until it took effect; kind for cg_commit
    task automatic commit(input bit wait_done = 1, input int kind = -1);
        logic [31:0] st;
        if (kind < 0) kind = p_idle ? 0 : 1;
        apb_wr(A_COMMIT, 32'd1);
        pend = sh.copy();
        cov_commit.sample(kind);
        if (wait_done) do apb_rd(A_STATUS, st); while (st[1]);
    endtask

    task automatic set_rand_cfg(input int byp = -1, input int relu = -1);
        sa_cfg g = new();
        if (!g.randomize()) begin errors++; $display("ERROR randomize cfg"); end
        if (byp  >= 0) g.byp  = byp;
        if (relu >= 0) g.relu = relu;
        write_cfg(g);
        commit();
        $display("%0t config: %s", $time, g.str());
    endtask

    //-------------------------------------------------------------------------
    // W driver: N rows, bottom row first; rows < N gives a partial load
    //-------------------------------------------------------------------------
    task automatic load_w(int bank, wmat_t w, int rows = N, bit gaps = 1);
        m_loaded[bank] = 0;
        @(posedge clk); #DLY;
        for (int i = 0; i < rows; i++) begin      // gap 0 = back-to-back rows
            int r = N - 1 - i;
            int g = gaps ? rand_gap() : 0;
            cov_stream.sample(1, g);
            if (g > 0) begin
                w_valid = 0; w_data = {$urandom(), $urandom()}; w_bank = $urandom();
                repeat (g) @(posedge clk);
                #DLY;
            end
            w_valid = 1; w_bank = bank;
            for (int c = 0; c < N; c++) w_data[c*8 +: 8] = w[r][c];
            do @(posedge clk); while (!w_ready);
            for (int c = 0; c < N; c++) cov_values.sample(w[r][c], 1);
            wrows_sent++;
            #DLY;
        end
        w_valid = 0; w_data = {$urandom(), $urandom()}; w_bank = $urandom();
        if (rows == N) begin m_w[bank] = w; m_loaded[bank] = 1; end
    endtask

    //-------------------------------------------------------------------------
    // A driver: one tile of rows; the expected row is computed at acceptance
    //-------------------------------------------------------------------------
    task automatic send_tile(int bank, int rows, int vmode = 0, bit gaps = 1, int fixed = 999);
        row_t a;
        exp_row_t e;
        @(posedge clk); #DLY;
        for (int m = 0; m < rows; m++) begin      // gap 0 = back-to-back rows
            int g = gaps ? rand_gap() : 0;
            cov_stream.sample(0, g);
            if (g > 0) begin
                a_valid = 0; a_data = {$urandom(), $urandom()}; a_bank = $urandom();
                repeat (g) @(posedge clk);
                #DLY;
            end
            for (int k = 0; k < N; k++) begin
                a[k] = (fixed != 999) ? fixed[7:0] : rnd8(vmode);
                a_data[k*8 +: 8] = a[k];
            end
            a_valid = 1; a_bank = bank;
            do @(posedge clk); while (!a_ready);
            begin
                sa_cfg g = cur_cfg();
                e.chk = m_loaded[bank];
                e.tile_pos = (m == 0) ? 0 : (m == rows - 1) ? 2 : 1;
                for (int c = 0; c < N; c++) begin
                    logic [3:0] info;
                    longint acc = acc_col(a, m_w[bank], c);
                    e.d[c*32 +: 32] = golden(acc, g, c, info);
                    if (e.chk) begin
                        cov_acc.sample(acc);
                        cov_postproc.sample(g.shift[c], g.mult[c], g.zp, g.relu, g.byp, info);
                        cov_bias.sample(g.bias[c], g.byp, info);
                    end
                end
                for (int k = 0; k < N; k++) cov_values.sample(a[k], 0);
                exp_q.push_back(e);
            end
            rows_sent++;
            #DLY;
        end
        a_valid = 0; a_data = {$urandom(), $urandom()}; a_bank = $urandom();
    endtask

    // tiles alternating banks, the next load overlaps the current tile
    task automatic run_traffic(int tiles, int rmax, int vmode = 0, bit cfg_change = 0);
        load_w(0, rand_wmat(vmode));
        for (int t = 0; t < tiles; t++) begin
            if (cfg_change && t > 0 && t % 4 == 0) begin
                wait_idle();
                set_rand_cfg();
            end
            if (verbose) $display("%0t tile %0d bank %0d (sent %0d, got %0d)", $time, t, t % 2, rows_sent, rows_got);
            fork
                send_tile(t % 2, $urandom_range(1, rmax), vmode);
                if (t + 1 < tiles) load_w((t + 1) % 2, rand_wmat(vmode));
            join
        end
        wait_idle();
    endtask

    //-------------------------------------------------------------------------
    // C sink + scoreboard
    //-------------------------------------------------------------------------
    int stall_left, stall_len;

    always @(posedge clk) begin
        if (!p_rst_core_n) begin
            exp_q.delete();
            stall_len = 0;
        end else begin
            if (c_valid && c_ready) begin
                if (exp_q.size() == 0) begin
                    errors++; $display("ERROR %0t unexpected output row", $time);
                end else begin
                    exp_row_t e;
                    e = exp_q.pop_front();
                    if (e.chk && c_data !== e.d) begin
                        errors++;
                        if (errors < 10)
                            for (int c = 0; c < N; c++)
                                if (c_data[c*32 +: 32] !== e.d[c*32 +: 32])
                                    $display("ERROR %0t row %0d col %0d: got %0d (0x%08h) exp %0d (0x%08h)",
                                             $time, rows_got, c, $signed(c_data[c*32 +: 32]), c_data[c*32 +: 32],
                                             $signed(e.d[c*32 +: 32]), e.d[c*32 +: 32]);
                    end
                end
                rows_got++;
            end
            // stall length / position coverage
            if (c_valid && !c_ready) begin
                if (stall_len == 0 && exp_q.size() != 0) cov_stream.sample(3, exp_q[0].tile_pos);
                stall_len++;
            end else if (stall_len != 0) begin
                cov_stream.sample(2, stall_len);
                stall_len = 0;
            end
        end
        #DLY;
        if (sink_hold)            c_ready = 0;
        else if (stall_left > 0)  begin c_ready = 0; stall_left--; end
        else if ($urandom_range(0, 99) >= rdy_pct) begin
            int k;
            k = $urandom_range(0, 99);
            c_ready = 0;
            stall_left = (k < 40) ? 0 : (k < 60) ? 1 : (k < 85) ? $urandom_range(2, 6) : $urandom_range(7, stall_max - 1);
        end else c_ready = 1;
    end

    // bank events
    always @(posedge clk) if (p_rst_core_n) begin
        if (a_valid && a_ready) cov_bank.sample(a_bank);
        if (w_valid && w_ready) begin
            cov_bank.sample(2 + w_bank);
            if (p_bank_busy[!w_bank]) cov_bank.sample(4);
        end
        if (w_valid && !w_ready && p_en_q) cov_bank.sample(5);
    end

    //-------------------------------------------------------------------------
    // perf model (vPlan F11): mirrors the counter definitions of spec 7 on
    // the core clock; snapshot = counter values before the snapshot edge
    //-------------------------------------------------------------------------
    logic [31:0] pm [5];          // CYC_BUSY CYC_STALL ROWS_A ROWS_C ROWS_W
    logic [31:0] pm_snap [5];

    always @(posedge clk) begin
        if (!p_rst_core_n) begin
            foreach (pm[i]) begin pm[i] = 0; pm_snap[i] = 0; end
        end else begin
            if (p_do_snap) pm_snap = pm;
            if (p_do_clear) foreach (pm[i]) pm[i] = 0;
            else begin
                if (p_busy)                           pm[0]++;
                if (p_busy && p_enable_s && !p_en_q)  pm[1]++;
                if (a_valid && a_ready)               pm[2]++;
                if (c_valid && c_ready)               pm[3]++;
                if (w_valid && w_ready)               pm[4]++;
            end
        end
    end

    task automatic perf_snapshot_check(input string what);
        apb_wr(A_PCTRL, 32'h2);
        for (int i = 0; i < 5; i++) apb_chk(A_PERF0 + 4*i, pm_snap[i], $sformatf("%s PERF[%0d]", what, i));
    endtask

    //-------------------------------------------------------------------------
    // reset
    //-------------------------------------------------------------------------
    task automatic models_reset();
        act = zero_cfg(); pend = zero_cfg(); sh = zero_cfg();
        m_loaded[0] = 0; m_loaded[1] = 0;
        sink_hold = 0; stall_left = 0;
    endtask

    task automatic reset_pins_assert(int kind);
        #($urandom_range(0, 99) / 100.0 * TCLK);          // asynchronous assertion
        if (kind != 1) rst_n   = 0;
        if (kind != 0) PRESETn = 0;
    endtask

    task automatic reset_release();
        a_valid = 0; w_valid = 0; PSEL = 0; PENABLE = 0; PWRITE = 0;
        apb_sem = new(1);                        // a killed transfer may hold the key
        models_reset();
        repeat ($urandom_range(1, 5)) @(posedge clk);
        #($urandom_range(0, 99) / 100.0 * TCLK);
        rst_n = 1; PRESETn = 1;
        wait (p_rst_core_n && p_rst_apb_n);
        repeat (2) @(posedge PCLK);
    endtask

    task automatic check_reset_values(string what);
        apb_chk(A_ID,     ID_VALUE, {what, " ID"});
        apb_chk(A_CTRL,   32'd0,    {what, " CTRL"});
        apb_chk(A_STATUS, 32'd0,    {what, " STATUS"});
        apb_chk(A_IRQEN,  32'd0,    {what, " IRQ_EN"});
        apb_chk(A_ZP,     32'd0,    {what, " OUT_ZP"});
        apb_chk(A_MODE,   32'd0,    {what, " MODE"});
        for (int c = 0; c < N; c++) begin
            apb_chk(A_BIAS0  + 4*c, 32'd0, {what, " BIAS"});
            apb_chk(A_SCALE0 + 4*c, 32'd0, {what, " SCALE"});
        end
        for (int i = 0; i < 5; i++) apb_chk(A_PERF0 + 4*i, 32'd0, {what, " PERF (perf_q)"});
        if (irq !== 1'b0) begin errors++; $display("ERROR %s irq = %b after reset", what, irq); end
    endtask

    // bring up after reset: config, enable, both banks loaded
    task automatic bring_up(int byp = -1);
        set_rand_cfg(byp);
        apb_wr(A_CTRL, 32'd1);
    endtask

    //=========================================================================
    // tests
    //=========================================================================
    task automatic t_smoke();
        rdy_pct = 100;
        set_rand_cfg(1, 0);                     // BYPASS first: raw GEMM
        apb_wr(A_CTRL, 32'd1);
        load_w(0, rand_wmat(0));
        send_tile(0, 1, 0, 0);                  // one row into an empty core: latency (SVA L1)
        wait_idle();
        if (!$value$plusargs("RDY=%d", rdy_pct)) rdy_pct = 70;
        run_traffic(4, 24);
        wait_idle(); set_rand_cfg(0, 0); run_traffic(4, 24);
        wait_idle(); set_rand_cfg(0, 1); run_traffic(4, 24);
    endtask

    task automatic t_rand_gemm();
        if (!$value$plusargs("RDY=%d", rdy_pct)) rdy_pct = $urandom_range(40, 100);
        bring_up();
        run_traffic(32, 32, 0, 1);
    endtask

    // S4d power workload: dense streaming (no gaps, c_ready always high),
    // 16 tiles x 64 rows, the next weight bank loaded while a tile streams
    task automatic t_power();
        rdy_pct = 100;
        bring_up(0);
        load_w(0, rand_wmat(0), N, 0);
        for (int t = 0; t < 16; t++) begin
            fork
                send_tile(t % 2, 64, 0, 0);
                if (t + 1 < 16) load_w((t + 1) % 2, rand_wmat(0), N, 0);
            join
        end
        wait_idle();
    endtask

    task automatic t_corner_values();
        wmat_t w;
        int    av [3] = '{-128, -128, 127};
        int    wv [3] = '{-128, 127, 127};
        if (!$value$plusargs("RDY=%d", rdy_pct)) rdy_pct = 80;
        write_cfg(zero_cfg()); sh.byp = 1; write_cfg(sh); commit();   // BYPASS, bias 0: raw sums
        apb_wr(A_CTRL, 32'd1);
        for (int i = 0; i < 3; i++) begin        // sum of products at max / min / large positive
            foreach (w[r, c]) w[r][c] = wv[i];
            load_w(i % 2, w);
            send_tile(i % 2, 4, 0, 1, av[i]);
        end
        wait_idle();
        run_traffic(8, 16, 1);                   // corner-heavy random values
        set_rand_cfg(0);
        run_traffic(8, 16, 1);
    endtask

    task automatic t_postproc_sweep();
        if (!$value$plusargs("RDY=%d", rdy_pct)) rdy_pct = 90;
        apb_wr(A_CTRL, 32'd1);
        for (int k = 0; k < 32; k++) begin
            sa_cfg g = new();
            int    md = k / 8;                                           // 0..15: INT8, 16..31: BYPASS
            void'(g.randomize());
            for (int c = 0; c < N; c++) g.shift[c] = (k + 4 * c) % 32;   // every column sees S = 0..31
            g.relu = md[0]; g.byp = md[1];
            if (k == 0) begin g.mult[0] = 0; g.mult[1] = 1; g.mult[2] = 16'hFFFF; end
            case (k % 3)                                                 // ZP sign
                0: g.zp = -$urandom_range(1, 128);
                1: g.zp = 0;
                default: g.zp = $urandom_range(1, 127);
            endcase
            wait_idle();
            write_cfg(g); commit();
            run_traffic(2, 8);
        end
        begin                                    // saturation both ways in BYPASS
            sa_cfg g = zero_cfg();
            for (int c = 0; c < N; c++) g.bias[c] = c[0] ? 32'sh7FFF_FFFF : 32'sh8000_0000;
            for (int relu = 0; relu < 2; relu++) begin
                g.byp = 1; g.relu = relu;
                wait_idle(); write_cfg(g); commit();
                run_traffic(2, 12);
            end
        end
    endtask

    task automatic t_backpressure();
        int list [4] = '{100, 70, 25, 5};
        bit done = 0;
        if (!$value$plusargs("RDY=%d", rdy_pct)) rdy_pct = list[seed % 4];
        stall_max = 24;
        bring_up();
        fork
            begin run_traffic(12, 24, 0, 1); done = 1; end
            while (!done) begin                  // enable = 0 freezes the core, nothing is lost
                repeat ($urandom_range(50, 300)) @(posedge clk);
                apb_wr(A_CTRL, 32'd0);
                repeat ($urandom_range(5, 60)) @(posedge clk);
                apb_wr(A_CTRL, 32'd1);
            end
        join
    endtask

    task automatic t_bank();
        wmat_t w0 = rand_wmat(0), w0b = rand_wmat(0), w1 = rand_wmat(0);
        if (!$value$plusargs("RDY=%d", rdy_pct)) rdy_pct = 80;
        bring_up();
        load_w(0, w0);
        // reload bank 0 while its rows are inside: the load must wait (w_ready = 0)
        fork
            send_tile(0, 20, 0, 0);
            begin
                @(posedge clk iff (a_valid && a_ready)); #DLY;
                load_w(1, w1, N, 0);         // other bank: loads while bank 0 is in use
                load_w(0, w0b, N, 0);        // bank 0: blocked until its rows have left
            end
        join
        wait_idle();
        send_tile(0, 8);                         // must use the new bank-0 weights
        send_tile(1, 8);
        wait_idle();
        rdy_pct = 100;                           // full pipeline: 20 rows inside, 17 per bank
        send_tile(1, 24, 0, 0);
        send_tile(0, 24, 0, 0);
        wait_idle();
        rdy_pct = 80;
        run_traffic(12, 20);
    endtask

    task automatic t_errors();
        logic [31:0] st;
        if (!$value$plusargs("RDY=%d", rdy_pct)) rdy_pct = 90;
        bring_up(1);
        for (int ie = 0; ie < 2; ie++) begin
            apb_wr(A_IRQEN, ie ? 32'h3 : 32'h0);
            // err_not_loaded: bank 1 never loaded (after a partial load, not loaded either)
            send_tile(1, 2);
            wait_idle();
            apb_rd(A_STATUS, st);
            if (st[9:8] !== 2'b01) begin errors++; $display("ERROR err_not_loaded: STATUS = 0x%08h", st); end
            repeat (4) @(posedge PCLK);
            if (irq !== ie[0]) begin errors++; $display("ERROR irq = %b with IRQ_EN = %0d", irq, ie); end
            cov_err.sample(0, 0, ie);
            apb_wr(A_STATUS, 32'h100);           // W1C
            apb_chk(A_STATUS, 32'd0, "after W1C err_not_loaded");
            apb_wr(A_PCTRL, 32'h2);              // another command after the W1C
            repeat (4) @(posedge PCLK);
            if (irq !== 1'b0) begin errors++; $display("ERROR irq not cleared"); end
            cov_err.sample(0, 1, ie);

            // err_partial: 3 rows of bank 0, then bank 1
            load_w(0, rand_wmat(0), 3);
            load_w(1, rand_wmat(0));
            apb_rd(A_STATUS, st);
            if (st[9:8] !== 2'b10) begin errors++; $display("ERROR err_partial: STATUS = 0x%08h", st); end
            repeat (4) @(posedge PCLK);
            if (irq !== ie[0]) begin errors++; $display("ERROR irq = %b with IRQ_EN = %0d", irq, ie); end
            cov_err.sample(1, 0, ie);
            // rows of A while their bank is being reloaded: err_not_loaded again
            load_w(1, rand_wmat(0), 4);
            send_tile(1, 1);
            wait_idle();
            apb_rd(A_STATUS, st);
            if (st[9:8] !== 2'b11) begin errors++; $display("ERROR both errors: STATUS = 0x%08h", st); end
            load_w(1, rand_wmat(0), N - 4);      // finish the bank-1 load (no new error)
            apb_wr(A_STATUS, 32'h300);
            apb_chk(A_STATUS, 32'd0, "after W1C both");
            cov_err.sample(1, 1, ie);
            // the core still works afterwards
            load_w(0, rand_wmat(0));
            send_tile(0, 6);
            load_w(1, rand_wmat(0));
            send_tile(1, 6);
            wait_idle();
            apb_chk(A_STATUS, 32'd0, "after good traffic");
            load_w(1, rand_wmat(0), 2);          // leave bank 1 "not loaded" for the next round
            load_w(0, rand_wmat(0));
            apb_wr(A_STATUS, 32'h300);
        end
    endtask

    task automatic t_csr_access();
        logic [11:0] unm [7] = '{12'h01C, 12'h078, 12'h07C, 12'h100, 12'h400, 12'h7FC, 12'hFFC};
        logic [31:0] d;
        check_reset_values("reset");
        apb_chk(12'h001, ID_VALUE, "unaligned ID");                   // PADDR[1:0] ignored
        apb_chk(12'h002, ID_VALUE, "unaligned ID");
        apb_chk(12'h003, ID_VALUE, "unaligned ID");
        apb_wr(12'h006, 32'd1); apb_chk(A_CTRL, 32'd1, "unaligned CTRL write");
        for (int i = 0; i < 20; i++) begin
            logic [31:0] v = $urandom();
            apb_wr(A_CTRL,  v);  apb_chk(A_CTRL,  {31'd0, v[0]}, "CTRL");
            apb_wr(A_IRQEN, v);  apb_chk(A_IRQEN, {30'd0, v[1:0]}, "IRQ_EN");
            apb_wr(A_ZP,    v);  apb_chk(A_ZP,    {24'd0, v[7:0]}, "OUT_ZP");
            apb_wr(A_MODE,  v);  apb_chk(A_MODE,  {30'd0, v[1:0]}, "MODE");
            for (int c = 0; c < N; c++) begin
                logic [31:0] b = $urandom(), s = $urandom();
                apb_wr(A_BIAS0 + 4*c, b);   apb_wr(A_SCALE0 + 4*c, s);
                apb_chk(A_BIAS0 + 4*c, b, "BIAS"); apb_chk(A_SCALE0 + 4*c, {11'd0, s[20:0]}, "SCALE");
            end
        end
        apb_wr(A_CTRL, 32'd0);
        apb_wr(A_ID, 32'hFFFF_FFFF, 1);
        apb_chk(A_ID, ID_VALUE, "ID after write");
        for (int i = 0; i < 5; i++) apb_wr(A_PERF0 + 4*i, 32'd1, 1);
        apb_rd(A_COMMIT, d, 1);
        apb_rd(A_PCTRL, d, 1);
        foreach (unm[i]) begin apb_rd(unm[i], d, 1); apb_wr(unm[i], 32'd1, 1); end
        apb_wr(A_STATUS, 32'h0);                 // W1C with nothing set: wait states, no change
        apb_wr(A_STATUS, 32'h3);                 // RO bits: ignored
        apb_chk(A_STATUS, 32'd0, "STATUS after writes");
        apb_wr(A_PCTRL, 32'h0);                  // no operation, still a handshake
        apb_wr(A_COMMIT, 32'h0);                 // commit bit 0: no commit
        apb_chk(A_STATUS, 32'd0, "STATUS after COMMIT=0");
        sh = zero_cfg();
        for (int c = 0; c < N; c++) begin
            logic [31:0] b, s; apb_rd(A_BIAS0 + 4*c, b); apb_rd(A_SCALE0 + 4*c, s);
            sh.bias[c] = b; sh.mult[c] = s[15:0]; sh.shift[c] = s[20:16];
        end
        apb_rd(A_ZP, d); sh.zp = d[7:0];
        apb_rd(A_MODE, d); sh.relu = d[0]; sh.byp = d[1];
        commit();                                // whatever was left in the shadow
        apb_wr(A_CTRL, 32'd1);
        run_traffic(2, 8);
    endtask

    task automatic t_cfg_commit_busy();
        logic [31:0] st;
        sa_cfg g2 = new();
        if (!$value$plusargs("RDY=%d", rdy_pct)) rdy_pct = 90;
        bring_up(0);
        load_w(0, rand_wmat(0));
        sink_hold = 1;                           // core fills up and stays busy
        fork
            send_tile(0, 40, 0, 0);              // > 16 rows: the core holds 14 + 2
        join_none
        wait (a_valid && !a_ready);
        repeat (5) @(posedge clk);
        void'(g2.randomize());
        write_cfg(g2);                           // not pending yet: accepted
        commit(0, 1);
        apb_rd(A_STATUS, st);
        if (st[1:0] !== 2'b11) begin errors++; $display("ERROR STATUS = 0x%08h, expected busy + pending", st); end
        apb_wr(A_BIAS0,  32'h1234, 1);           // shadow is frozen while pending
        apb_wr(A_SCALE0 + 4, 32'h1, 1);
        apb_wr(A_ZP,     32'h7, 1);
        apb_wr(A_MODE,   32'h1, 1);
        apb_wr(A_COMMIT, 32'h1, 1);
        apb_chk(A_BIAS0, g2.bias[0], "BIAS while pending (unchanged)");
        apb_wr(A_CTRL,   32'd1);                 // CTRL always writable
        apb_wr(A_IRQEN,  32'd0);
        repeat (20) @(posedge clk);
        sink_hold = 0;                           // drain: the commit applies when idle
        wait fork;
        do apb_rd(A_STATUS, st); while (st[1]);
        commit(1, 2);                            // back to back, same shadow
        send_tile(0, 12);
        wait_idle();
        run_traffic(6, 16, 0, 1);
    endtask

    task automatic t_perf();
        logic [31:0] dep [5] = '{32'hFFFF_FE00, 32'hFFFF_FE00, 32'hFFFF_FFC0, 32'hFFFF_FFC0, 32'hFFFF_FFC0};
        if (!$value$plusargs("RDY=%d", rdy_pct)) rdy_pct = 60;
        bring_up();
        apb_wr(A_PCTRL, 32'h1);                  // clear
        perf_snapshot_check("after clear");
        // preset the counters near the 32-bit wrap (all bits toggle, wrap checked)
        @(posedge clk); #DLY;
`ifdef GLS
        // counters are flops in the netlist: no preset, the wrap is covered by RTL sim
        dep = '{default: 32'd0};
`else
        dut.u_core.cyc_busy  = dep[0]; dut.u_core.cyc_stall = dep[1];
        dut.u_core.rows_a    = dep[2]; dut.u_core.rows_c    = dep[3]; dut.u_core.rows_w = dep[4];
`endif
        pm = dep;
        fork
            run_traffic(10, 24);
            repeat (6) begin                     // snapshots while traffic is running
                repeat ($urandom_range(20, 80)) @(posedge PCLK);
                perf_snapshot_check("during traffic");
            end
        join
        wait_idle();
        perf_snapshot_check("idle");
        if (pm_snap[2] != dep[2] + rows_sent || pm_snap[3] != dep[3] + rows_got || pm_snap[4] != dep[4] + wrows_sent) begin
            errors++; $display("ERROR perf model vs TB counts: %0d/%0d/%0d vs %0d/%0d/%0d",
                               pm_snap[2], pm_snap[3], pm_snap[4], rows_sent, rows_got, wrows_sent);
        end
        if (pm_snap[1] == dep[1]) begin errors++; $display("ERROR CYC_STALL = 0 with c_ready at %0d%%", rdy_pct); end
        fork
            run_traffic(4, 24);
            begin repeat (100) @(posedge PCLK); apb_wr(A_PCTRL, 32'h1); end   // clear during traffic
        join
        wait_idle();
        perf_snapshot_check("after clear during traffic");
        apb_wr(A_PCTRL, 32'h3);                  // snapshot + clear together
        for (int i = 0; i < 5; i++) apb_chk(A_PERF0 + 4*i, pm_snap[i], "snapshot+clear");
        perf_snapshot_check("after snapshot+clear");
    endtask

    task automatic t_reset_mid();
        if (!$value$plusargs("RDY=%d", rdy_pct)) rdy_pct = 80;
        for (int kind = 0; kind < 3; kind++)
            for (int state = 0; state < 4; state++) begin
                bring_up();
                load_w(0, rand_wmat(0));
                load_w(1, rand_wmat(0));
                fork
                    case (state)
                        1: run_traffic(20, 24);
                        2: begin sink_hold = 1; send_tile(0, 40, 0, 0); end
                        3: forever apb_wr(A_PCTRL, 32'h2);
                        default: ;
                    endcase
                join_none
                case (state)
                    1: repeat ($urandom_range(30, 200)) @(posedge clk);
                    2: begin
                           wait (a_valid && !a_ready);
                           repeat (4) @(posedge clk);
                           write_cfg(zero_cfg()); commit(0, 1);
`ifdef GLS
                           // cfg_pending is not a net in the netlist: read STATUS[1]
                           begin logic [31:0] st; do apb_rd(A_STATUS, st); while (!st[1]); end
`else
                           @(posedge PCLK iff dut.u_csr.cfg_pending);
`endif
                       end
                    3: @(posedge PCLK iff (PSEL && PENABLE && !PREADY));
                    default: repeat (10) @(posedge clk);
                endcase
                reset_pins_assert(kind);
                cov_reset.sample(kind, state);
                disable fork;
                reset_release();
                check_reset_values($sformatf("reset kind %0d state %0d", kind, state));
                bring_up();
                load_w(0, rand_wmat(0));
                send_tile(0, 8);
                wait_idle();
            end
    endtask

    task automatic t_clk_ratio();
        if (!$value$plusargs("RDY=%d", rdy_pct)) rdy_pct = 70;
        bring_up();
        apb_wr(A_PCTRL, 32'h1);
        run_traffic(10, 24, 0, 1);
        perf_snapshot_check("clk ratio");
    endtask

    task automatic t_test_mode();
        if (!$value$plusargs("RDY=%d", rdy_pct)) rdy_pct = 90;
        // test_mode = 1: reset goes straight from the pins (no clock edge needed)
        test_mode = 1;
        repeat (3) @(posedge clk); #(TCLK / 3);
        rst_n = 0; #TRST;
        if (p_rst_core_n !== 0 || p_rst_apb_n !== 0) begin errors++; $display("ERROR test_mode: reset assert"); end
        #(TCLK / 5); rst_n = 1; #TRST;
        if (p_rst_core_n !== 1 || p_rst_apb_n !== 1) begin errors++; $display("ERROR test_mode: reset not bypassed"); end
        PRESETn = 0; #TRST;
        if (p_rst_core_n !== 0 || p_rst_apb_n !== 0) begin errors++; $display("ERROR test_mode: PRESETn assert"); end
        PRESETn = 1; #TRST;
        if (p_rst_core_n !== 1 || p_rst_apb_n !== 1) begin errors++; $display("ERROR test_mode: PRESETn bypass"); end
        models_reset();
        bring_up();
        run_traffic(2, 8);
        // test_mode = 0: synchronous deassertion, two edges of each clock
        test_mode = 0;
        @(posedge clk); #DLY; rst_n = 0; models_reset();
        repeat (3) @(posedge clk); #DLY; rst_n = 1;
        #TRST;
        if (p_rst_core_n !== 0) begin errors++; $display("ERROR rst_core_n released without the synchronizer"); end
        @(posedge clk); #TRST;
        if (p_rst_core_n !== 0) begin errors++; $display("ERROR rst_core_n released after 1 edge"); end
        @(posedge clk); #TRST;
        if (p_rst_core_n !== 1) begin errors++; $display("ERROR rst_core_n not released after 2 edges"); end
        wait (p_rst_apb_n);
        repeat (2) @(posedge PCLK);
        check_reset_values("after functional reset");
        bring_up();
        run_traffic(2, 8);
    endtask

    //-------------------------------------------------------------------------
    // main
    //-------------------------------------------------------------------------
    initial begin
        errors = 0;
        models_reset();
        #0.5;
        rst_n = 0; PRESETn = 0;                  // power-on reset (negedge at t > 0)
        #0.01;
        if (!$value$plusargs("RDY=%d", rdy_pct)) rdy_pct = 70;
        $display("tb_sa_top: test=%s seed=%0d clk=%0.2fns pclk=%0.3fns (ratio %0.2f)",
                 test, seed, TCLK, tpclk, ratio);
        cov_clk.sample(ratio < 0.5 ? 0 : ratio < 1.0 ? 1 : ratio <= 2.0 ? 2 : 3);
        repeat (3) @(posedge clk);
        #(TCLK * 0.3); rst_n = 1; PRESETn = 1;
        wait (p_rst_core_n && p_rst_apb_n);
        repeat (2) @(posedge PCLK);

        case (test)
            "t_smoke":           t_smoke();
            "t_rand_gemm":       t_rand_gemm();
            "t_corner_values":   t_corner_values();
            "t_postproc_sweep":  t_postproc_sweep();
            "t_backpressure":    t_backpressure();
            "t_bank":            t_bank();
            "t_errors":          t_errors();
            "t_csr_access":      t_csr_access();
            "t_cfg_commit_busy": t_cfg_commit_busy();
            "t_perf":            t_perf();
            "t_reset_mid":       t_reset_mid();
            "t_clk_ratio":       t_clk_ratio();
            "t_test_mode":       t_test_mode();
            "t_power":           t_power();
            default: begin errors++; $display("ERROR unknown test %s", test); end
        endcase
        wait_idle();
        repeat (10) @(posedge clk);

        $display("rows sent %0d, received %0d, weight rows %0d", rows_sent, rows_got, wrows_sent);
        if (exp_q.size() != 0) begin errors++; $display("ERROR %0d expected rows left", exp_q.size()); end
        if (errors == 0) $display("*** TEST PASSED *** %s seed %0d", test, seed);
        else             $display("*** TEST FAILED *** %s seed %0d errors=%0d", test, seed, errors);
        $finish;
    end

    initial begin
        #(TCLK * 3000000);
        $display("timeout state: exp_q=%0d sent=%0d got=%0d a_v/r=%b%b w_v/r=%b%b c_v/r=%b%b en_q=%b enable_s=%b rows_inside=%0d busy=%b bank_busy=%b PSEL=%b PREADY=%b",
                 exp_q.size(), rows_sent, rows_got, a_valid, a_ready, w_valid, w_ready, c_valid, c_ready,
                 p_en_q, p_enable_s, dut.u_core.rows_inside, p_busy, p_bank_busy, PSEL, PREADY);
        $display("*** TEST FAILED *** %s seed %0d timeout", test, seed); $finish;
    end

endmodule

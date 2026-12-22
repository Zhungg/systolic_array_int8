//=============================================================================
// File    : tb_sa_smoke.sv
// Project : sa_int8_45nm v2
// Type    : Self-checking smoke test for sa_top v2 (S2 sanity, grows into S3)
//
// * APB task model: config (bias, scale, zp, mode), commit, enable, perf.
// * Weight loads overlap the previous tile (exercises the bank interlock).
// * A rows with random bubbles, C sink with random c_ready (stall).
// * Golden model = spec section 1; scoreboard compares bit-exact, in order.
// Plusargs: +SEED=<n> +TILES=<n> +RDY=<percent c_ready high>
// Defines : CLK_NS (core period), PCLK_NS
//=============================================================================
`timescale 1ns/1ps

module tb_sa_smoke;

`ifndef CLK_NS
  `define CLK_NS 3.0
`endif
`ifndef PCLK_NS
  `define PCLK_NS 10.0
`endif
`ifndef MAC_ARCH
  `define MAC_ARCH 0
`endif

    localparam int N = 8;
    localparam real TCLK  = `CLK_NS;
    localparam real TPCLK = `PCLK_NS;
    localparam real DLY   = 0.1;

    //-------------------------------------------------------------------------
    // DUT
    //-------------------------------------------------------------------------
    logic clk = 0, rst_n = 0, PCLK = 0, PRESETn = 0;
    logic a_valid = 0, a_bank = 0, w_valid = 0, w_bank = 0, c_ready = 0;
    logic [N*8-1:0]  a_data = '0, w_data = '0;
    wire  a_ready, w_ready, c_valid;
    wire  [N*32-1:0] c_data;
    logic PSEL = 0, PENABLE = 0, PWRITE = 0;
    logic [11:0] PADDR = '0;
    logic [31:0] PWDATA = '0;
    wire  [31:0] PRDATA;
    wire  PREADY, PSLVERR, irq;

    sa_top #(.MAC_ARCH(`MAC_ARCH)) dut (
        .clk(clk), .rst_n(rst_n),
        .a_valid(a_valid), .a_ready(a_ready), .a_data(a_data), .a_bank(a_bank),
        .w_valid(w_valid), .w_ready(w_ready), .w_data(w_data), .w_bank(w_bank),
        .c_valid(c_valid), .c_ready(c_ready), .c_data(c_data),
        .PCLK(PCLK), .PRESETn(PRESETn), .PSEL(PSEL), .PENABLE(PENABLE),
        .PWRITE(PWRITE), .PADDR(PADDR), .PWDATA(PWDATA), .PRDATA(PRDATA),
        .PREADY(PREADY), .PSLVERR(PSLVERR), .irq(irq),
        .test_mode(1'b0)
    );

    always #(TCLK/2)  clk  = ~clk;
    initial begin
        #(TPCLK * 0.37);                 // arbitrary phase between the clocks
        forever #(TPCLK/2) PCLK = ~PCLK;
    end

    //-------------------------------------------------------------------------
    // reference configuration / weights (TB copy)
    //-------------------------------------------------------------------------
    int          errors = 0;
    int          seed, tiles, rdy_pct;
    logic signed [31:0] m_bias [N];
    logic        [15:0] m_mult [N];
    logic        [4:0]  m_shift[N];
    logic signed [7:0]  m_zp;
    logic               m_relu, m_byp;
    logic signed [7:0]  m_w [2][N][N];          // [bank][r][c]

    logic [N*32-1:0] exp_q [$];
    int rows_sent = 0, rows_got = 0, wrows_sent = 0;

    function automatic logic [31:0] golden(int c, logic signed [7:0] a[N], int bank);
        longint acc, s, t, r, rz, lo, y;
        acc = 0;
        for (int k = 0; k < N; k++) acc += longint'(a[k]) * longint'(m_w[bank][k][c]);
        s = acc + longint'(m_bias[c]);
        if (m_byp) begin
            y = (s > 64'sd2147483647) ? 64'sd2147483647 : (s < -64'sd2147483648) ? -64'sd2147483648 : s;
            if (m_relu && y < 0) y = 0;
            return y[31:0];
        end
        t  = s * longint'({1'b0, m_mult[c]}) + ((m_shift[c] == 0) ? 0 : (64'sd1 <<< (m_shift[c] - 1)));
        r  = t >>> m_shift[c];
        rz = r + longint'(m_zp);
        lo = m_relu ? longint'(m_zp) : -128;
        y  = (rz < lo) ? lo : (rz > 127) ? 127 : rz;
        return {{24{y[7]}}, y[7:0]};
    endfunction

    //-------------------------------------------------------------------------
    // APB master
    //-------------------------------------------------------------------------
    task automatic apb_xfer(input bit wr, input logic [11:0] addr, input logic [31:0] wdata,
                            output logic [31:0] rdata, output bit slverr);
        @(posedge PCLK); #DLY;
        PSEL = 1; PENABLE = 0; PWRITE = wr; PADDR = addr; PWDATA = wdata;
        @(posedge PCLK); #DLY;
        PENABLE = 1;
        do @(posedge PCLK); while (!PREADY);
        rdata = PRDATA; slverr = PSLVERR;
        #DLY; PSEL = 0; PENABLE = 0; PWRITE = 0;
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

    task automatic wait_idle();
        logic [31:0] st;
        do apb_rd(12'h008, st); while (st[0] || exp_q.size() != 0);
    endtask

    task automatic set_config(bit byp, bit relu);
        logic [31:0] st;
        m_byp = byp; m_relu = relu;
        m_zp  = $urandom_range(0, 255);
        for (int c = 0; c < N; c++) begin
            m_bias[c]  = byp ? $urandom() : $signed($urandom_range(0, 200000)) - 100000;
            m_mult[c]  = $urandom_range(1, 65535);
            m_shift[c] = $urandom_range(0, 31);
            apb_wr(12'h020 + 4*c, m_bias[c]);
            apb_wr(12'h040 + 4*c, {11'd0, m_shift[c], m_mult[c]});
        end
        apb_wr(12'h014, {24'd0, m_zp});
        apb_wr(12'h018, {30'd0, byp, relu});
        apb_wr(12'h010, 32'd1);                       // CFG_COMMIT
        // (PSLVERR-while-pending is tested in S3 with the core held busy)
        do apb_rd(12'h008, st); while (st[1]);        // wait cfg_pending = 0
        $display("%0t config: bypass=%0b relu=%0b zp=%0d", $time, byp, relu, m_zp);
    endtask

    //-------------------------------------------------------------------------
    // streams
    //-------------------------------------------------------------------------
    task automatic load_w(int bank);
        logic signed [7:0] w [N][N];
        for (int r = 0; r < N; r++)
            for (int c = 0; c < N; c++) w[r][c] = $urandom_range(0, 255);
        for (int r = N-1; r >= 0; r--) begin
            @(posedge clk); #DLY;
            w_valid = 1; w_bank = bank;
            for (int c = 0; c < N; c++) w_data[c*8 +: 8] = w[r][c];
            do @(posedge clk); while (!w_ready);
            wrows_sent++;
            #DLY; w_valid = 0;
        end
        m_w[bank] = w;
    endtask

    task automatic send_tile(int bank, int rows);
        logic signed [7:0] a [N];
        logic [N*32-1:0] exp;
        for (int m = 0; m < rows; m++) begin
            @(posedge clk); #DLY;
            while ($urandom_range(0, 99) < 20) begin @(posedge clk); #DLY; end   // bubbles
            for (int k = 0; k < N; k++) begin
                case ($urandom_range(0, 9))
                    0:       a[k] = -128;
                    1:       a[k] = 127;
                    default: a[k] = $urandom_range(0, 255);
                endcase
                a_data[k*8 +: 8] = a[k];
            end
            a_valid = 1; a_bank = bank;
            do @(posedge clk); while (!a_ready);
            for (int c = 0; c < N; c++) exp[c*32 +: 32] = golden(c, a, bank);
            exp_q.push_back(exp);
            rows_sent++;
            #DLY; a_valid = 0;
        end
    endtask

    // C sink + scoreboard
    initial begin
        forever begin
            @(posedge clk);
            if (c_valid && c_ready) begin
                if (exp_q.size() == 0) begin
                    errors++; $display("ERROR %0t unexpected output row", $time);
                end else begin
                    logic [N*32-1:0] e;
                    e = exp_q.pop_front();
                    if (c_data !== e) begin
                        errors++;
                        if (errors < 10)
                            for (int c = 0; c < N; c++)
                                if (c_data[c*32 +: 32] !== e[c*32 +: 32])
                                    $display("ERROR %0t row %0d col %0d: got %0d (0x%08h) exp %0d (0x%08h)", $time,
                                             rows_got, c, $signed(c_data[c*32 +: 32]), c_data[c*32 +: 32],
                                             $signed(e[c*32 +: 32]), e[c*32 +: 32]);
                    end
                end
                rows_got++;
            end
            #DLY; c_ready = ($urandom_range(0, 99) < rdy_pct);
        end
    end

    // latency measurement (first row, no stall)
    realtime t_acc0 = -1, t_out0 = -1;
    always @(posedge clk) begin
        if (t_acc0 < 0 && a_valid && a_ready) t_acc0 = $realtime;
        if (t_out0 < 0 && c_valid)            t_out0 = $realtime;
    end

    //-------------------------------------------------------------------------
    // main
    //-------------------------------------------------------------------------
    initial begin
        logic [31:0] d;
        if (!$value$plusargs("SEED=%d", seed))   seed = 1;
        if (!$value$plusargs("TILES=%d", tiles)) tiles = 12;
        if (!$value$plusargs("RDY=%d", rdy_pct)) rdy_pct = 70;
        void'($urandom(seed));
        $display("tb_sa_smoke: MAC_ARCH=%0d seed=%0d tiles=%0d c_ready=%0d%% clk=%0.2fns pclk=%0.2fns",
                 `MAC_ARCH, seed, tiles, rdy_pct, TCLK, TPCLK);

        #(TCLK * 3.3); rst_n = 1; PRESETn = 1;

        apb_rd(12'h000, d);
        if (d !== 32'h5A08_0200) begin errors++; $display("ERROR ID = 0x%08h", d); end
        apb_rd(12'h7F0, d, 1);                 // unmapped -> PSLVERR
        apb_wr(12'h000, 32'h1, 1);             // RO       -> PSLVERR
        apb_wr(12'h060, 32'h1);                // PERF clear (wait states)

        set_config(1, 0);                      // BYPASS first: checks the raw GEMM
        apb_wr(12'h004, 32'h1);                // enable

        load_w(0);
        for (int t = 0; t < tiles; t++) begin
            if (t == tiles/3)   begin wait_idle(); set_config(0, 0); end
            if (t == 2*tiles/3) begin wait_idle(); set_config(0, 1); end
            fork
                send_tile(t % 2, $urandom_range(1, 24));
                if (t + 1 < tiles) load_w((t + 1) % 2);
            join
        end
        wait_idle();

        apb_wr(12'h060, 32'h2);                // snapshot
        apb_rd(12'h06C, d);
        if (d != rows_sent)  begin errors++; $display("ERROR ROWS_A %0d != %0d", d, rows_sent); end
        apb_rd(12'h070, d);
        if (d != rows_got)   begin errors++; $display("ERROR ROWS_C %0d != %0d", d, rows_got); end
        apb_rd(12'h074, d);
        if (d != wrows_sent) begin errors++; $display("ERROR ROWS_W %0d != %0d", d, wrows_sent); end
        apb_rd(12'h068, d);
        $display("perf: CYC_STALL=%0d", d);
        apb_rd(12'h008, d);
        if (d[9:8] != 0)     begin errors++; $display("ERROR STATUS err bits = %b", d[9:8]); end

        $display("latency (first row, port to port) = %0.0f cycles", (t_out0 - t_acc0) / TCLK);
        $display("rows sent %0d, received %0d, weight rows %0d", rows_sent, rows_got, wrows_sent);
        if (errors == 0 && rows_got == rows_sent) $display("*** TEST PASSED ***");
        else                                      $display("*** TEST FAILED *** errors=%0d", errors);
        $finish;
    end

    initial begin
        #(TCLK * 200000);
        $display("*** TEST FAILED *** timeout"); $finish;
    end

endmodule

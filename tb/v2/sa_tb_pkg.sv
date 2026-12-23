//=============================================================================
// File    : sa_tb_pkg.sv
// Project : sa_int8_45nm v2
// Type    : Testbench package: configuration class, golden model, coverage
//           sample record (docs/VPLAN_v2.md section 1)
//
// Light SystemVerilog classes, no UVM (decision 2026-12-23).
//=============================================================================
`timescale 1ns/1ps

package sa_tb_pkg;

    localparam int N = 8;

    //-------------------------------------------------------------------------
    // address map (docs/SPEC_v2.md section 7)
    //-------------------------------------------------------------------------
    localparam logic [11:0] A_ID      = 12'h000;
    localparam logic [11:0] A_CTRL    = 12'h004;
    localparam logic [11:0] A_STATUS  = 12'h008;
    localparam logic [11:0] A_IRQEN   = 12'h00C;
    localparam logic [11:0] A_COMMIT  = 12'h010;
    localparam logic [11:0] A_ZP      = 12'h014;
    localparam logic [11:0] A_MODE    = 12'h018;
    localparam logic [11:0] A_BIAS0   = 12'h020;
    localparam logic [11:0] A_SCALE0  = 12'h040;
    localparam logic [11:0] A_PCTRL   = 12'h060;
    localparam logic [11:0] A_PERF0   = 12'h064;   // CYC_BUSY CYC_STALL ROWS_A ROWS_C ROWS_W
    localparam logic [31:0] ID_VALUE  = 32'h5A08_0200;

    // register class of an address (functional coverage cg_csr)
    typedef enum int {RC_ID, RC_CTRL, RC_STATUS, RC_IRQEN, RC_COMMIT, RC_ZP, RC_MODE,
                      RC_BIAS, RC_SCALE, RC_PCTRL, RC_PERF, RC_UNMAPPED} reg_class_e;

    function automatic reg_class_e addr_class(logic [11:0] a);
        logic [9:0] w = a[11:2];
        if (w == 10'h000) return RC_ID;
        if (w == 10'h001) return RC_CTRL;
        if (w == 10'h002) return RC_STATUS;
        if (w == 10'h003) return RC_IRQEN;
        if (w == 10'h004) return RC_COMMIT;
        if (w == 10'h005) return RC_ZP;
        if (w == 10'h006) return RC_MODE;
        if (w >= 10'h008 && w < 10'h010) return RC_BIAS;
        if (w >= 10'h010 && w < 10'h018) return RC_SCALE;
        if (w == 10'h018) return RC_PCTRL;
        if (w >= 10'h019 && w <= 10'h01D) return RC_PERF;
        return RC_UNMAPPED;
    endfunction

    //-------------------------------------------------------------------------
    // post-processing configuration (one copy = shadow or active)
    //-------------------------------------------------------------------------
    class sa_cfg;
        rand logic signed [31:0] bias  [N];
        rand logic        [15:0] mult  [N];
        rand logic        [4:0]  shift [N];
        rand logic signed [7:0]  zp;
        rand bit                 relu, byp;

        // default distribution: mostly "useful" requant, with corners
        constraint c_bias { foreach (bias[c]) bias[c] dist {
                                (-2147483647 - 1) := 1, 2147483647 := 1, 0 := 1,
                                [-200000 : 200000] :/ 12, [-2147483647 : -200001] :/ 1,
                                [200001 : 2147483646] :/ 1 }; }
        constraint c_mult  { foreach (mult[c])  mult[c] dist {0 := 1, 1 := 1, 16'hFFFF := 1,
                                                              [2 : 16'hFFFE] :/ 12}; }

        function automatic sa_cfg copy();
            sa_cfg n = new();
            n.bias = bias; n.mult = mult; n.shift = shift;
            n.zp = zp; n.relu = relu; n.byp = byp;
            return n;
        endfunction

        function automatic string str();
            return $sformatf("bypass=%0b relu=%0b zp=%0d S0=%0d M0=%0d bias0=%0d",
                             byp, relu, zp, shift[0], mult[0], bias[0]);
        endfunction
    endclass

    //-------------------------------------------------------------------------
    // golden model (docs/SPEC_v2.md section 1), one output column
    //   info[0] = clamped low, info[1] = clamped high, info[2] = sat32 pos,
    //   info[3] = sat32 neg   (functional coverage)
    //-------------------------------------------------------------------------
    typedef logic signed [7:0] row_t [N];
    typedef logic signed [7:0] wmat_t [N][N];     // [r][c]

    function automatic longint acc_col(row_t a, wmat_t w, int c);
        longint acc = 0;
        for (int k = 0; k < N; k++) acc += longint'(a[k]) * longint'(w[k][c]);
        return acc;
    endfunction

    function automatic logic [31:0] golden(longint acc, sa_cfg g, int c, output logic [3:0] info);
        longint s, t, r, rz, lo, y;
        info = '0;
        s = acc + longint'(g.bias[c]);
        if (g.byp) begin
            if (s > 64'sd2147483647)       begin y = 64'sd2147483647;  info[2] = 1; end
            else if (s < -64'sd2147483648) begin y = -64'sd2147483648; info[3] = 1; end
            else                                 y = s;
            if (g.relu && y < 0) y = 0;
            return y[31:0];
        end
        t  = s * longint'({1'b0, g.mult[c]}) + ((g.shift[c] == 0) ? 0 : (64'sd1 <<< (g.shift[c] - 1)));
        r  = t >>> g.shift[c];
        rz = r + longint'(g.zp);
        lo = g.relu ? longint'(g.zp) : -128;
        if (rz < lo)       begin y = lo;  info[0] = 1; end
        else if (rz > 127) begin y = 127; info[1] = 1; end
        else                     y = rz;
        return {{24{y[7]}}, y[7:0]};
    endfunction

    //-------------------------------------------------------------------------
    // expected output row (scoreboard entry)
    //-------------------------------------------------------------------------
    typedef struct {
        logic [N*32-1:0] d;
        bit              chk;      // 0: row used a bank that was not loaded (err case)
        int              tile_pos; // 0 first, 1 middle, 2 last row of its tile
    } exp_row_t;

endpackage

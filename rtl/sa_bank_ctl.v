//=============================================================================
// File    : sa_bank_ctl.v
// Project : sa_int8_45nm v2
// Type    : Weight-bank bookkeeping and hardware interlock (spec Q3)
//
// * inflight[b] : rows of A tagged with bank b that are inside the array.
//                 +1 when such a row is accepted, -1 when it leaves
//                 PE(N-1,N-1) (exit_v, counted on an en cycle).
// * busy[b]     : inflight[b] != 0  -> sa_core drops w_ready for bank b,
//                 so a bank can never be overwritten while in use.
// * loaded[b]   : bank b holds N complete rows of W. Cleared when a new load
//                 of bank b starts, set after its N-th row.
// Sticky errors (cleared by err_clr from the CSR):
//   [0] err_not_loaded : a row of A used a bank that is not (or no longer)
//                        fully loaded
//   [1] err_partial    : w_bank changed before N rows of a load were sent
//=============================================================================
`timescale 1ns/1ps
`default_nettype none

module sa_bank_ctl #(
    parameter integer N  = 8,
    parameter integer CW = 5          // inflight counter width: at most 16 rows between
                                      // acceptance and the exit of PE(N-1,N-1) (SVA BK_MAX)
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         en,
    input  wire         a_fire,
    input  wire         a_bank,
    input  wire         w_fire,
    input  wire         w_bank,
    input  wire         exit_v,
    input  wire         exit_bank,
    input  wire [1:0]   err_clr,
    output wire [1:0]   busy,
    output reg  [1:0]   err
);

    localparam integer RW = (N <= 2) ? 1 : $clog2(N);
    localparam [RW-1:0] LAST_ROW = N - 1;

    reg [CW-1:0] inflight0, inflight1;
    reg [1:0]    loaded;
    reg [RW-1:0] row_cnt;       // rows already loaded in the current load
    reg          ld_bank;       // bank of the current load
    reg          ld_active;     // a load is in progress (row_cnt != 0)

    wire exit_fire = en && exit_v;

    wire inc0 = a_fire && !a_bank,     inc1 = a_fire &&  a_bank;
    wire dec0 = exit_fire && !exit_bank, dec1 = exit_fire && exit_bank;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            inflight0 <= {CW{1'b0}};
            inflight1 <= {CW{1'b0}};
        end else begin
            case ({inc0, dec0})
                2'b10:   inflight0 <= inflight0 + 1'b1;
                2'b01:   inflight0 <= inflight0 - 1'b1;
                default: inflight0 <= inflight0;
            endcase
            case ({inc1, dec1})
                2'b10:   inflight1 <= inflight1 + 1'b1;
                2'b01:   inflight1 <= inflight1 - 1'b1;
                default: inflight1 <= inflight1;
            endcase
        end
    end

    assign busy = {(inflight1 != 0), (inflight0 != 0)};

    //-------------------------------------------------------------------------
    // load tracking
    //-------------------------------------------------------------------------
    wire new_load   = w_fire && (!ld_active || (w_bank != ld_bank));
    wire last_row   = w_fire && (new_load ? (N == 1) : (row_cnt == LAST_ROW));
    wire partial    = w_fire && ld_active && (w_bank != ld_bank);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            row_cnt   <= {RW{1'b0}};
            ld_bank   <= 1'b0;
            ld_active <= 1'b0;
            loaded    <= 2'b00;
        end else if (w_fire) begin
            ld_bank <= w_bank;
            if (last_row) begin
                row_cnt         <= {RW{1'b0}};
                ld_active       <= 1'b0;
                loaded[w_bank]  <= 1'b1;
            end else begin
                row_cnt         <= new_load ? {{(RW-1){1'b0}}, 1'b1} : row_cnt + 1'b1;
                ld_active       <= 1'b1;
                loaded[w_bank]  <= 1'b0;
            end
        end
    end

    // a row of A for bank b is wrong if b is not loaded or is being reloaded.
    // A load in progress has already cleared loaded[ld_bank] (first row), so
    // "ld_active && ld_bank == a_bank" is covered by !loaded[a_bank] (SVA BK_LD).
    wire a_bad = a_fire && (!loaded[a_bank] || (w_fire && (w_bank == a_bank)));

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            err <= 2'b00;
        end else begin
            err[0] <= (err[0] & ~err_clr[0]) | a_bad;
            err[1] <= (err[1] & ~err_clr[1]) | partial;
        end
    end

endmodule

`default_nettype wire

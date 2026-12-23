//=============================================================================
// File    : sa_outbuf.v
// Project : sa_int8_45nm v2
// Type    : 2-entry output buffer (output register + skid register)
//
// c_data / c_valid come straight from flops (clean output timing).
// The core stall enable is registered (en_q in sa_core), so after c_ready
// drops at most ONE more row can arrive; the skid register catches it.
// sa_core sets   en_q <= (cnt_next <= 1)   which guarantees:
//   * never more than 2 rows here (no loss),
//   * 1 row per cycle when c_ready stays high (cnt stays at 1),
//   * no push while the skid register is full (sk_v = 1 means the
//     occupancy was 2, so en_q = 0 in this cycle). The logic below relies on
//     it (no "skid full + push" case, S3 coverage L-19); SVA OB_SK checks it.
// This block is not stalled by en: it keeps draining while the core waits.
//=============================================================================
`timescale 1ns/1ps
`default_nettype none

module sa_outbuf #(
    parameter integer W = 256
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         in_v,       // push (only when the core advanced)
    input  wire [W-1:0] in_d,
    output reg          c_valid,
    output reg  [W-1:0] c_data,
    input  wire         c_ready,
    output wire [1:0]   cnt_next,   // occupancy after this cycle
    output wire         pop         // a row left this cycle
);

    reg         sk_v;
    reg [W-1:0] sk_d;

    assign pop = c_valid && c_ready;

    wire out_free = !c_valid || pop;     // output register can take a new row

    wire ov_next = out_free ? (sk_v || in_v) : 1'b1;
    wire sk_next = !out_free && (sk_v || in_v);

    assign cnt_next = {1'b0, ov_next} + {1'b0, sk_next};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            c_valid <= 1'b0;
            sk_v    <= 1'b0;
        end else begin
            c_valid <= ov_next;
            sk_v    <= sk_next;
        end
    end

    // data registers: no reset
    always @(posedge clk) begin
        if (out_free) begin
            if (sk_v)      c_data <= sk_d;
            else if (in_v) c_data <= in_d;
        end else if (in_v) begin
            sk_d <= in_d;
        end
    end

endmodule

`default_nettype wire

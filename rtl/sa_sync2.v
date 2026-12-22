//=============================================================================
// File    : sa_sync2.v
// Project : sa_int8_45nm v2
// Type    : 2-flop synchronizer for level / toggle signals (CDC)
//
// Only for signals that are stable for >= 2 destination cycles (levels,
// toggles of a req/ack handshake). Never use it for a multi-bit bus whose
// bits may change together - buses cross as quasi-static data instead.
// The flops are named sync_ff1 / sync_ff2 so constraints and CDC tools can
// find them (dont_touch, timing check waiver in GLS).
//=============================================================================
`timescale 1ns/1ps
`default_nettype none

module sa_sync2 #(
    parameter integer W       = 1,
    parameter [W-1:0] RST_VAL = {W{1'b0}}
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire [W-1:0] d,        // from the other clock domain
    output wire [W-1:0] q
);

    reg [W-1:0] sync_ff1;
    reg [W-1:0] sync_ff2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sync_ff1 <= RST_VAL;
            sync_ff2 <= RST_VAL;
        end else begin
            sync_ff1 <= d;
            sync_ff2 <= sync_ff1;
        end
    end

    assign q = sync_ff2;

endmodule

`default_nettype wire

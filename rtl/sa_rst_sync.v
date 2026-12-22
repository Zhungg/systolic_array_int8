//=============================================================================
// File    : sa_rst_sync.v
// Project : sa_int8_45nm v2
// Type    : Reset synchronizer - asynchronous assert, synchronous deassert
//
// rst_out_n goes low immediately with rst_in_n (no clock needed) and goes
// high two clock edges after rst_in_n is released, so every flop of the
// domain leaves reset in the same cycle (no recovery/removal race).
// test_mode = 1 bypasses the synchronizer: ATPG controls reset from the pin.
//=============================================================================
`timescale 1ns/1ps
`default_nettype none

module sa_rst_sync (
    input  wire clk,
    input  wire rst_in_n,     // raw asynchronous reset (active low)
    input  wire test_mode,
    output wire rst_out_n     // reset for this clock domain
);

    reg rst_ff1;
    reg rst_ff2;

    always @(posedge clk or negedge rst_in_n) begin
        if (!rst_in_n) begin
            rst_ff1 <= 1'b0;
            rst_ff2 <= 1'b0;
        end else begin
            rst_ff1 <= 1'b1;
            rst_ff2 <= rst_ff1;
        end
    end

    assign rst_out_n = test_mode ? rst_in_n : rst_ff2;

endmodule

`default_nettype wire

/*
 * A clock gate: 'gated_clk' is 'clk' with the pulses left out while 'enable' is low.
 *
 * The enable is looked at only while the clock is low, so a pulse is either passed whole or
 * left out whole: never cut short.
 *
 * On the chip this is the library's own clock-gating cell (define FP_IHP_CELLS), which the
 * clock-tree and timing tools know how to treat.  On a Xilinx FPGA (FP_XILINX) it is the
 * clock buffer with an enable, which does the same on the FPGA's clock network.  Everywhere
 * else (simulation, the VGA Playground) it is the same behavior from a flop on the falling
 * edge and an AND.
 */
`default_nettype none

module fp_clock_gate (
    input  wire clk,
    input  wire enable,                     // pass the next pulse
    output wire gated_clk
);

`ifdef FP_IHP_CELLS

    sg13cmos5l_lgcp_1 gate (
        .CLK  ( clk       ),
        .GATE ( enable    ),
        .GCLK ( gated_clk )
    );

`elsif FP_XILINX

    BUFGCE gate (
        .I  ( clk       ),
        .CE ( enable    ),
        .O  ( gated_clk )
    );

`else

    reg enable_held = 1'b1;

    always @(negedge clk)
        enable_held <= enable;

    assign gated_clk = clk & enable_held;

`endif

endmodule

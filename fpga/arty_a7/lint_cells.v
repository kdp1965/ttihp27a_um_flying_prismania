// Empty stand-ins for the two Xilinx cells prismania_arty_clk.v uses, for the Verilator lint only.
/* verilator lint_off UNDRIVEN */
module MMCME2_BASE #(
    parameter BANDWIDTH = "OPTIMIZED", parameter real CLKIN1_PERIOD = 0.0, parameter DIVCLK_DIVIDE = 1,
    parameter real CLKFBOUT_MULT_F = 5.0, parameter real CLKFBOUT_PHASE = 0.0, parameter real CLKOUT0_DIVIDE_F = 1.0,
    parameter real CLKOUT0_DUTY_CYCLE = 0.5, parameter real CLKOUT0_PHASE = 0.0, parameter real REF_JITTER1 = 0.0,
    parameter STARTUP_WAIT = "FALSE"
) (
    input wire CLKIN1, input wire CLKFBIN, input wire RST, input wire PWRDWN,
    output wire CLKFBOUT, output wire CLKFBOUTB, output wire CLKOUT0, output wire CLKOUT0B, output wire CLKOUT1,
    output wire CLKOUT1B, output wire CLKOUT2, output wire CLKOUT2B, output wire CLKOUT3, output wire CLKOUT3B,
    output wire CLKOUT4, output wire CLKOUT5, output wire CLKOUT6, output wire LOCKED
);
endmodule
module BUFG (input wire I, output wire O);
    assign O = I;
endmodule
module BUFGCE (input wire I, input wire CE, output wire O);
    assign O = I & CE;
endmodule

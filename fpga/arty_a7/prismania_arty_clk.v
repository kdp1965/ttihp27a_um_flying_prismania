/*
 * The Arty's 100 MHz oscillator to the chip's fast clock, twice the pixel clock, through an MMCM:
 *
 *   100 MHz x 9 = 900 MHz in the MMCM's oscillator,  900 MHz / 17.875 = 50.3497 MHz
 *
 * Half of that is 25.1748 MHz: 640 x 480 at 59.94 Hz to within 7 parts in a million.
 */
`default_nettype none

module prismania_arty_clk (
    input  wire clk_100mhz,
    output wire clk_fast,
    output wire locked
);
    wire feedback;
    wire clk_mmcm;

    MMCME2_BASE #(
        .BANDWIDTH          ("OPTIMIZED"),
        .CLKIN1_PERIOD      (10.0),
        .DIVCLK_DIVIDE      (1),
        .CLKFBOUT_MULT_F    (9.0),
        .CLKFBOUT_PHASE     (0.0),
        .CLKOUT0_DIVIDE_F   (17.875),
        .CLKOUT0_DUTY_CYCLE (0.5),
        .CLKOUT0_PHASE      (0.0),
        .REF_JITTER1        (0.01),
        .STARTUP_WAIT       ("FALSE")
    ) mmcm (
        .CLKIN1    (clk_100mhz),
        .CLKFBIN   (feedback),
        .CLKFBOUT  (feedback),
        .CLKFBOUTB (),
        .CLKOUT0   (clk_mmcm),
        .CLKOUT0B  (),
        .CLKOUT1   (),
        .CLKOUT1B  (),
        .CLKOUT2   (),
        .CLKOUT2B  (),
        .CLKOUT3   (),
        .CLKOUT3B  (),
        .CLKOUT4   (),
        .CLKOUT5   (),
        .CLKOUT6   (),
        .LOCKED    (locked),
        .RST       (1'b0),
        .PWRDWN    (1'b0)
    );

    BUFG buffer (.I(clk_mmcm), .O(clk_fast));

endmodule

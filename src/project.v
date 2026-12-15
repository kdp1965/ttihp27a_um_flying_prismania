/*
 * Flying Prisms (fancy): the Tiny Tapeout wrapper.
 *
 * A VGA screen saver: a flock of winged prisms flies across a night sky in three depths.  Now
 * and then a ray of light strikes one and is split into a spray of spectrum, and one time in
 * eight the hit is a starburst toward the viewer.  Shooting stars cross behind it all.
 *
 *   ui_in[0]   freeze: hold the animation still (the picture stays on screen)
 *   ui_in[1]   starburst: make the next hit a flash toward the viewer (hold it for every hit)
 *
 *   uo_out     the Tiny VGA Pmod:  [0] R1  [1] G1  [2] B1  [3] vsync  [4] R0  [5] G0  [6] B0  [7] hsync
 *
 * 640 x 480 at 60 Hz from a 25.175 MHz clock.  The bidirectional pins are not used.
 *
 * This file only connects pins.  The design itself is fp_top.v and what it instantiates.
 */
`default_nettype none

module tt_um_pettit_flying_prisms_fancy (
    input  wire [7:0] ui_in,    // dedicated inputs
    output wire [7:0] uo_out,   // dedicated outputs
    input  wire [7:0] uio_in,   // bidirectional pins: input path
    output wire [7:0] uio_out,  // bidirectional pins: output path
    output wire [7:0] uio_oe,   // bidirectional pins: output enable (1 = output)
    input  wire       ena,      // high while the design is selected
    input  wire       clk,
    input  wire       rst_n     // active low
);
    // ==============================================================================================
    // Reset
    // ==============================================================================================
    //
    // The reset pin has no fixed timing against the clock.  Every flop of the design resets on a
    // clock edge, and if they all looked at the pin itself, some could see it released one clock
    // before others.  So the pin goes through two flops first and everything uses 'reset_n',
    // which changes just after a clock edge like any other signal.

    reg [1:0] reset_sync;
    wire      reset_n = reset_sync[1];

    always @(posedge clk)
        reset_sync <= {reset_sync[0], rst_n};

    // ==============================================================================================
    // The buttons
    // ==============================================================================================
    //
    // A button changes whenever a finger says so, not when the clock does.  A flop that samples
    // it just as it changes can hover between 0 and 1 for a moment.  So each button goes through
    // two flops in a row before anything looks at it: the first may hover, and has a whole clock
    // to settle before the second takes its value.

    reg [1:0] freeze_sync;
    reg [1:0] starburst_sync;

    always @(posedge clk) begin
        if (!reset_n) begin
            freeze_sync    <= 2'b00;
            starburst_sync <= 2'b00;
        end else begin
            freeze_sync    <= {freeze_sync[0],    ui_in[0]};
            starburst_sync <= {starburst_sync[0], ui_in[1]};
        end
    end

    // ==============================================================================================
    // The design
    // ==============================================================================================

    wire       hsync;                       // active low
    wire       vsync;                       // active low
    wire [5:0] rgb;                         // {red[1:0], green[1:0], blue[1:0]}

    fp_top top (
        .clk           (clk),
        .rst_n         (reset_n),
        .freeze        (freeze_sync[1]),
        .burst_request (starburst_sync[1]),
        .hsync         (hsync),
        .vsync         (vsync),
        .rgb           (rgb)
    );

    // ==============================================================================================
    // The pins
    // ==============================================================================================
    //
    // The Tiny VGA Pmod has two bits per color.  Its high bits are on pins 0..2 and its low bits
    // on pins 4..6, with a sync signal after each group:
    //
    //   uo_out[7]  hsync      uo_out[3]  vsync
    //   uo_out[6]  blue[0]    uo_out[2]  blue[1]
    //   uo_out[5]  green[0]   uo_out[1]  green[1]
    //   uo_out[4]  red[0]     uo_out[0]  red[1]

    assign uo_out  = {hsync, rgb[0], rgb[2], rgb[4], vsync, rgb[1], rgb[3], rgb[5]};

    // The bidirectional pins are left as inputs, and what they would drive is 0.
    assign uio_out = 8'd0;
    assign uio_oe  = 8'd0;

    // Inputs this design does not use, gathered so the tools do not warn about them.
    wire _unused = &{ena, uio_in, ui_in[7:2], 1'b0};

endmodule

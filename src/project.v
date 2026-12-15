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
    // The two clocks
    // ==============================================================================================
    //
    // The picture needs one clock per pixel: 25.175 MHz.  The flash delivers a nibble for every
    // two clocks of whatever clocks its controller (the SPI clock is a flop that toggles), so to
    // get a nibble per pixel the chip can be run twice as fast, at 50.35 MHz, with ui_in[7] high.
    // A clock gate then passes every other pulse to the picture's logic, which never knows the
    // difference:
    //
    //   ui_in[7] low    clk is 25.175 MHz; the gate is always open; pixel_clk is clk
    //   ui_in[7] high   clk is 50.35 MHz;  the gate opens on alternate clocks; pixel_clk is half of it
    //
    // 'phase' says which of the two fast clocks this is.  The gate looks at its enable while
    // the clock is low, so the pulse after a clock that left 'phase' high is the one that passes.
    //
    // Reset.  The reset pin has no fixed timing against the clock, so it goes through two flops
    // first, and everything uses 'reset_n'.  The picture's flops reset on a clock edge (their
    // reset is synchronous), so while the chip is in reset the gate is held open for them.  When
    // 'reset_n' rises, 'phase' is 0: the next fast clock is not passed, the one after it is, and
    // by then 'reset_n' has been steady for two clocks.

    wire      double_rate = ui_in[7];       // a strap: set before reset, then left alone
    reg [1:0] reset_sync;
    wire      reset_n     = reset_sync[1];
    reg       phase;
    wire      pixel_clk;

    always @(posedge clk) begin
        reset_sync <= {reset_sync[0], rst_n};
        if (!reset_n)
            phase <= 1'b0;
        else
            phase <= !phase;
    end

    fp_clock_gate pixel_gate (
        .clk       (clk),
        .enable    (!double_rate || phase || !reset_n),
        .gated_clk (pixel_clk)
    );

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

    always @(posedge pixel_clk) begin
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
        .clk           (pixel_clk),
        .rst_n         (reset_n),
        .freeze        (freeze_sync[1]),
        .burst_request (starburst_sync[1]),
        .hsync         (hsync),
        .vsync         (vsync),
        .rgb           (rgb),
        .raster_x      (raster_x),
        .raster_y      (raster_y)
    );

    // ==============================================================================================
    // The player's memory (a fit trial: see fp_player_ram.v)
    // ==============================================================================================
    //
    //   ui_in[6]   load: take nibbles from the flash data pins into the memory
    //   ui_in[5]   show: draw the memory in place of the picture
    //
    // The flash's four data lines on the Tiny Tapeout QSPI Pmod are uio[1], [2], [4] and [5].

    wire [9:0] raster_x;
    wire [9:0] raster_y;
    wire       texel_valid;
    wire [3:0] texel;

    fp_player_ram player_ram (
        .clk         (pixel_clk),
        .rst_n       (reset_n),
        .load        (ui_in[6]),
        .nibble_in   ({uio_in[5], uio_in[4], uio_in[2], uio_in[1]}),
        .show        (ui_in[5]),
        .raster_x    (raster_x),
        .raster_y    (raster_y),
        .texel_valid (texel_valid),
        .texel       (texel)
    );

    // A texel as a color: its top two bits as red, its middle two as green, its low two as blue.
    wire [5:0] shown = texel_valid ? {texel[3:2], texel[2:1], texel[1:0]} : rgb;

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

    assign uo_out  = {hsync, shown[0], shown[2], shown[4], vsync, shown[1], shown[3], shown[5]};

    // The bidirectional pins are left as inputs, and what they would drive is 0.
    assign uio_out = 8'd0;
    assign uio_oe  = 8'd0;

    // Inputs this design does not use, gathered so the tools do not warn about them.
    wire _unused = &{ena, uio_in[7:6], uio_in[3], uio_in[0], ui_in[4:2], 1'b0};

endmodule

/*
 * Flying Prismania: the Tiny Tapeout wrapper.
 *
 * A VGA screen saver: a flock of winged prisms flies across a night sky in three depths.  Now
 * and then a ray of light strikes one and is split into a spray of spectrum, and one time in
 * eight the hit is a starburst toward the viewer.  Shooting stars cross behind it all.
 *
 * For the full VGA demo, see: https://kdp1965.github.io/prismania_websim/
 *
 *   ui_in[0]     freeze: hold the animation still (the picture stays on screen)
 *   ui_in[1]     starburst: make the next hit a flash toward the viewer (hold it for every hit)
 *   ui_in[4:2]   program, read at reset: 0 is the show above; 1..7 are read from the flash of a QSPI Pmod
 *   ui_in[5]     cycle, read at reset: play each program for 1,024 frames (17 seconds), then the next
 *   ui_in[7:6]   galaxy, read at reset: which of program 7's four galaxies
 *
 *   clk          50.35 MHz, twice the pixel rate, whatever is played: the picture's logic gets
 *                every other pulse of it
 *   uo_out       the Tiny VGA Pmod:  [0] R1  [1] G1  [2] B1  [3] vsync  [4] R0  [5] G0  [6] B0  [7] hsync
 *   uio          the Tiny Tapeout QSPI Pmod
 *
 * 640 x 480 at 60 Hz.  With no Pmod, or no flash image of ours in it, the show above plays.
 *
 * This file only connects pins.  The design itself is fp_top.v and what it instantiates.
 */
`default_nettype none

module tt_um_flying_prismania #(
    // Where in the flash the player's image begins: 0 on the chip.  (An FPGA build can share a
    // flash with something else by putting the image in its upper half, at 800000h.)
    parameter [23:0] FLASH_BASE = 24'h000000,
    // How long a program plays when the chip cycles through them (ui_in[5]): 2 ** CYCLE_BITS frames.
    // 10 is 1,024 frames, 17 seconds: half the time the flock's motion takes to repeat.  (A bench
    // can set it lower to see a change of program without waiting for it.)
    parameter        CYCLE_BITS = 10
) (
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
    // get a nibble per pixel the chip is run twice as fast, at 50.35 MHz.  A clock gate then
    // passes every other pulse to the picture's logic, which never knows the difference.
    //
    // That is so whatever the chip plays.  Program 0 never touches the flash and could do with
    // the pixel clock alone, but it runs from the same clock as the rest: one clock serves the
    // chip, and nothing has to say which one it has been given.
    //
    // 'phase' says which of the two fast clocks this is.  The gate looks at its enable while
    // the clock is low, so the pulse after a clock that left 'phase' high is the one that passes.
    //
    // Reset.  The reset pin has no fixed timing against the clock, so it goes through two flops
    // first, and everything uses 'reset_n'.  The picture's flops reset on a clock edge (their
    // reset is synchronous), so while the chip is in reset the gate is held open for them.  When
    // 'reset_n' rises, 'phase' is 0: the next fast clock is not passed, the one after it is, and
    // by then 'reset_n' has been steady for two clocks.

    //
    // Restart.  When the chip cycles through its programs (below), a change of program is a reset
    // the chip gives itself: 'reset_n' also goes low for a few clocks at a 'restart_due'.  The
    // program that follows then starts exactly as it does from the reset pin, which is the one
    // way of starting a program that all the checks know.  Only the registers that say which
    // program it is are spared: they are reset by the pin alone ('pin_reset_n').

    localparam [2:0] RESTART_CLOCKS = 3'd5;     // fast clocks 'reset_n' is low in a restart (see "Cycling")

    reg [1:0] reset_sync;
    wire      pin_reset_n = reset_sync[1];              // the reset pin, in step with the clock
    reg [2:0] restart_left;                             // fast clocks of a restart still to come
    wire      reset_n     = pin_reset_n && restart_left == 3'd0;
    reg       restart_due;                              // the picture's side asks for a restart (one pixel long)
    reg       phase;
    wire      pixel_clk;

    always @(posedge clk) begin
        reset_sync <= {reset_sync[0], rst_n};

        if (!reset_n)
            phase <= 1'b0;
        else
            phase <= !phase;

        // The request comes from the picture's clock, so it is looked at on the edge the
        // picture does not get, half a pixel after it changed.
        if (!pin_reset_n)
            restart_left <= 3'd0;
        else if (restart_left != 3'd0)
            restart_left <= restart_left - 3'd1;
        else if (restart_due && !phase)
            restart_left <= RESTART_CLOCKS;
    end

    fp_clock_gate pixel_gate (
        .clk       (clk),
        .enable    (phase || !reset_n),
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
    wire      burst_request;                // the starburst button, where it is one (see "The starburst button")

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

    wire        hsync;                      // active low
    wire        vsync;                      // active low
    wire [5:0]  rgb;                        // {red[1:0], green[1:0], blue[1:0]}
    wire [9:0]  raster_x;                   // the raster position, three clocks ahead of the pins
    wire [9:0]  raster_y;
    wire        backdrop_on;                // the player's picture replaces sky and stars
    wire [17:0] backdrop;
    wire        backdrop_open;              // a galaxy: the sky shows where the backdrop is faint
    wire        tilt;                       // the player's script tilts the view
    wire        planes_off;                 // the player's script leaves the prisms out
    wire        light_off;                  // ... or the events' light
    wire        script_on;                  // the player's script directs the sequencer
    wire [15:0] script_random;
    wire        script_center_on;
    wire [9:0]  script_center_x;
    wire [8:0]  script_center_y;
    wire        star_half;                  // the player's script: shooting stars at half speed
    wire        sprites_on;                 // the player flies sprites in place of the prisms (see fp_frame.v)
    wire [3:0]  near_sprite_texel;
    wire [3:0]  middle_sprite_texel;
    wire        near_sprite_there;
    wire [8:0]  near_sprite_word;
    wire [2:0]  near_sprite_place;
    wire        middle_sprite_there;
    wire [8:0]  middle_sprite_word;
    wire [2:0]  middle_sprite_place;
    wire [14:0] frame_number;
    wire [11:0] polar_theta;                // the light engine's angle and log-distance, for the tunnel
    wire [10:0] polar_log;

    fp_top top (
        .clk                 ( pixel_clk           ),
        .rst_n               ( reset_n             ),
        .freeze              ( freeze_sync[1]      ),
        .burst_request       ( burst_request       ),
        .hsync               ( hsync               ),
        .vsync               ( vsync               ),
        .rgb                 ( rgb                 ),
        .raster_x            ( raster_x            ),
        .raster_y            ( raster_y            ),
        .backdrop_on         ( backdrop_on         ),
        .backdrop            ( backdrop            ),
        .backdrop_open       ( backdrop_open       ),
        .tilt                ( tilt                ),
        .planes_off          ( planes_off          ),
        .light_off           ( light_off           ),
        .script_on           ( script_on           ),
        .script_random       ( script_random       ),
        .script_center_on    ( script_center_on    ),
        .script_center_x     ( script_center_x     ),
        .script_center_y     ( script_center_y     ),
        .star_half           ( star_half           ),
        .sprites_on          ( sprites_on          ),
        .near_sprite_texel   ( near_sprite_texel   ),
        .middle_sprite_texel ( middle_sprite_texel ),
        .near_sprite_there   ( near_sprite_there   ),
        .near_sprite_word    ( near_sprite_word    ),
        .near_sprite_place   ( near_sprite_place   ),
        .middle_sprite_there ( middle_sprite_there ),
        .middle_sprite_word  ( middle_sprite_word  ),
        .middle_sprite_place ( middle_sprite_place ),
        .frame_number        ( frame_number        ),
        .polar_theta         ( polar_theta         ),
        .polar_log           ( polar_log           )
    );

    // ==============================================================================================
    // The player: programs from the flash
    // ==============================================================================================
    //
    //   ui_in[4:2]   which program: 0 is the chip's own show, 1..7 come from the flash
    //
    // The flash reader runs on the fast clock.  After every reset it looks for a flash image of
    // ours, whatever the program: program 0 asks nothing more of it, and without an image the
    // other programs play program 0's show.

    wire        flash_present;
    wire        flash_valid;
    wire [3:0]  flash_nibble;
    wire        flash_start;
    wire [23:0] flash_address;
    wire        flash_take;
    wire        flash_cs_n;
    wire        flash_sck;
    wire [3:0]  flash_out;                  // SD3..SD0
    wire [3:0]  flash_oe;

    fp_flash #(.FLASH_BASE(FLASH_BASE)) flash (
        .clk     ( clk                                          ),
        .reset_n ( reset_n                                      ),
        .phase   ( phase                                        ),
        .start   ( flash_start                                  ),
        .address ( flash_address                                ),
        .take    ( flash_take                                   ),
        .present ( flash_present                                ),
        .valid   ( flash_valid                                  ),
        .nibble  ( flash_nibble                                 ),
        .cs_n    ( flash_cs_n                                   ),
        .sck     ( flash_sck                                    ),
        .sd_out  ( flash_out                                    ),
        .sd_oe   ( flash_oe                                     ),
        .sd_in   ( {uio_in[5], uio_in[4], uio_in[2], uio_in[1]} )
    );

    // The program is taken from its pins while the chip is in reset and held from there.  A
    // program is something the chip starts at reset (its memory is loaded from the flash then),
    // so a pin that moved later could only spoil the one that is running; and the held copy
    // keeps the pins' own delay out of the picture's logic, which the choice of program reaches
    // all the way to the output register.
    //
    // Cycling.  With ui_in[5] high at reset the chip plays each program for 2 ** CYCLE_BITS
    // frames and then the next, 7 followed by 0, starting with the one on the pins.  A change is
    // a restart (see "Restart" above): the program number counts up and the chip resets itself.
    //
    // It is done where a monitor cannot see it.  Reset parks the scan at pixel 640 of line 524,
    // the last line of a frame, which is blank (fp_video.v).  So the restart is asked for while
    // the scan is on that very line, at pixel 636 of the cycle's last frame, and 'reset_n' is low
    // for just so many clocks that the scan leaves its parking place at the moment it would
    // have left pixel 640 anyway: the sync pulses come when they always do.  In fast clocks,
    // counted from the pixel clock edge that sets 'restart_due':
    //
    //   +1        the fast clock's side sees the request (a half edge)
    //   +2 .. +6  RESTART_CLOCKS edges with 'reset_n' low; the first is a pixel clock edge, on
    //             which the program number counts and everything of the picture is reset
    //   +7        'reset_n' is high again and 'phase' 0: no pixel clock, as after any reset
    //   +8        the first pixel clock: the scan goes from 640 to 641
    //
    // and the request was set as the scan went from 636 to 637, four pixels (eight fast clocks)
    // before that.  The bench checks the sync pulses on every clock across a change.
    //
    // Without a flash of ours there is nothing to cycle through, and the chip's own show plays on
    // without a break.  Freeze holds the frame number, and so the change too.
    //
    // The galaxy's number.  Program 7's megabyte holds four galaxies, and two more pins, taken at
    // reset like the program's, say which one plays: the player puts them into its flash
    // addresses.
    //
    // The starburst button.  In program 7 it is not one: a starburst the script did not ask for
    // would put the galaxy's events out of step with its script.
    reg  [2:0]  program_held;
    reg         cycle_held;
    reg  [1:0]  galaxy_held;

    assign burst_request = starburst_sync[1] && program_held != 3'd7;

    wire        cycle_ends = frame_number[CYCLE_BITS-1:0] == {CYCLE_BITS{1'b1}}
                          && raster_y == 10'd524 && raster_x == 10'd636;

    always @(posedge pixel_clk) begin
        if (!pin_reset_n) begin
            program_held <= ui_in[4:2];
            cycle_held   <= ui_in[5];
            galaxy_held  <= ui_in[7:6];
        end else if (restart_due)
            program_held <= program_held + 3'd1;

        if (!reset_n)
            restart_due <= 1'b0;
        else
            restart_due <= cycle_held && flash_present && !freeze_sync[1] && cycle_ends;
    end

    fp_player #(.FLASH_BASE(FLASH_BASE)) player (
        .clk                 ( pixel_clk           ),
        .fast_clk            ( clk                 ),
        .phase               ( phase               ),
        .reset_n             ( reset_n             ),
        .program_select      ( program_held        ),
        .galaxy_select       ( galaxy_held         ),
        .raster_x            ( raster_x            ),
        .raster_y            ( raster_y            ),
        .frame_number        ( frame_number        ),
        .polar_theta         ( polar_theta         ),
        .polar_log           ( polar_log           ),
        .flash_present       ( flash_present       ),
        .flash_valid         ( flash_valid         ),
        .flash_nibble        ( flash_nibble        ),
        .flash_start         ( flash_start         ),
        .flash_address       ( flash_address       ),
        .flash_take          ( flash_take          ),
        .backdrop_on         ( backdrop_on         ),
        .backdrop            ( backdrop            ),
        .backdrop_open       ( backdrop_open       ),
        .tilt                ( tilt                ),
        .planes_off          ( planes_off          ),
        .light_off           ( light_off           ),
        .script_on           ( script_on           ),
        .script_random       ( script_random       ),
        .script_center_on    ( script_center_on    ),
        .script_center_x     ( script_center_x     ),
        .script_center_y     ( script_center_y     ),
        .star_half           ( star_half           ),
        .sprites_on          ( sprites_on          ),
        .near_sprite_texel   ( near_sprite_texel   ),
        .middle_sprite_texel ( middle_sprite_texel ),
        .near_sprite_there   ( near_sprite_there   ),
        .near_sprite_word    ( near_sprite_word    ),
        .near_sprite_place   ( near_sprite_place   ),
        .middle_sprite_there ( middle_sprite_there ),
        .middle_sprite_word  ( middle_sprite_word  ),
        .middle_sprite_place ( middle_sprite_place )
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

    // The Tiny Tapeout QSPI Pmod on the bidirectional pins:
    //
    //   uio[0]  flash chip select     uio[4]  SD2
    //   uio[1]  SD0                   uio[5]  SD3
    //   uio[2]  SD1                   uio[6]  RAM A chip select (not used: held high)
    //   uio[3]  SPI clock             uio[7]  RAM B chip select (not used: held high)
    //
    // The three chip selects and the SPI clock are always outputs, whatever is played (with no
    // Pmod they drive nothing); the four data lines are outputs only while the reader sends.

    assign uio_out = {1'b1, 1'b1, flash_out[3], flash_out[2], flash_sck, flash_out[1], flash_out[0], flash_cs_n};
    assign uio_oe  = {1'b1, 1'b1, flash_oe[3], flash_oe[2], 1'b1, flash_oe[1], flash_oe[0], 1'b1};

    // Inputs this design does not use, gathered so the tools do not warn about them.
    wire _unused = &{ena, uio_in[7:6], uio_in[3], uio_in[0], 1'b0};

endmodule

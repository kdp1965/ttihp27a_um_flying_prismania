/*
 * Flying Prisms, the whole design: video timing, the event sequencer, and the picture.
 *
 *   clk    25.175 MHz (or 25.2 MHz) pixel clock
 *   rst_n  active low, synchronous
 *   freeze, burst_request   the two buttons, already synchronized to clk
 *
 *   hsync, vsync   active low
 *   rgb            {red[1:0], green[1:0], blue[1:0]}, black outside the picture
 *
 * Three parts:
 *
 *   fp_video   counts the raster: which pixel of which line of which frame
 *   fp_core    the sequencer (what is happening this frame) and the picture (the color of
 *              this pixel, given that)
 *   here       the output registers
 *
 * The three outputs are registered together, so they are glitch free and in step with each
 * other.  They leave three pixel clocks after the raster position they belong to: two for
 * the picture's pipeline and one for the output register.  A monitor only sees the sync pulses
 * and the colors relative to each other, so a delay common to all of them changes nothing.
 */
`default_nettype none

module fp_top (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       freeze,               // hold the animation still
    input  wire       burst_request,        // make the next hit a starburst
    output reg        hsync,
    output reg        vsync,
    output reg  [5:0] rgb,
    output wire [9:0] raster_x,             // the raster position, three clocks ahead of the pins
    output wire [9:0] raster_y,
    input  wire        backdrop_on,        // the player's picture replaces sky and stars
    input  wire [17:0] backdrop,           // ... its color, two clocks after the raster position it belongs to
    input  wire        backdrop_open,      // ... and, for a galaxy, that the sky shows where it is faint
    input  wire        tilt,               // the player's script tilts the view (see fp_impact.v)
    input  wire        planes_off,         // the player's script leaves the prisms out
    input  wire        light_off,          // ... or the events' light
    input  wire        script_on,          // the player directs the show (see fp_sequencer.v)
    input  wire [15:0] script_random,
    input  wire        script_center_on,
    input  wire [9:0]  script_center_x,
    input  wire [8:0]  script_center_y,
    input  wire        star_half,          // the player's script: shooting stars at half speed
    input  wire        sprites_on,         // the player flies sprites in place of the prisms (see fp_frame.v)
    input  wire [3:0]  near_sprite_texel,
    input  wire [3:0]  middle_sprite_texel,
    output wire        near_sprite_there,
    output wire [8:0]  near_sprite_word,
    output wire [2:0]  near_sprite_place,
    output wire        middle_sprite_there,
    output wire [8:0]  middle_sprite_word,
    output wire [2:0]  middle_sprite_place,
    output wire [14:0] frame_number,       // which picture: the player's script is read by it
    output wire [11:0] polar_theta,        // the light engine's angle and log-distance, for the player's tunnel
    output wire [10:0] polar_log
);
    // ==============================================================================================
    // The raster
    // ==============================================================================================

    wire [9:0]  pixel_x;                    // 0..799, the picture is 0..639
    wire [9:0]  pixel_y;                    // 0..524, the picture is 0..479
    wire [14:0] frame;                      // which picture, 0..32767
    wire        started;                    // the first picture after reset has begun
    wire        advance;                    // the animation moves on at the end of this frame
    wire        hsync_now;                  // the sync pulses for this raster position
    wire        vsync_now;

    assign raster_x     = pixel_x;
    assign raster_y     = pixel_y;
    assign frame_number = frame;

    fp_video video (
        .clk     ( clk       ),
        .rst_n   ( rst_n     ),
        .freeze  ( freeze    ),
        .pixel_x ( pixel_x   ),
        .pixel_y ( pixel_y   ),
        .frame   ( frame     ),
        .started ( started   ),
        .advance ( advance   ),
        .hsync   ( hsync_now ),
        .vsync   ( vsync_now )
    );

    // ==============================================================================================
    // The picture
    // ==============================================================================================
    //
    // After reset the scan spends 160 pixels in blanking before the first picture begins
    // ('started').  The sequencer stays in reset through that, so that the first picture shows
    // its reset state and its first step comes at the end of that picture.

    wire [5:0] rgb_now;                     // the color of the raster position of two clocks ago

    fp_core core (
        .clk                 ( clk                 ),
        .rst_n               ( rst_n && started    ),
        .advance             ( advance             ),
        .burst_request       ( burst_request       ),
        .pixel_x             ( pixel_x             ),
        .pixel_y             ( pixel_y             ),
        .frame               ( frame               ),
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
        .rgb                 ( rgb_now             ),
        .polar_theta         ( polar_theta         ),
        .polar_log           ( polar_log           )
    );

    // ==============================================================================================
    // The outputs
    // ==============================================================================================
    //
    // The picture takes two clocks to come out of the core, so each sync signal waits in two
    // flops to stay beside the pixel it belongs to.  Then all three go through one more
    // register together:
    //
    //   raster position  ->  2 clocks in the picture's pipeline  ->  rgb
    //   raster position  ->  2 clocks in hsync_wait, vsync_wait  ->  hsync, vsync
    //
    // In reset the pins are what a monitor sees between frames: both syncs high, black.

    reg [1:0] hsync_wait;
    reg [1:0] vsync_wait;

    always @(posedge clk) begin
        if (!rst_n) begin
            hsync_wait <= 2'b11;
            vsync_wait <= 2'b11;
            hsync      <= 1'b1;
            vsync      <= 1'b1;
            rgb        <= 6'd0;
        end else begin
            hsync_wait <= {hsync_wait[0], hsync_now};
            vsync_wait <= {vsync_wait[0], vsync_now};
            hsync      <= hsync_wait[1];
            vsync      <= vsync_wait[1];
            rgb        <= rgb_now;
        end
    end

endmodule

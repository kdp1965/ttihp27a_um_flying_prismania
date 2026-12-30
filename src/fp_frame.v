/*
 * One pixel of the whole picture.
 *
 * Nothing here remembers a picture: there is no frame buffer.  Every block below answers
 * "what is at this pixel, on this frame?" from the raster position and a little per-frame
 * setup, and this module lays the answers over one another, back to front:
 *
 *   sky + stars  ->  three planes of winged prisms, far to near  ->  + light  ->  dither
 *
 * Colors inside the design are 18 bits, {red[5:0], green[5:0], blue[5:0]}.  The pins carry
 * two bits a channel (RGB222), so the last step is an ordered dither from six bits to two.
 *
 * The picture comes out two clocks after its raster position goes in, because the bird planes
 * and the light engine are two pipeline stages each.  pixel_x / pixel_y must scan the full
 * 800 x 525 raster, one pixel per clock, blanking included (the sky relies on that: it shares
 * one table lookup over each cell of its grid and prepares the next line during blanking).
 *
 * The per-frame setup comes from fp_sequencer and is steady while a frame is drawn.
 * Matches render() in model/prismania.py bit for bit.
 */
`default_nettype none

module fp_frame (
    input  wire        clk,
    input  wire [9:0]  pixel_x,             // 0..799, visible below 640
    input  wire [9:0]  pixel_y,             // 0..524, visible below 480
    input  wire        backdrop_on,         // the player supplies what is behind everything, in place of sky and stars
    input  wire [17:0] backdrop,            // ... its color, for the pixel now coming out (two clocks after its position):
                                            // with sprites_on, the number of one of the bodies' colors in the low four bits
    input  wire        backdrop_open,       // ... and, for a galaxy, that the sky shows where this pixel of it is faint
    input  wire        tilt,                // the player's script tilts the view of all that goes by radius and angle
    input  wire        planes_off,          // the player's script leaves the prisms out of the picture
    input  wire        light_off,           // ... or the light of the events (shooting stars still show)
    input  wire        sprites_on,          // the player flies sprites from its memory as the bodies between the wings
    input  wire [3:0]  near_sprite_texel,   // ... the near plane's texel for the pixel that came out a clock ago (0: nothing there)
    input  wire [3:0]  middle_sprite_texel, // ... and the middle plane's, for the same pixel
    input  wire [14:0] frame,               // which picture, 0..32767: the stars use all of it, the planes' scroll down the low 13 bits, the rest the low 11

    // ---- per-frame setup: the light engine (see fp_impact for how each is used)
    input  wire [9:0]  center_x,            // the struck prism
    input  wire [8:0]  center_y,
    input  wire [15:0] seed,                // makes every event's random details different
    input  wire [7:0]  age,                 // frames since the hit (0 before it)
    input  wire [11:0] ray_angle,           // direction the ray arrives from
    input  wire [10:0] ray_head,            // distance of the streak's head from the prism
    input  wire [9:0]  ray_length,
    input  wire [3:0]  ray_level,
    input  wire [11:0] fan_angle,           // direction of the spray
    input  wire        fan_mirror,          // band order flips with the direction
    input  wire [8:0]  fan_half,            // half angle of the wedge
    input  wire [7:0]  fan_inverse,         // 16384 / fan_half
    input  wire [8:0]  fan_log_length,
    input  wire [3:0]  fan_level,
    input  wire [8:0]  glow0_log,           // log radius of each glow
    input  wire [8:0]  glow1_log,
    input  wire [8:0]  white_glow_log,
    input  wire [3:0]  glow0_level,
    input  wire [3:0]  glow1_level,
    input  wire [3:0]  white_glow_level,
    input  wire [9:0]  flare_a,             // reach of the flare's arms, pixels
    input  wire [9:0]  flare_tall,
    input  wire [9:0]  flare_b,
    input  wire [3:0]  flare_level,
    input  wire        spark_on,
    input  wire [10:0] spark_travel,        // distance scale of the sparks this frame
    input  wire [3:0]  burst_level,         // 15 = no starburst
    input  wire [3:0]  burst_white_level,
    input  wire [3:0]  burst_glow_level,
    input  wire [11:0] spoke_turn,
    input  wire [8:0]  spoke_log_grow,
    input  wire [9:0]  flare2_a,
    input  wire [9:0]  flare2_tall,
    input  wire [9:0]  flare2_b,
    input  wire [10:0] ring_log,            // fine log of the innermost ring's radius
    input  wire        particles_on,

    // ---- the prism the sequencer is following, and the moment its center is drawn
    input  wire [4:0]  watch,               // that prism's number
    output wire        watch_here,          // high on the clock its center pixel goes in (not delayed)

    // ---- per-frame setup: the two shooting stars (see fp_shooting_star)
    input  wire [5:0]  star_a_age,
    input  wire [8:0]  star_a_path,
    input  wire [5:0]  star_b_age,
    input  wire [8:0]  star_b_path,
    input  wire        star_half_step,      // half-speed flight: draw the stars half a step further on

    // ---- result
    output wire        near_sprite_there,   // for the player: the near plane has a sprite's texel at the pixel that went in a clock ago,
    output wire [8:0]  near_sprite_word,    // ... in this word of the memory,
    output wire [2:0]  near_sprite_place,   // ... the texel this far into it
    output wire        middle_sprite_there, // and the same for the middle plane
    output wire [8:0]  middle_sprite_word,
    output wire [2:0]  middle_sprite_place,
    output wire [5:0]  rgb,                 // {red[1:0], green[1:0], blue[1:0]}, two clocks after its pixel
    output wire [11:0] polar_theta,         // the light engine's angle and log-distance for the pixel coming out,
    output wire [10:0] polar_log            // which the player's tunnel is drawn from
);
`include "fp_frame_tables.vh"

    // ==========================================================================================
    // The pipeline
    // ==========================================================================================
    //
    // The bird planes and the light engine each take two clocks from raster position to color:
    // they are given the position as it arrives (pixel_x, pixel_y), the "early" position.
    //
    // Everything quick (sky, stars, shooting stars, compositing, dithering) is instead done for
    // the pixel as it comes out of those two, so it is given the raster position of two clocks
    // ago, the "late" position.  Delaying the 20 bits of position takes fewer flops than
    // delaying each quick block's 18 bits of color.  The late position scans the same full
    // raster, only two clocks behind, which is all the sky needs.

    reg  [9:0]  mid_x;                      // the raster position one clock ago
    reg  [9:0]  mid_y;
    reg  [9:0]  late_x;                     // the raster position two clocks ago: the pixel now coming out
    reg  [9:0]  late_y;

    always @(posedge clk) begin
        mid_x  <= pixel_x;
        mid_y  <= pixel_y;
        late_x <= mid_x;
        late_y <= mid_y;
    end

    // ==========================================================================================
    // The watched prism
    // ==========================================================================================
    //
    // The sequencer aims the light at a prism by following it: it names a prism (watch) and
    // each plane flags the pixel at that prism's center.  The planes do so in their first stage,
    // for the pixel going in, so watch_here goes with the early position and is not delayed.
    //
    // A plane's arithmetic takes nine bits of pixel_y and its world wraps, so its picture repeats
    // in the blanking around the visible one.  'entering' keeps a repeat from being mistaken for
    // the prism.

    wire        entering   = pixel_x < 10'd640 && pixel_y < 10'd480;
    wire        far_here;
    wire        middle_here;
    wire        near_here;

    assign watch_here = entering && (far_here || middle_here || near_here);

    // ==========================================================================================
    // Background: the nebula and the star field
    // ==========================================================================================

    wire [17:0] sky_color;
    wire [17:0] star_light;

    fp_sky sky (
        .clk     ( clk       ),
        .pixel_x ( late_x    ),
        .pixel_y ( late_y    ),
        .color   ( sky_color )
    );

    fp_stars stars (
        .pixel_x ( late_x      ),
        .pixel_y ( late_y[8:0] ),
        .frame   ( frame       ),
        .light   ( star_light  )
    );

    // ==========================================================================================
    // The winged prisms: three planes at three depths
    // ==========================================================================================
    //
    // Plane 1 is the farthest: the smallest prisms, moving slowest.  Plane 3 is the nearest.
    // Each plane says, two clocks after the pixel goes in:
    //
    //   opaque   the pixel belongs to one of its prisms (a wing or the pyramid)
    //   paint    that prism's color there
    //   light    white glints to add on top, which may fall outside the opaque part

    wire        far_opaque;
    wire        middle_opaque;
    wire        near_opaque;
    wire [17:0] far_paint;
    wire [17:0] middle_paint;
    wire [17:0] near_paint;
    wire [17:0] far_light;
    wire [17:0] middle_light;
    wire [17:0] near_light;

    // What the middle and the near plane's first stages found out about the pixel, for a player's
    // sprite drawn as the body between the wings (see "Sprites as the bodies" below): whether a
    // bird has the pixel, where the pixel is in that bird's space, and which body the bird wears.
    // (Declared here, ahead of the planes that drive them: not every simulator takes a net that
    // is used before its declaration.)
    wire        near_hit;
    wire        middle_hit;
    wire [8:0]  near_u;
    wire [8:0]  middle_u;
    wire [8:0]  near_v;
    wire [8:0]  middle_v;
    wire [1:0]  near_bird;
    wire [1:0]  middle_bird;

    fp_bird_plane #(.PLANE(1)) far_plane (
        .clk         ( clk          ),
        .pixel_x     ( pixel_x      ),
        .pixel_y     ( pixel_y[8:0] ),
        .frame       ( frame[10:0]  ),
        .loop_frame  ( frame[12:0]  ),
        .watch       ( watch        ),
        .wings_only  ( 1'b0         ),
        .watch_here  ( far_here     ),
        .opaque      ( far_opaque   ),
        .paint       ( far_paint    ),
        .light       ( far_light    ),
        .sprite_hit  (              ),
        .sprite_u    (              ),
        .sprite_v    (              ),
        .sprite_bird (              )
    );

    fp_bird_plane #(.PLANE(2)) middle_plane (
        .clk         ( clk           ),
        .pixel_x     ( pixel_x       ),
        .pixel_y     ( pixel_y[8:0]  ),
        .frame       ( frame[10:0]   ),
        .loop_frame  ( frame[12:0]   ),
        .watch       ( watch         ),
        .wings_only  ( sprites_on    ),
        .watch_here  ( middle_here   ),
        .opaque      ( middle_opaque ),
        .paint       ( middle_paint  ),
        .light       ( middle_light  ),
        .sprite_hit  ( middle_hit    ),
        .sprite_u    ( middle_u      ),
        .sprite_v    ( middle_v      ),
        .sprite_bird ( middle_bird   )
    );

    fp_bird_plane #(.PLANE(3)) near_plane (
        .clk         ( clk          ),
        .pixel_x     ( pixel_x      ),
        .pixel_y     ( pixel_y[8:0] ),
        .frame       ( frame[10:0]  ),
        .loop_frame  ( frame[12:0]  ),
        .watch       ( watch        ),
        .wings_only  ( sprites_on   ),
        .watch_here  ( near_here    ),
        .opaque      ( near_opaque  ),
        .paint       ( near_paint   ),
        .light       ( near_light   ),
        .sprite_hit  ( near_hit     ),
        .sprite_u    ( near_u       ),
        .sprite_v    ( near_v       ),
        .sprite_bird ( near_bird    )
    );

    // ==========================================================================================
    // Sprites as the bodies between the wings
    // ==========================================================================================
    //
    // A player's program can give the birds of the near and the middle plane bodies of its own:
    // the planes paint their wings as ever and leave the pyramid out, and a picture from the
    // memory is laid over the wings where the pyramid was.  The memory holds four such bodies,
    // each 32 texels square, four bits a texel (0 is "nothing here"), eight texels to a word,
    // which is all of it.  The planes still do all of the flying: where the bird is, its size,
    // its sway, its tilt and its wing beat.  All the body takes from a plane is the pixel's
    // place in bird space, and the low two bits of the bird's number to choose which of the
    // four it wears.
    //
    //   a body covers bird space from -64 to 63 across and down, four bird-space pixels to a
    //   texel, so a texel's column is (u + 64) / 4 and its row (v + 64) / 4: bits of u and v
    //   with the top one turned over, no adder;
    //
    //   a word is {body, row, the column's top two bits}, and the column's low three bits are
    //   the texel's place in the word.
    //
    // The wings are a mirrored pair seen from the front, so a body is something seen head-on.
    //
    // The memory has two reads a pixel, which is one for each of the two planes: that is why
    // the far plane has no bodies (it is left out of the picture), and why a texel's color is
    // not looked up in the memory: its four bits name one of fifteen fixed colors (body_color).
    // The pixel the planes' first stages hold is the one of a clock ago (mid_x).  Outside the
    // picture's 640 columns nothing is to be drawn, and the sprites' texels come out a pixel
    // late (fp_player.v), so what the planes make of the raster's last position would show in
    // the picture's first column.
    wire        mid_in_picture   = !(mid_x[9] && (mid_x[8] || mid_x[7]));           // mid_x < 640

    assign near_sprite_there   = near_hit   && mid_in_picture
                              && near_u[8]   == near_u[7]   && near_u[7]   == near_u[6]      // -64 <= u < 64
                              && near_v[8]   == near_v[7]   && near_v[7]   == near_v[6];     // -64 <= v < 64
    assign middle_sprite_there = middle_hit && mid_in_picture
                              && middle_u[8] == middle_u[7] && middle_u[7] == middle_u[6]
                              && middle_v[8] == middle_v[7] && middle_v[7] == middle_v[6];
    assign near_sprite_word    = {near_bird,   ~near_v[6],   near_v[5:2],   ~near_u[6],   near_u[5]};
    assign middle_sprite_word  = {middle_bird, ~middle_v[6], middle_v[5:2], ~middle_u[6], middle_u[5]};
    assign near_sprite_place   = near_u[4:2];
    assign middle_sprite_place = middle_u[4:2];

    // A texel's color.  The fifteen are the PICO-8 palette's (a set made for small sprites,
    // which drawing programs know), six bits a channel; as in PICO-8, color 0 is "nothing here".
    // That leaves PICO-8 no black to paint with, so one color is changed: 5, its dark gray
    // (#5f574f), is black here.
    //
    // Where this is called, the texel is not handed over as it comes from its register: it is
    // ANDed with the condition under which the color is used at all ('texel_if' below).  That
    // changes nothing in the picture, and it saves flops.  Yosys makes a ROM of a table of
    // constants (memory_bmux2rom, or proc_rom for a case), and where the ROM's address comes
    // straight from a register it moves the register to the ROM's outputs (memory_dff): 17
    // flops in place of 4, for each of the three uses.  With a gate between, it leaves them be.
    function automatic [3:0] texel_if(input [3:0] texel, input used);
        texel_if = texel & {4{used}};
    endfunction

    function automatic [17:0] body_color(input [3:0] texel);
        begin
            case (texel)
                4'd1:    body_color = 18'h072d5;      // dark blue    #1d2b53
                4'd2:    body_color = 18'h1f255;      // dark purple  #7e2553
                4'd3:    body_color = 18'h00854;      // dark green   #008751
                4'd4:    body_color = 18'h2a50d;      // brown        #ab5236
                4'd5:    body_color = 18'h00000;      // black        #000000 (PICO-8: dark gray)
                4'd6:    body_color = 18'h30c31;      // light gray   #c2c3c7
                4'd7:    body_color = 18'h3ff39;      // white        #fff1e8
                4'd8:    body_color = 18'h3f013;      // red          #ff004d
                4'd9:    body_color = 18'h3fa00;      // orange       #ffa300
                4'd10:   body_color = 18'h3fe8a;      // yellow       #ffec27
                4'd11:   body_color = 18'h00e0d;      // green        #00e436
                4'd12:   body_color = 18'h0aaff;      // blue         #29adff
                4'd13:   body_color = 18'h20767;      // lavender     #83769c
                4'd14:   body_color = 18'h3f76a;      // pink         #ff77a8
                4'd15:   body_color = 18'h3fcaa;      // peach        #ffccaa
                default: body_color = 18'h00000;      // 0: nothing here (never painted)
            endcase
        end
    endfunction

    // ==========================================================================================
    // Light: what radiates from a struck prism, and the shooting stars
    // ==========================================================================================
    //
    // The light engine is the other two-stage block.  It takes the early position for its
    // rectangular-to-polar converter (the slow part) and the late position for the few things it
    // works out directly from x and y once the converter's answer is there.
    //
    // A shooting star is quick, so it is drawn from the late position.  Two can fly at once.

    wire [17:0] impact_light;

    fp_impact impact (
        .clk               ( clk               ),
        .pixel_x           ( pixel_x           ),
        .pixel_y           ( pixel_y[8:0]      ),
        .late_x            ( late_x            ),
        .late_y            ( late_y[8:0]       ),
        .tilt              ( tilt              ),
        .frame             ( frame[10:0]       ),
        .center_x          ( center_x          ),
        .center_y          ( center_y          ),
        .seed              ( seed              ),
        .age               ( age               ),
        .ray_angle         ( ray_angle         ),
        .ray_head          ( ray_head          ),
        .ray_length        ( ray_length        ),
        .ray_level         ( ray_level         ),
        .fan_angle         ( fan_angle         ),
        .fan_mirror        ( fan_mirror        ),
        .fan_half          ( fan_half          ),
        .fan_inverse       ( fan_inverse       ),
        .fan_log_length    ( fan_log_length    ),
        .fan_level         ( fan_level         ),
        .glow0_log         ( glow0_log         ),
        .glow1_log         ( glow1_log         ),
        .white_glow_log    ( white_glow_log    ),
        .glow0_level       ( glow0_level       ),
        .glow1_level       ( glow1_level       ),
        .white_glow_level  ( white_glow_level  ),
        .flare_a           ( flare_a           ),
        .flare_tall        ( flare_tall        ),
        .flare_b           ( flare_b           ),
        .flare_level       ( flare_level       ),
        .spark_on          ( spark_on          ),
        .spark_travel      ( spark_travel      ),
        .burst_level       ( burst_level       ),
        .burst_white_level ( burst_white_level ),
        .burst_glow_level  ( burst_glow_level  ),
        .spoke_turn        ( spoke_turn        ),
        .spoke_log_grow    ( spoke_log_grow    ),
        .flare2_a          ( flare2_a          ),
        .flare2_tall       ( flare2_tall       ),
        .flare2_b          ( flare2_b          ),
        .ring_log          ( ring_log          ),
        .particles_on      ( particles_on      ),
        .light             ( impact_light      ),
        .polar_theta       ( polar_theta       ),
        .polar_log         ( polar_log         )
    );

    wire [17:0] star_a_light;
    wire [17:0] star_b_light;

    fp_shooting_star star_a (
        .pixel_x   ( late_x         ),
        .pixel_y   ( late_y         ),
        .age       ( star_a_age     ),
        .path      ( star_a_path    ),
        .half_step ( star_half_step ),
        .light     ( star_a_light   )
    );

    fp_shooting_star star_b (
        .pixel_x   ( late_x         ),
        .pixel_y   ( late_y         ),
        .age       ( star_b_age     ),
        .path      ( star_b_path    ),
        .half_step ( star_half_step ),
        .light     ( star_b_light   )
    );

    // ==========================================================================================
    // Compositing
    // ==========================================================================================
    //
    // Two operations build the picture, each per channel:
    //
    //   cover   a prism's paint replaces what is behind it
    //   add     light is added to what is there and stops at full brightness (63)
    //
    // In this order, as in the model:
    //
    //   background   sky + stars
    //   far plane    covers, then its glints are added
    //   middle plane covers, then its glints are added
    //   near plane   covers, then its glints are added
    //   light        the struck prism's light and both shooting stars are added over everything

    // One channel of a sum that stops at 63: the seventh bit of the sum says it went over.
    function automatic [5:0] add_clamped(input [5:0] a, input [5:0] b);
        reg [6:0] sum;
        begin
            sum         = a + b;
            add_clamped = sum[6] ? 6'd63 : sum[5:0];
        end
    endfunction

    // The same for a whole color.
    function automatic [17:0] add_color(input [17:0] a, input [17:0] b);
        add_color = {add_clamped(a[17:12], b[17:12]),
                     add_clamped(a[11:6],  b[11:6]),
                     add_clamped(a[5:0],   b[5:0])};
    endfunction

    // The far plane is three-quarters opaque, which sets it back: a quarter of what is behind
    // shows through.  One channel of
    //
    //   behind / 4 + paint * 3 / 4
    //
    // where a quarter is a shift by two and three quarters is the value less its quarter, so
    // there is no multiplier.  The sum cannot pass 63.
    function automatic [5:0] veil(input [5:0] behind, input [5:0] paint);
        veil = {2'b0, behind[5:2]} + (paint - {2'b0, paint[5:2]});
    endfunction

    // Behind everything: the sky with its stars, or, when the player is showing a picture of its
    // own, that picture (which is timed to arrive with the late position, like the sky).
    //
    // A picture behind sprites is another kind: the memory is all bodies there and both its
    // reads are theirs, so the player cannot look a color up and hands over the picture's
    // nibble as it is.  It names one of the bodies' fixed colors, and 0 is "nothing here" as it
    // is in a body: the sky and its stars show through the picture.
    wire [17:0] own_sky      = add_color(sky_color, star_light);
    wire        fixed_colors = backdrop_on && sprites_on;
    wire        picture_here = backdrop[3:0] != 4'd0;
    //
    // A galaxy is a third kind: its colors are whole ones, as a tunnel's are, but it does not
    // fill the screen.  Where the player says so ('backdrop_open'), a pixel of it that is faint,
    // red, green and blue all under 8 of 63, is not drawn, and the sky shows.  (Faint and not
    // just black: a dim pixel in front of a bright cloud of the sky would be a dark mark on it.)
    wire        backdrop_faint = {backdrop[17:15], backdrop[11:9], backdrop[5:3]} == 9'd0;
    wire        backdrop_shown = backdrop_on && !(backdrop_open && backdrop_faint);
    wire [17:0] background   = fixed_colors   ? (picture_here ? body_color(texel_if(backdrop[3:0], fixed_colors)) : own_sky)
                             : backdrop_shown ? backdrop
                             :                  own_sky;

    wire [17:0] veiled     = {veil(background[17:12], far_paint[17:12]),
                              veil(background[11:6],  far_paint[11:6]),
                              veil(background[5:0],   far_paint[5:0])};

    // With sprites on, the middle and the near plane paint only their wings (the planes leave
    // the pyramid and its glints out themselves), a body's texel lies over them, and the far
    // plane is passed over.  The body's texel is a pixel later than the wings (fp_player.v):
    // a body stands one pixel to the right of where its wings have it.
    wire        middle_body  = sprites_on && middle_sprite_texel != 4'd0;
    wire        near_body    = sprites_on && near_sprite_texel   != 4'd0;
    wire        middle_there = middle_opaque || middle_body;
    wire        near_there   = near_opaque   || near_body;
    wire [17:0] middle_color = middle_body ? body_color(texel_if(middle_sprite_texel, sprites_on)) : middle_paint;
    wire [17:0] near_color   = near_body   ? body_color(texel_if(near_sprite_texel,   sprites_on)) : near_paint;

    // (A player's script can leave the prisms out: then each plane is passed over, glints and all.)
    wire [17:0] over_far   = add_color(far_opaque   ? veiled       : background, far_light);
    wire [17:0] after_far  = (planes_off || sprites_on) ? background : over_far;
    wire [17:0] over_mid   = add_color(middle_there ? middle_color : after_far,  middle_light);
    wire [17:0] after_mid  = planes_off ? after_far  : over_mid;
    wire [17:0] over_near  = add_color(near_there   ? near_color   : after_mid,  near_light);
    wire [17:0] after_near = planes_off ? after_mid  : over_near;

    // (A player's script can leave the events' light out: the sequencer still runs them, unseen.)
    wire [17:0] event_light = light_off ? 18'd0 : impact_light;
    wire [17:0] lit        = add_color(add_color(add_color(after_near, event_light), star_a_light),
                                       star_b_light);

    // ==========================================================================================
    // Dither to two bits a channel
    // ==========================================================================================
    //
    // The pins have four levels a channel; the picture has 64.  An ordered dither makes up the
    // difference: neighboring pixels round at slightly different points, in a 4 x 4 pattern (a
    // Bayer matrix) that repeats over the screen, so an in-between shade becomes a fine mix of
    // the two nearest levels.  This is the reference page's dither, a reduced-amplitude one: its
    // pattern moves the rounding points less than a full Bayer dither would.
    //
    // Rounding 64 levels to four is three comparisons: the output level is the number of
    // thresholds the channel has reached.  The dither only moves those three thresholds, by an
    // amount that depends on where the pixel sits in the 4 x 4 pattern, so each place in the
    // pattern has its own three constants (fp_frame_tables.vh) and there is no arithmetic.

    wire [3:0]  bayer_cell = {late_y[1:0], late_x[1:0]};       // the pixel's place in the 4 x 4 pattern

    // One channel.  'where' is the place in the pattern: a function may read only its arguments.
    function automatic [1:0] quantize(input [5:0] channel, input [3:0] where);
        quantize = {1'b0, channel >= dither_threshold_1(where)}
                 + {1'b0, channel >= dither_threshold_2(where)}
                 + {1'b0, channel >= dither_threshold_3(where)};
    endfunction

    // Outside the 640 x 480 picture the pins must be black: a display measures its black level
    // during blanking.  The blocks above do not stop at the picture's edge, so this is where
    // blanking is applied.
    wire        visible    = late_x < 10'd640 && late_y < 10'd480;

    assign rgb = visible ? {quantize(lit[17:12], bayer_cell),
                            quantize(lit[11:6],  bayer_cell),
                            quantize(lit[5:0],   bayer_cell)}
                         : 6'd0;

endmodule

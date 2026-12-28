/*
 * One depth plane of winged prisms.
 *
 * The flock flies in three depths: far and slow (PLANE 1), middle (2), near and fast (3).  This
 * module draws all the birds of one depth; fp_frame.v has three of them and lays the nearer
 * over the farther.
 *
 * All birds of one plane live in a 640 x 480 "world" that scrolls left and down under the
 * screen and wraps around.  Nothing is stored per frame.  For the pixel being drawn the module
 *
 *   1. finds the pixel's place in the world                           (the scroll)
 *   2. finds the bird whose box covers that place, if any             (fp_bird_select_N);
 *      when the birds wear a player's bodies, the bird whose body square does, first
 *   3. moves into that bird's own coordinates, "bird space": the offset from the bird's
 *      center, less its sway, divided by its size, turned by a few degrees of tilt
 *   4. paints the wings from a wing picture and the pyramid from four edge equations.
 *
 * Outputs, two clocks after the pixel goes in:
 *
 *   opaque : the pixel belongs to a wing or to the pyramid
 *   paint  : its color, {red, green, blue}, six bits each
 *   light  : two white glints to add on top (they may fall outside the opaque part)
 *
 * It also says when the pixel going in is the exact center of the bird numbered 'watch'.  The
 * sequencer uses that to learn where a prism is on the screen without working it out a second
 * time.
 *
 * Kept small on purpose: a bird's 1/size is a 5-bit number times a per-plane power of two,
 * sways and sparkles are triangle waves, edge slopes have six fraction bits and meet 7-bit
 * distances, and the far plane uses a quarter-size wing picture.
 *
 * Two pipeline stages.  The first finds the bird and the pixel's place in bird space; the
 * second paints it.
 *
 * Signed values are 32 bits wide (see fp_signed.vh).
 * Matches bird_plane() in model/prismania.py bit for bit.
 */
`default_nettype none

module fp_bird_plane #(
    parameter PLANE = 3,                   // 1 = far and slow ... 3 = near and fast
    // Each part can be left out, to measure what it costs.
    parameter ENABLE_WINGS   = 1,
    parameter ENABLE_PYRAMID = 1,          // faces, edges, ink (and the light inside)
    parameter ENABLE_INSIDE  = 1,          // the white ray and the spectrum inside the pyramid
    parameter ENABLE_GLINTS  = 1,          // the tip sparkle and the glint inside
    parameter ENABLE_TILT    = 1,
    parameter ENABLE_SWAY    = 1,
    parameter ENABLE_SCALE   = 1           // per-bird size (off: every bird of the plane the same size)
) (
    input  wire        clk,
    input  wire [9:0]  pixel_x,
    input  wire [8:0]  pixel_y,
    input  wire [10:0] frame,               // 0..2047: what everything but the scroll down repeats in
    input  wire [12:0] loop_frame,          // 0..8191: the frame number over the whole loop, for the scroll down
    input  wire [4:0]  watch,               // a bird's number: flag the pixel at its center
    input  wire        wings_only,          // leave the pyramid and its glints out: a player's sprite is the body (fp_frame.v)
    output wire        watch_here,          // (this one is not delayed: it is about the pixel going in)
    output reg         opaque,              // two clocks after the pixel goes in
    output reg  [17:0] paint,
    output reg  [17:0] light,
    // For a player's sprite drawn as the body between the wings (fp_frame.v): what the first
    // stage found out about the pixel, one clock after it goes in.
    output wire        sprite_hit,          // a bird's box covers the pixel
    output wire [8:0]  sprite_u,            // where the pixel is in that bird's space (signed)
    output wire [8:0]  sprite_v,
    output wire [1:0]  sprite_bird          // the low two bits of that bird's number: which body it wears
);
`include "fp_signed.vh"
`include "fp_colors.vh"
`include "fp_bird_plane_tables.vh"

    // ==============================================================================================
    // Per-plane constants (PLANES in the model)
    // ==============================================================================================
    //
    // A far bird is a small bird, so the far plane divides by a larger number, sways by fewer
    // pixels and can do with a coarser wing picture.
    //
    //   INVERSE_SHIFT     a bird's 1/size is its 5-bit 'inverse' shifted left by this
    //   SWAY_..._SHIFT    the sways are triangle waves of -64..64 shifted right by these
    //   WING_TURNS        the near plane turns one flat wing picture; the others play pose pictures
    //   WING_SHIFT        log2 of how many bird-space pixels one texel of a pose picture covers
    //   WING_COLUMNS/ROWS the size of a pose picture in texels
    //   EDGE_REACH        how far either side of an edge its bright line reaches: the lines are
    //                     drawn in bird space, so on a small bird they need to be wider to show
    //   TIP_Y             the pyramid's tip, in bird space (its x is 0)
    localparam               INVERSE_SHIFT   = (PLANE == 1) ? 4 : (PLANE == 2) ? 3 : 2;
    localparam               SWAY_X_SHIFT    = (PLANE == 1) ? 5 : 4;
    localparam               SWAY_FLAP_SHIFT = (PLANE == 3) ? 5 : 6;
    localparam               SWAY_Y_SHIFT    = (PLANE == 1) ? 5 : (PLANE == 2) ? 4 : 3;
    localparam               WING_TURNS      = (PLANE == 3);
    localparam               WING_SHIFT      = (PLANE == 1) ? 2 : 1;
    localparam               WING_COLUMNS    = (PLANE == 1) ? 20 : 40;
    localparam               WING_ROWS       = (PLANE == 1) ? 26 : 52;
    localparam signed [31:0] EDGE_REACH      = (PLANE == 3) ? 32'sd0 : 32'sd1;
    localparam signed [31:0] TIP_Y           = -32'sd35;

    // ==============================================================================================
    // The scroll: where in the plane's world is this pixel?
    // ==============================================================================================
    //
    // The world moves 5/16 of a pixel left every frame, times the plane number: the near plane
    // goes three times as fast as the far one.  'frame' counts 0..2047 and wraps, and in 2048
    // frames the world has moved 640 x PLANE pixels across, a whole number of worlds, so the wrap
    // of that count does not show.
    //
    // Down, the world moves 75/256 of a line every frame, times the plane number.  That is
    // 600 x PLANE lines in 2048 frames, a world and a quarter for every world across: each time
    // a plane's world has come round, it is a quarter of the screen lower than the time before,
    // and the same picture comes back only the fourth time.  'loop_frame' counts those 8192
    // frames, 0..8191, in which the world has moved 2400 x PLANE lines down, a whole number of
    // worlds again.
    //
    // The multiplications are by constants (5, 10 or 15 across; 75, 150 or 225 down), so they are
    // a few adders.  Dropping 4 and 8 low bits divides by 16 and by 256.
    wire [14:0] scroll_x_product = frame * (5 * PLANE);
    wire [20:0] scroll_y_product = loop_frame * (75 * PLANE);
    wire [10:0] scroll_x_long    = scroll_x_product[14:4];             // pixels moved left, 0..1919
    wire [12:0] scroll_y_long    = scroll_y_product[20:8];             // lines moved down, 0..7199

    // The remainders after dividing by the world's size.  Across, the scroll never reaches three
    // worlds (1920 pixels), so "is it past two, is it past one" does the division.
    wire [9:0]  scroll_x         = (scroll_x_long >= 11'd1280) ? scroll_x_long - 11'd1280 :
                                   (scroll_x_long >= 11'd640)  ? scroll_x_long - 11'd640  :
                                                                 scroll_x_long[9:0];

    // Down it never reaches sixteen worlds (7680 lines): eight worlds come off if it is past
    // eight, then four, then two, then one.  A world's height ends in five zeros (480 is
    // 15 x 32), so each of these steps works on the top bits alone.
    wire [12:0] scroll_y_below_8 = (scroll_y_long    >= 13'd3840) ? scroll_y_long    - 13'd3840 : scroll_y_long;
    wire [12:0] scroll_y_below_4 = (scroll_y_below_8 >= 13'd1920) ? scroll_y_below_8 - 13'd1920 : scroll_y_below_8;
    wire [12:0] scroll_y_below_2 = (scroll_y_below_4 >= 13'd960)  ? scroll_y_below_4 - 13'd960  : scroll_y_below_4;
    wire [12:0] scroll_y_below_1 = (scroll_y_below_2 >= 13'd480)  ? scroll_y_below_2 - 13'd480  : scroll_y_below_2;
    wire [8:0]  scroll_y         = scroll_y_below_1[8:0];

    // The world moving left under the screen means the pixel is farther right in the world: add.
    // The world moving down means the pixel is farther up in it: subtract, with one world's
    // height added first so the difference is never negative.  One more "is it past one world"
    // each brings the sums back into 0..639 and 0..479 for every pixel of the picture.
    wire [10:0] world_x_long     = pixel_x + scroll_x;
    wire [9:0]  world_x          = (world_x_long >= 11'd640) ? world_x_long - 11'd640 :
                                                               world_x_long[9:0];
    wire [10:0] world_y_long     = {2'b0, pixel_y} + 11'd480 - {2'b0, scroll_y};
    wire [8:0]  world_y          = (world_y_long >= 11'd480) ? world_y_long - 11'd480 :
                                                               world_y_long[8:0];

    // ==============================================================================================
    // Which bird
    // ==============================================================================================
    //
    // Each bird of the plane owns a box of the world around its resting place, big enough for its
    // wings, its tilt and its sway.  The boxes of one plane do not overlap (the model trims them
    // where two birds are close), so a world position belongs to at most one bird.  The select
    // module is a set of comparators against constants: it says whether a box covers this
    // position ('hit') and hands over that bird's constants (all 0 where there is no hit, which
    // nothing below uses: whatever is drawn or flagged is gated by the hit):
    //
    //   number     its place in the flock, 0..17
    //   x0, y0     the center of the bird at rest, in the world
    //   inverse    its 5-bit reciprocal size (see "into bird space" below)
    //   phase      where it is in its wing beat and its sideways sway at frame 0 (256 per cycle)
    //   spin       where it is in the rocking of its pyramid at frame 0 (256 per cycle)
    //   beat       how fast it beats its wings: one of four rates
    //   turn       how fast its pyramid rocks: one of four rates
    //
    // There is one select module per plane because each plane has its own birds.
    //
    // A plane whose birds wear a player's bodies (wings_only) gives a position first to the bird
    // whose body square covers it: a body reaches farther below a bird than its prism does, and
    // the boxes were made for prisms (see fp_bird_select.v).  The far plane wears none.
    wire       hit_now;                     // a bird's box covers this pixel
    wire [4:0] bird_number;
    wire [9:0] bird_x0;
    wire [8:0] bird_y0;
    wire [4:0] bird_inverse;
    wire [7:0] bird_phase;
    wire [7:0] bird_spin;
    wire [1:0] bird_beat;
    wire [1:0] bird_turn;

    generate
        if (PLANE == 1) begin : plane
            fp_bird_select_1 select (
                .world_x ( world_x      ),
                .world_y ( world_y      ),
                .hit     ( hit_now      ),
                .number  ( bird_number  ),
                .x0      ( bird_x0      ),
                .y0      ( bird_y0      ),
                .inverse ( bird_inverse ),
                .phase   ( bird_phase   ),
                .spin    ( bird_spin    ),
                .beat    ( bird_beat    ),
                .turn    ( bird_turn    )
            );
        end else if (PLANE == 2) begin : plane
            fp_bird_select_2 select (
                .world_x ( world_x      ),
                .world_y ( world_y      ),
                .bodies  ( wings_only   ),
                .hit     ( hit_now      ),
                .number  ( bird_number  ),
                .x0      ( bird_x0      ),
                .y0      ( bird_y0      ),
                .inverse ( bird_inverse ),
                .phase   ( bird_phase   ),
                .spin    ( bird_spin    ),
                .beat    ( bird_beat    ),
                .turn    ( bird_turn    )
            );
        end else begin : plane
            fp_bird_select_3 select (
                .world_x ( world_x      ),
                .world_y ( world_y      ),
                .bodies  ( wings_only   ),
                .hit     ( hit_now      ),
                .number  ( bird_number  ),
                .x0      ( bird_x0      ),
                .y0      ( bird_y0      ),
                .inverse ( bird_inverse ),
                .phase   ( bird_phase   ),
                .spin    ( bird_spin    ),
                .beat    ( bird_beat    ),
                .turn    ( bird_turn    )
            );
        end
    endgenerate

    // ==============================================================================================
    // Animation phases and sway
    // ==============================================================================================
    //
    // Everything that moves on a bird is driven by an 8-bit phase, 256 steps to a cycle, made
    // from the frame number and the bird's constants.  Because the frame counter wraps at 2048,
    // every rate below is a whole number of cycles in 2048 frames, and the motion loops.

    // A short triangular bump around 'center' of an 8-bit phase: 'width' high at the center,
    // falling by one per step to 0 at 'width' steps either side, and 0 for the rest of the cycle.
    function automatic [4:0] pulse(input [7:0] phase, input [7:0] center, input [7:0] width);
        reg [7:0] difference;
        reg [7:0] distance;
        begin
            difference = phase - center;
            distance   = difference[7] ? 8'd0 - difference : difference;
            pulse      = (width > distance) ? width - distance : 5'd0;
        end
    endfunction

    // The wing beat: 4 steps of phase a frame, which is 32 beats in the 2048-frame loop, plus or
    // minus a little by the bird's 'beat' so the flock does not flap in step:
    //
    //   beat 0   -frame / 2 more   28 beats a loop        beat 2   +frame / 2 more   36 beats
    //   beat 1    nothing more     32 beats               beat 3   +frame more       40 beats
    //
    // (-frame / 2 is an arithmetic shift of the negated frame number: it rounds down, as the
    // model's does.)
    wire signed [31:0] minus_frame    = -s32({21'd0, frame});
    wire signed [31:0] half_back      = minus_frame >>> 1;
    wire [7:0]         beat_extra     = (bird_beat == 2'd0) ? half_back[7:0] :
                                        (bird_beat == 2'd1) ? 8'd0           :
                                        (bird_beat == 2'd2) ? frame[8:1]     :
                                                              frame[7:0];
    wire [7:0]         flap_now       = {frame[5:0], 2'b0} + beat_extra + bird_phase;   // 256 per wing beat

    // The rocking of the pyramid: half a step a frame, which is 4 rocks a loop, plus 'turn'
    // eighths of a step a frame, which is one more rock a loop for each: 4, 5, 6 or 7.
    wire [12:0]        turn_product   = bird_turn * frame;
    wire [7:0]         spin_now       = frame[8:1] + turn_product[10:3] + bird_spin;    // 256 per rock

    // The sway: the whole bird drifts a few pixels about its resting place.  Three triangle waves
    // of -64..64 (the cheap stand-in for a sine), each shifted right to a few pixels:
    //
    //   across   one slow wave, 4 cycles a loop
    //   down     a bob with every wing beat (it lags the beat by 37 steps of phase), plus a
    //            slower wave of 7 cycles a loop (7/8 of a step a frame: frame - frame / 8)
    wire [10:0]        slow_frame     = frame - {3'b0, frame[10:3]};
    wire signed [31:0] sway_x_wave    = triangle(frame[8:1] + bird_phase);
    wire signed [31:0] sway_flap_wave = triangle(flap_now - 8'd37);
    wire signed [31:0] sway_y_wave    = triangle(slow_frame[7:0] + bird_spin);
    wire signed [31:0] sway_x         = ENABLE_SWAY ? (sway_x_wave >>> SWAY_X_SHIFT)
                                                    : 32'sd0;
    wire signed [31:0] sway_y         = ENABLE_SWAY ? (sway_flap_wave >>> SWAY_FLAP_SHIFT)
                                                      + (sway_y_wave >>> SWAY_Y_SHIFT)
                                                    : 32'sd0;

    // ==============================================================================================
    // Into bird space
    // ==============================================================================================
    //
    // First the offset of the pixel from the bird's center, in world pixels.  The world wraps, so
    // a difference of more than half a world is really a smaller one the other way round: bring
    // it into -320..319 and -240..239.  Then take the sway off: the bird's center this frame is
    // its resting place plus its sway.
    wire signed [31:0] raw_x          = s32({22'd0, world_x}) - s32({22'd0, bird_x0});
    wire signed [31:0] raw_y          = s32({23'd0, world_y}) - s32({23'd0, bird_y0});
    wire signed [31:0] wrap_x         = (raw_x >=  32'sd320) ? raw_x - 32'sd640 :
                                        (raw_x <  -32'sd320) ? raw_x + 32'sd640 :
                                                               raw_x;
    wire signed [31:0] wrap_y         = (raw_y >=  32'sd240) ? raw_y - 32'sd480 :
                                        (raw_y <  -32'sd240) ? raw_y + 32'sd480 :
                                                               raw_y;
    wire signed [31:0] offset_x_long  = wrap_x - sway_x;
    wire signed [31:0] offset_y_long  = wrap_y - sway_y;

    // The pixel where both offsets are 0 is the bird's center this frame.  If the bird is the
    // one the sequencer is watching, say so: the sequencer notes the raster position and aims
    // the light there.  This is about the pixel going in, so it is not delayed by the pipeline.
    assign watch_here = hit_now && bird_number == watch
                        && offset_x_long == 32'sd0 && offset_y_long == 32'sd0;

    // Inside a bird's box the offsets fit nine bits, sign included, and nothing outside a box is
    // drawn.  Keeping nine bits keeps the two multipliers below at 9 x 5.
    wire signed [31:0] offset_x       = sx9(offset_x_long[8:0]);
    wire signed [31:0] offset_y       = sx9(offset_y_long[8:0]);

    // Divide by the bird's size, so that every bird is drawn from the same full-size picture.
    // There is no divider: the bird's constants hold its reciprocal, 1/size = inverse x 2 to the
    // INVERSE_SHIFT, in units of 1/64 (six fraction bits).  The offset times that has six
    // fraction bits; three are dropped here and the other three are kept through the tilt.
    wire signed [31:0] inverse        = ENABLE_SCALE ? s32({27'd0, bird_inverse}) : 32'sd16;
    wire signed [31:0] scaled_x       = offset_x * inverse;
    wire signed [31:0] scaled_y       = offset_y * inverse;
    wire signed [31:0] fine_u         = (scaled_x <<< INVERSE_SHIFT) >>> 3;    // 3 fraction bits
    wire signed [31:0] fine_v         = (scaled_y <<< INVERSE_SHIFT) >>> 3;

    // The body rocks a few degrees as the pyramid spins.  For a small angle t (in radians) a
    // rotation is nearly two shears, u + t v and v - t u: no sine or cosine is needed.  The angle
    // comes from a 16-entry table in sixteenths of a radian, 0 to -3 (0 to about -11 degrees),
    // so each product is at most a shift and two adds; the >>> 4 takes the sixteenths out.
    // Adding 4 before the three fraction bits are dropped rounds to the nearest whole pixel.
    wire [7:0]         tilt_phase     = spin_now + 8'd16;
    wire signed [31:0] tilt           = ENABLE_TILT ? tilt_rom(tilt_phase[7:4]) : 32'sd0;
    wire signed [31:0] tilt_v         = tilt * fine_v;
    wire signed [31:0] tilt_u         = tilt * fine_u;
    wire signed [31:0] turned_u       = fine_u + (tilt_v >>> 4) + 32'sd4;
    wire signed [31:0] turned_v       = fine_v - (tilt_u >>> 4) + 32'sd4;

    // The sparkle on the pyramid's tip (drawn in the second stage) flares now and then: the
    // length of its arms follows a bump in a phase that runs at three steps a frame, so about
    // every 85 frames.  3 x frame is frame + 2 x frame.
    wire [7:0]         frame_times_3  = frame[7:0] + {frame[6:0], 1'b0};
    wire [4:0]         tip_pulse      = pulse(frame_times_3 + bird_phase, 8'd64, 8'd24);

    // ==============================================================================================
    // Between the two pipeline stages
    // ==============================================================================================
    //
    // What the painting needs to know about this pixel: whether a bird is here, where the pixel
    // is in bird space, and that bird's wing phase, spin phase and sparkle size.
    //
    // Bird space: the origin is the bird's center, x ('u') to the right, y ('v') down, in pixels
    // of a bird of size 1.  The wings reach about 100 either side and the pyramid's tip is at
    // (0, -35); nine bits, sign included, hold everything a box can contain.
    reg                hit;
    reg  [8:0]         u_held;
    reg  [8:0]         v_held;
    reg  [7:0]         flap_phase;
    reg  [7:0]         spin_phase;
    reg  [4:0]         tip_arm;             // the sparkle's arm: 2 pixels, up to 8 in a flare
    reg  [1:0]         bird_held;           // the low bits of the bird's number, for a sprite

    always @(posedge clk) begin
        hit        <= hit_now;
        bird_held  <= bird_number[1:0];
        u_held     <= turned_u[11:3];
        v_held     <= turned_v[11:3];
        flap_phase <= flap_now;
        spin_phase <= spin_now;
        tip_arm    <= 5'd2 + {2'b0, tip_pulse[4:2]};
    end

    wire signed [31:0] u              = sx9(u_held);
    wire signed [31:0] v              = sx9(v_held);

    assign sprite_hit  = hit;
    assign sprite_u    = u_held;
    assign sprite_v    = v_held;
    assign sprite_bird = bird_held;

    // ==============================================================================================
    // Wings
    // ==============================================================================================
    //
    // The left wing mirrors the right, so only one is stored: the wing pictures are looked up
    // with the distance from the bird's center line, whichever side the pixel is on.
    //
    // The near plane, whose birds are big, has one picture of the wing lying flat, at full
    // resolution in seven shades, and turns it about the shoulder as the wing beats.  The other
    // two planes have five pictures of the whole wing at lower resolution, in three shades,
    // played forward and back.  In all of them texel value 0 means "no wing here".
    wire signed [31:0] abs_u          = u[31] ? -u : u;
    wire               wing_opaque;
    wire [17:0]        wing_color;

    generate
        if (WING_TURNS) begin : wings
            // The wing's angle is one of sixteen through a beat, with its cosine and sine from
            // small tables as numbers with five fraction bits (32 = 1.0).
            //
            // To find which texel of the flat picture shows at this pixel, turn the pixel back
            // by that angle about the shoulder, where the wing joins the body:
            //
            //   along the wing = cos x reach_x + sin x reach_y
            //   down the wing  = cos x reach_y - sin x reach_x
            //
            // with (reach_x, reach_y) the pixel's offset from the shoulder.  Four 9 x 7
            // multiplies; the >>> 5 takes the five fraction bits out.  Taking off the position
            // of the picture's corner (measured from the shoulder) gives the texel's column and
            // row in the picture of 80 x 50 texels.
            wire [7:0]         angle_phase  = flap_phase + 8'd8;
            wire signed [31:0] turn_cos     = wing_cos(angle_phase[7:4]);
            wire signed [31:0] turn_sin     = wing_sin(angle_phase[7:4]);
            wire signed [31:0] reach_x_long = abs_u - SHOULDER_X;
            wire signed [31:0] reach_y_long = v     - SHOULDER_Y;
            wire signed [31:0] reach_x      = sx9(reach_x_long[8:0]);
            wire signed [31:0] reach_y      = sx9(reach_y_long[8:0]);
            wire signed [31:0] along_sum    = turn_cos * reach_x + turn_sin * reach_y;
            wire signed [31:0] down_sum     = turn_cos * reach_y - turn_sin * reach_x;
            wire signed [31:0] texel_x      = (along_sum >>> 5) - FLAT_X0;
            wire signed [31:0] texel_y      = (down_sum  >>> 5) - FLAT_Y0;
            wire               in_rom       = ENABLE_WINGS && hit
                                              && texel_x >= 32'sd0 && texel_x < 32'sd80
                                              && texel_y >= 32'sd0 && texel_y < 32'sd50;
            wire [2:0]         rom_texel;

            fp_wing_flat rom (
                .row    (texel_y[5:0]),
                .column (texel_x[6:0]),
                .texel  (rom_texel)
            );

            wire [2:0]         texel        = in_rom ? rom_texel : 3'd0;
            assign wing_opaque = texel != 3'd0;
            assign wing_color  = wing_flat_palette(texel);
        end else begin : wings
            // The pose: a beat is cut into eight parts, and a small table turns the part into
            // one of the five pictures in the order 2 3 4 3 2 1 0 1, so the wing goes through
            // all five and back again.
            //
            // The picture's corner is at (8, -64) in bird space.  One texel covers 2 x 2
            // bird-space pixels on the middle plane and 4 x 4 on the far one, so the texel's
            // column and row are the distances from the corner shifted right by 1 or by 2.
            wire [8:0]         pose_sum     = {1'b0, flap_phase} + 9'd16;
            wire [2:0]         pose         = wing_pose(pose_sum[7:5]);
            wire signed [31:0] texel_x      = (abs_u - 32'sd8)  >>> WING_SHIFT;
            wire signed [31:0] texel_y      = (v     + 32'sd64) >>> WING_SHIFT;
            wire               in_rom       = ENABLE_WINGS && hit
                                              && texel_x >= 32'sd0 && texel_x < WING_COLUMNS
                                              && texel_y >= 32'sd0 && texel_y < WING_ROWS;
            wire [1:0]         rom_texel;

            if (PLANE == 1) begin : far
                fp_wing_rom_far rom (
                    .pose   ( pose         ),
                    .row    ( texel_y[5:0] ),
                    .column ( texel_x[5:0] ),
                    .texel  ( rom_texel    )
                );
            end else begin : middle
                fp_wing_rom rom (
                    .pose   ( pose         ),
                    .row    ( texel_y[5:0] ),
                    .column ( texel_x[5:0] ),
                    .texel  ( rom_texel    )
                );
            end

            wire [1:0]         texel        = in_rom ? rom_texel : 2'd0;
            assign wing_opaque = texel != 2'd0;
            assign wing_color  = wing_palette(texel);
        end
    endgenerate

    // ==============================================================================================
    // The pyramid: its outline
    // ==============================================================================================
    //
    // The pyramid is seen from a little above, rocking from side to side.  What shows is two
    // faces that meet in a ridge: four corners (the tip, and the left, front and right corners of
    // the base) joined by five edges.
    //
    //                    tip (0, -35)
    //                    /|\
    //                   / | \            tip-left, tip-front (the ridge) and tip-right edges
    //                  /  |  \           go down from the tip
    //            left *   |   * right
    //                  \  |  /           the bottom edge goes from left to front
    //                   \ | /            and from front to right
    //                    \|/
    //                   front
    //
    // A 32-entry table, one entry per step of the spin, holds the three base corners and the
    // slope of each edge with six fraction bits: for the edges from the tip, how far x moves per
    // row; for the two bottom edges, how far y moves per column.  It also says whether the left
    // face is the wide one at this step.
    wire signed [31:0] left_x;
    wire signed [31:0] left_y;
    wire signed [31:0] front_x;
    wire signed [31:0] front_y;
    wire signed [31:0] right_x;
    wire signed [31:0] right_y;
    wire signed [31:0] slope_tip_left;
    wire signed [31:0] slope_tip_front;
    wire signed [31:0] slope_tip_right;
    wire signed [31:0] slope_bottom_left;
    wire signed [31:0] slope_bottom_right;
    wire               wide_face;

    fp_crystal_rom crystal_rom (
        .step ( spin_phase[7:3]    ),
        .lx   ( left_x             ),
        .ly   ( left_y             ),
        .mx   ( front_x            ),
        .my   ( front_y            ),
        .rx   ( right_x            ),
        .ry   ( right_y            ),
        .s_tl ( slope_tip_left     ),
        .s_tf ( slope_tip_front    ),
        .s_tr ( slope_tip_right    ),
        .s_bl ( slope_bottom_left  ),
        .s_br ( slope_bottom_right ),
        .wide ( wide_face          )
    );

    // Clamp a distance to 0..127, so that the edge multipliers below stay 8 bits by 7.
    function automatic signed [31:0] clamp7(input signed [31:0] value);
        clamp7 = value[31] ? 32'sd0 : (value > 32'sd127) ? 32'sd127 : value;
    endfunction

    // Where is each edge on this pixel's row or column?  One multiply per edge:
    //
    //   the three edges from the tip   x = slope x (rows below the tip)
    //   the bottom edge                y = (y of the corner it starts from)
    //                                      + slope x (columns from that corner)
    //
    // The bottom edge has two pieces.  Left of the front corner the pixel is over the piece that
    // starts at the left corner, otherwise over the one that starts at the front corner; the
    // slope and the starting corner are chosen first, so one multiplier serves both.
    wire signed [31:0] below_tip      = v - TIP_Y;                         // rows below the tip
    wire signed [31:0] rows_down      = clamp7(below_tip);
    wire signed [31:0] from_left      = u - left_x;
    wire signed [31:0] from_front     = u - front_x;
    wire               left_of_front  = u < front_x;
    wire signed [31:0] along          = clamp7(left_of_front ? from_left : from_front);
    wire signed [31:0] product_tl     = slope_tip_left  * rows_down;
    wire signed [31:0] product_tf     = slope_tip_front * rows_down;
    wire signed [31:0] product_tr     = slope_tip_right * rows_down;
    wire signed [31:0] product_bottom = (left_of_front ? slope_bottom_left : slope_bottom_right) * along;
    wire signed [31:0] edge_tl        = product_tl >>> 6;                  // x of the tip-left edge on this row
    wire signed [31:0] edge_tf        = product_tf >>> 6;                  // x of the ridge on this row
    wire signed [31:0] edge_tr        = product_tr >>> 6;                  // x of the tip-right edge on this row
    wire signed [31:0] edge_bottom    = (left_of_front ? left_y : front_y) + (product_bottom >>> 6);

    // The pixel is in the pyramid if it is below the tip, between the two outer edges and above
    // the bottom edge.  The same test with every limit moved out by 2 pixels gives a slightly
    // larger shape: the ring between the two is the dark ink line around the pyramid.  The ridge
    // divides the left face from the right.
    wire               on_left_side   = u < edge_tf;
    wire               in_pyramid     = ENABLE_PYRAMID && hit && !wings_only
                                        && below_tip >= 32'sd0
                                        && u >= edge_tl
                                        && u <= edge_tr
                                        && v <= edge_bottom;
    wire               outline        = ENABLE_PYRAMID && hit && !wings_only
                                        && below_tip >= -32'sd2
                                        && u >= edge_tl - 32'sd2
                                        && u <= edge_tr + 32'sd2
                                        && v <= edge_bottom + 32'sd2;
    wire               left_face      = in_pyramid &&  on_left_side;
    wire               right_face     = in_pyramid && !on_left_side;

    // ==============================================================================================
    // The pyramid: its faces
    // ==============================================================================================
    //
    // Each face has a gradient of eight colors across it.
    //
    //   left face    by the distance from the left corner: a quarter of it, or three sixteenths
    //                when the face is wide, so the eight steps always span the face.  3 x is
    //                the distance plus twice the distance.
    //   right face   by how far the pixel is to the right of the front corner plus how far
    //                down it is (so the bands run diagonally), an eighth of that.
    //
    // Both stop at step 7 (and the right one at 0).  The four rows above the bottom edge are a
    // bright rim instead.
    wire signed [31:0] across_clamped = clamp7(from_left);
    wire [7:0]         across_left    = across_clamped[7:0];
    wire [9:0]         across_left_3  = {2'b0, across_left} + {1'b0, across_left, 1'b0};
    wire [5:0]         left_ramp      = wide_face ? across_left_3[9:4] : across_left[7:2];
    wire [2:0]         left_step      = (left_ramp > 6'd7) ? 3'd7 : left_ramp[2:0];
    wire signed [31:0] right_ramp     = (from_front + v + 32'sd14) >>> 3;
    wire [2:0]         right_step     = right_ramp[31]        ? 3'd0 :
                                        (right_ramp > 32'sd7) ? 3'd7 :
                                                                right_ramp[2:0];
    wire               rim            = v > edge_bottom - 32'sd4;

    // The light inside, on the left face: a white ray comes in from the left and rises to the
    // middle of the pyramid, the point (0, -2).  It is the line y = -2 + (5/16) x (distance left
    // of the center line), three pixels thick: white on the line, pale blue one pixel above and
    // below.  5 x is the distance plus four times the distance.
    wire signed [31:0] tip_clamped    = clamp7(-u);
    wire [7:0]         left_of_tip    = tip_clamped[7:0];                  // distance left of the center line
    wire [9:0]         ray_drop       = {2'b0, left_of_tip} + {left_of_tip, 2'b0};
    wire signed [31:0] ray_y          = -32'sd2 + s32({26'd0, ray_drop[9:4]});
    wire signed [31:0] ray_miss       = v - ray_y;                         // rows from the ray's line
    wire               ray            = ENABLE_INSIDE && left_face && u <= 32'sd0
                                        && ray_miss >= -32'sd1 && ray_miss <= 32'sd1;

    // The light inside, on the right face: the ray leaves the same point as a fan of eight
    // colors.  The fan is cut by nine lines through (0, -2) with slopes -3/16, -2/16 ... 5/16;
    // the band a pixel is in is the number of those lines it lies on or below, less one.  "On or
    // below the line of slope m/16" is 16 (v + 2) >= m u, so no division: 16 x is a shift, and
    // the multiples of u up to 5 are shifts and adds.  Counts of 1 to 8 are the eight bands;
    // 0 is above the fan and 9 below it.
    wire signed [31:0] rise           = (v + 32'sd2) <<< 4;
    wire signed [31:0] u_1            = u;
    wire signed [31:0] u_2            = u <<< 1;
    wire signed [31:0] u_3            = u_1 + u_2;
    wire signed [31:0] u_4            = u <<< 2;
    wire signed [31:0] u_5            = u_4 + u_1;
    wire [3:0]         band_count     = {3'b0, rise >= -u_3}   + {3'b0, rise >= -u_2}
                                        + {3'b0, rise >= -u_1} + {3'b0, rise >= 32'sd0}
                                        + {3'b0, rise >= u_1}  + {3'b0, rise >= u_2}
                                        + {3'b0, rise >= u_3}  + {3'b0, rise >= u_4}
                                        + {3'b0, rise >= u_5};
    wire               rainbow        = ENABLE_INSIDE && right_face && u > 32'sd0
                                        && band_count >= 4'd1 && band_count <= 4'd8;
    wire [3:0]         band           = band_count - 4'd1;

    // The color of each face, first match first:
    //
    //   the light inside (the ray's white line and its pale edges; the spectrum's bands)
    //   a pale sliver within 4 pixels of the outer edge, on the upper part of the face
    //   the bright rim along the bottom
    //   the gradient
    wire [17:0]        ray_shade      = (ray_miss == 32'sd0) ? C_FFFFFF : C_8EECFF;
    wire [17:0]        left_shade     = ray                                     ? ray_shade :
                                        (u - edge_tl <= 32'sd4 && v < -32'sd12) ? C_D0F6FF  :
                                        rim                                     ? C_39D8F4  :
                                                                                  left_gradient(left_step);
    wire [17:0]        right_shade    = rainbow                                 ? spectrum(band[2:0]) :
                                        (edge_tr - u <= 32'sd4 && v < -32'sd6)  ? C_C9A0EE            :
                                        rim                                     ? C_E884F0            :
                                                                                  right_gradient(right_step);

    // Bright lines along all four edges, over the faces: a pixel within EDGE_REACH of an edge
    // (on it, for the near plane) is nearly white, tinted cyan on the left face and pink on
    // the right.
    function automatic close_to(input signed [31:0] difference, input signed [31:0] reach);
        close_to = difference >= -reach && difference <= reach;
    endfunction

    wire               near_edge      = close_to(u - edge_tl, EDGE_REACH)
                                        || close_to(u - edge_tf, EDGE_REACH)
                                        || close_to(u - edge_tr, EDGE_REACH)
                                        || close_to(v - edge_bottom, EDGE_REACH);
    wire [17:0]        crystal        = (in_pyramid && near_edge) ? (on_left_side ? C_CEFFFF : C_FFE1FF) :
                                        on_left_side              ? left_shade :
                                                                    right_shade;

    // The pixel's paint.  The pyramid lies over the wings: inside the outline it is the crystal,
    // in the ring around it the dark ink; everywhere else the wing, if there is one.
    wire               opaque_now     = wing_opaque || outline;
    wire [17:0]        paint_now      = outline ? (in_pyramid ? crystal : C_0A0925) : wing_color;

    // ==============================================================================================
    // Glints
    // ==============================================================================================
    //
    // Two glints of white light are added on top of the picture, and may spill outside the
    // pyramid: a sparkle on the tip that flares now and then, and a small steady one in the
    // middle of the pyramid where the ray meets the spectrum.

    function automatic signed [31:0] magnitude(input signed [31:0] value);
        magnitude = value[31] ? -value : value;
    endfunction

    // A small four-point glint, one pixel thick, about (0, 0) of (du, dv): the horizontal arm
    // reaches 'arm' pixels each way, the vertical arm a little farther (arm + arm / 4 + 1).
    function automatic plus(input signed [31:0] du, input signed [31:0] dv, input [4:0] arm);
        plus = (dv == 32'sd0 && magnitude(du) <= s32({27'd0, arm}))
            || (du == 32'sd0 && magnitude(dv) <= s32({27'd0, arm}) + s32({29'd0, arm[4:2]}) + 32'sd1);
    endfunction

    wire signed [31:0] from_tip_y     = v - TIP_Y;                         // rows from the tip, (0, -35)
    wire signed [31:0] from_heart_y   = v + 32'sd2;                        // rows from the middle, (0, -2)
    wire               glint          = ENABLE_GLINTS && hit && !wings_only
                                        && (plus(u, from_tip_y, tip_arm) || plus(u, from_heart_y, 5'd2));

    // ==============================================================================================
    // The second pipeline stage: the outputs
    // ==============================================================================================
    always @(posedge clk) begin
        opaque <= opaque_now;
        paint  <= paint_now;
        light  <= glint ? C_FFFFFF : 18'd0;
    end

endmodule

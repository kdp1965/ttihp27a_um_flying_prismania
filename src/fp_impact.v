/*
 * The light engine: everything that radiates from a struck prism.
 *
 *   - the incoming white ray (before the hit a streak running in, afterwards a fading line)
 *   - the spray: eight spectral bands in a wedge with brighter streaks along it
 *   - glows and four-point flares on the prism
 *   - sparks
 *   - the starburst: 64 turning spokes, eight expanding rings, a glow, and 256 particles
 *     rushing outward in perspective
 *
 * Every effect is described in polar coordinates around the prism, so one rectangular-to-polar
 * converter serves them all.  Radial distances are handled as logarithms (1/32 octave), which
 * turns "distance from an axis" and "perspective motion" into additions.
 *
 * Brightness is a 4-bit level: 0 is full, each step about 0.71 times dimmer, 12 and above is
 * off.  Fading a light is adding to its level, and a color is dimmed with a shift, so there is
 * no multiplier between a light and the screen.  All white light shares one level: the
 * brightest white source at a pixel wins.
 *
 * Apart from the converter's two pipeline stages nothing here is stored.  What changes with
 * time arrives as the per-frame inputs from the event sequencer (fp_sequencer.v; see
 * sequencer_outputs() in model/prismania.py for their meaning), and what looks random comes from
 * a hash of where the pixel is and of the event's seed, which gives the same answer every
 * time it is asked.
 *
 * Output: the color to add, saturated at 63 per channel, two clocks after the pixel goes in
 * (the converter is two pipeline stages).
 * Signed values are 32 bits wide (see fp_signed.vh).
 * Matches impact_pixels() in model/prismania.py bit for bit.
 */
`default_nettype none

module fp_impact #(
    // Each effect can be left out, to measure what it costs.
    parameter ENABLE_RAY       = 1,
    parameter ENABLE_FAN       = 1,
    parameter ENABLE_GLOWS     = 1,
    parameter ENABLE_FLARES    = 1,
    parameter ENABLE_SPARKS    = 1,
    parameter ENABLE_SPOKES    = 1,
    parameter ENABLE_RINGS     = 1,
    parameter ENABLE_PARTICLES = 1,
    parameter SPOKE_SETS       = 1,         // 64 spokes each (1 or 2)
    parameter PARTICLE_SETS    = 1          // 256 particles each (1 or 2)
) (
    input  wire        clk,
    input  wire [9:0]  pixel_x,             // the pixel entering the pipeline
    input  wire [8:0]  pixel_y,
    input  wire [9:0]  late_x,              // the same pixel two clocks later, when its light comes out
    input  wire [8:0]  late_y,
    input  wire        tilt,                // the view from a slant: the converter is given twice the vertical distance
    // ---- per-frame setup
    input  wire [9:0]  center_x,            // the struck prism
    input  wire [8:0]  center_y,
    input  wire [15:0] seed,                // makes every event's random details different
    input  wire [10:0] frame,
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
    // ---- result
    output wire [17:0] light,
    output wire [11:0] polar_theta,         // this pixel's angle around the center, 4096 per turn (for the player's tunnel)
    output wire [10:0] polar_log            // 128 * log2 of its distance from the center
);
`include "fp_signed.vh"
`include "fp_levels.vh"
`include "fp_hash.vh"
`include "fp_colors.vh"
`include "fp_impact_tables.vh"

    // ==============================================================================================
    // Polar coordinates around the prism
    // ==============================================================================================
    //
    // Every effect below asks the same two questions about a pixel: how far is it from the struck
    // prism, and in which direction?  fp_polar answers both:
    //
    //   radius   the distance in pixels, 0 .. 800
    //   theta    the direction, 4096 to the turn, clockwise on screen from "straight right"
    //
    // The converter takes two clocks.  What follows it works on the pixel as it comes out, so
    // the offsets it needs besides radius and angle (dx and dy, for the flares) are formed again
    // from the late position, which is the same pixel two clocks on.

    wire signed [31:0] early_dx = s32({pixel_x}) - s32({center_x});     // into the converter
    wire signed [31:0] early_dy = s32({pixel_y}) - s32({center_y});
    wire signed [31:0] dx       = s32({late_x})  - s32({center_x});     // in step with its output
    wire signed [31:0] dy       = s32({late_y})  - s32({center_y});

    wire [9:0]         radius;
    wire [11:0]        theta;

    fp_polar polar (
        .clk    ( clk            ),
        .dx     ( early_dx[10:0] ),
        // Tilted, a circle about the center comes out an ellipse half as tall as it is wide.
        // (The line is nine bits here and the center's is under 480, so twice the distance
        // still fits the converter's eleven.  The flares below go by dx and dy and stay round.)
        .dy     ( tilt ? {early_dy[9:0], 1'b0} : early_dy[10:0] ),
        .radius ( radius                                        ),
        .theta  ( theta                                         )
    );

    // The radius as a logarithm.  log128() is 128 times the base-2 logarithm (a leading-one
    // detector for the whole octaves and a 128-entry table for the fraction), so one unit is
    // 1/128 of an octave: fine enough to draw thin rings.  Everything else uses 1/32 of an
    // octave, which is the same number without its low two bits.
    //
    // In logarithms a ratio of two distances is a difference, and "is this pixel within a tenth
    // of the way to the edge?" needs no divider.

    wire [10:0]        log_fine          = log128(radius);              // 1/128 octave

    assign polar_theta = theta;
    assign polar_log   = log_fine;
    wire [8:0]         log_radius        = log_fine[10:2];              // 1/32 octave
    wire signed [31:0] log_radius_signed = {2'b0, log_radius};

    // How far is a pixel from a line that runs straight out of the prism (an "axis")?  For the
    // small angles that matter it is
    //
    //     radius * (angle between the pixel and the axis, in radians)
    //
    // and in logarithms that product is a sum: the log of the radius, plus the log of the angle
    // in angle units (log32: 32 per octave), minus the log of the angle units in one radian
    // (LOG_UNITS_PER_PIXEL, a constant).  The result is 32 * log2 of the distance in pixels:
    // 0 is one pixel off the axis, 32 is two pixels, -32 is half a pixel.
    //
    // A pixel exactly on the axis is at distance 0, whose logarithm does not exist; -64 (a
    // quarter of a pixel) stands in for it, and passes every "is it close enough" test.
    function automatic signed [31:0] log_across(input signed [31:0] log_r, input [11:0] offset_size);
        log_across = (offset_size == 12'd0) ? -32'sd64
                                            : log_r + s32({log32(offset_size)}) - LOG_UNITS_PER_PIXEL;
    endfunction

    // ==============================================================================================
    // The incoming ray
    // ==============================================================================================
    //
    // A white line along the direction ray_angle, from ray_head pixels out to ray_head +
    // ray_length.  Before the hit the sequencer brings ray_head in toward the prism, so the
    // streak runs in; afterwards it fades the line with ray_level.
    //
    // Across its width the ray is three nested bands, each a limit on log_across:
    //
    //   core   white                    under about 0.8 pixel from the axis
    //   mid    pale blue                under about 1.8 pixels
    //   halo   blue, fading outward     under about 5.7 pixels
    //
    // Along its length the ray tapers: it is divided into quarters, and each quarter further
    // from the head subtracts more (ray_taper: 0, 13, 32, 64) from the core's and the mid's
    // limit, which narrows them to about 3/4, 1/2 and 1/4 of the width.

    // The angle between the pixel and the ray, signed, and its size.
    wire signed [31:0] ray_offset      = sx12(theta - ray_angle);       // wraps to -2048..2047
    wire signed [31:0] ray_offset_wide = ray_offset[31] ? -ray_offset : ray_offset;
    wire [11:0]        ray_offset_size = ray_offset_wide[11:0];

    // The distance from the ray's axis, as a logarithm.  At the prism itself the radius is 0
    // and so is the distance.
    wire signed [31:0] ray_log_perp    = (radius == 10'd0) ? -32'sd64
                                                           : log_across(log_radius_signed, ray_offset_size);

    // How far behind the head this pixel is, and which quarter of the length that falls in.
    // The quarter boundaries are shifts of the length: 1/4, 1/2, and their sum for 3/4.
    wire signed [31:0] ray_along       = s32({radius}) - s32({ray_head});
    wire signed [31:0] ray_quarter_1   = {4'b0, ray_length[9:2]};
    wire signed [31:0] ray_quarter_2   = {3'b0, ray_length[9:1]};
    wire signed [31:0] ray_quarter_3   = ray_quarter_1 + ray_quarter_2;
    wire signed [31:0] ray_quarter_4   = {2'b0, ray_length};
    wire [1:0]         ray_quarter     = (ray_along >= ray_quarter_1)
                                       + (ray_along >= ray_quarter_2)
                                       + (ray_along >= ray_quarter_3);
    wire signed [31:0] ray_taper_now   = {4'b0, ray_taper(ray_quarter)};    // the tail is thinner

    // On the ray: between the head and the tail, and on the side of the prism the ray comes
    // from (within a quarter turn of its direction; the distance formula holds for small
    // angles only).
    wire               on_ray          = ENABLE_RAY
                                      && ray_along >= 32'sd0
                                      && ray_along < ray_quarter_4
                                      && ray_offset_size < 12'd1024;
    wire               ray_core        = on_ray && ray_log_perp < -32'sd8  - ray_taper_now;
    wire               ray_mid         = on_ray && ray_log_perp <  32'sd26 - ray_taper_now;
    wire               ray_halo        = on_ray && ray_log_perp <  32'sd80;

    // The halo dims toward its edge: a step every eight log units, from the edge inward,
    // limited to the table's 0..5 (0 is off).
    wire signed [31:0] ray_halo_ramp   = (32'sd84 - ray_log_perp) >>> 3;
    wire [2:0]         ray_halo_step   = ray_halo_ramp[31]         ? 3'd0 :
                                         (ray_halo_ramp > 32'sd5)  ? 3'd5 :
                                                                     ray_halo_ramp[2:0];

    // What the ray gives this pixel: white in the core, and a color (the mid's pale blue one
    // step under the ray's level, or the halo's blue) everywhere on it.
    wire [3:0]         ray_white_level = ray_core ? ray_level : OFF;
    wire [17:0]        ray_color       = ray_mid ? C_A4D6FF : C_619BFF;
    wire [3:0]         ray_color_level = ray_mid  ? add_levels(ray_level, 4'd1) :
                                         ray_halo ? add_levels(ray_halo_level(ray_halo_step), ray_level) :
                                                    OFF;

    // ==============================================================================================
    // The spray
    // ==============================================================================================
    //
    // Beyond the prism the light leaves as a wedge of color: fan_half angle units to each side of
    // the direction fan_angle, and as long as fan_log_length (a log radius).  Across the wedge it
    // is eight bands of the spectrum; along it, it dims toward the far end and carries brighter
    // streaks.

    // The angle from the spray's center line.  Mirroring it turns the order of the colors over,
    // which the sequencer asks for according to the direction the light travels.
    wire signed [31:0] fan_offset           = sx12(theta - fan_angle);
    wire signed [31:0] fan_phi              = fan_mirror ? -fan_offset : fan_offset;
    wire signed [31:0] fan_phi_wide         = fan_phi[31] ? -fan_phi : fan_phi;
    wire [12:0]        fan_phi_size         = fan_phi_wide[12:0];

    // The position across the wedge, 0..63 from one edge to the other.  That is the angle from
    // the edge divided by the wedge's whole angle, and the divide is a multiply by a reciprocal
    // the sequencer supplies (fan_inverse = 16384 / fan_half):
    //
    //     (angle from the edge) * (16384 / fan_half) / 512  =  32 * (angle from the edge) / fan_half
    //
    // The top three bits of the position pick one of the eight colors.
    wire signed [31:0] fan_from_edge        = fan_phi + s32({fan_half});
    wire [16:0]        fan_position_product = fan_from_edge[8:0] * fan_inverse;
    wire [5:0]         fan_position         = fan_position_product[14:9];

    // Inside the wedge: between its two edges, and nearer the prism than its end.
    wire               in_wedge             = ENABLE_FAN
                                           && fan_phi_size < {4'b0, fan_half}
                                           && log_radius < fan_log_length;

    // How far short of the wedge's end this pixel is, in log units, and from that the dimming
    // toward the end (a table over every two units; at 31 and beyond, near the prism, it is full
    // brightness).
    wire signed [31:0] fan_back             = s32({fan_log_length}) - log_radius_signed;
    wire signed [31:0] fan_back_half        = fan_back >>> 1;
    wire [4:0]         fan_fall_index       = fan_back_half[31]        ? 5'd0  :
                                              (fan_back_half > 32'sd31) ? 5'd31 :
                                                                          fan_back_half[4:0];

    // The streaks.  Each of the 64 positions across the wedge is a lane running out from the
    // prism, and a hash of the lane number and the event's seed decides what is in it:
    //
    //   bits  4:0    where the streak ends, 0..93 log units short of the wedge's end (times 3)
    //   bits 10:5    how long it is, 12..75 log units
    //   bits 12:11   no streak in this lane when both are 0 (one lane in four)
    //   bit  13      this streak blinks: dark for four frames in every eight
    //
    // On a streak the spray is at its level; off it, one step dimmer.
    wire [15:0]        fan_hash             = hash16({10'd0, fan_position}, seed);
    wire signed [31:0] fan_tail             = {4'b0, fan_hash[4:0] * 7'd3};
    wire signed [31:0] fan_span             = 32'sd12 + s32({fan_hash[10:5]});
    wire               fan_blink            = fan_hash[13] && frame[2];
    wire               fan_streak_on        = fan_hash[12:11] != 2'd0
                                           && fan_back >= fan_tail
                                           && fan_back < fan_tail + fan_span
                                           && !fan_blink;

    // The spray's level here: the dimming toward the end, the sequencer's fade, and the streak.
    wire [3:0]         fan_color_level      = !in_wedge ? OFF :
        add_levels(add_levels(fan_level_rom(fan_fall_index), fan_level), fan_streak_on ? 4'd0 : 4'd1);

    // ==============================================================================================
    // Glows
    // ==============================================================================================
    //
    // A glow is a soft disc around the prism: brightest at the center, gone at its edge.  How
    // bright depends only on the ratio of the pixel's radius to the glow's, and in logarithms
    // that ratio is a subtraction: log_size - log_r, which is positive inside the disc and grows
    // toward the center.  A table gives the dimming for every four units of it (47 and beyond,
    // near the center, is the brightest), and the glow's own level is added.
    function automatic [3:0] glow_level(input signed [31:0] log_r, input [8:0] log_size, input [3:0] level);
        reg signed [31:0] inside_by;
        reg [5:0]         index;
        begin
            inside_by  = s32({log_size}) - log_r;
            index      = (inside_by[10:2] > 9'd47) ? 6'd47 : inside_by[7:2];
            glow_level = (!ENABLE_GLOWS || inside_by <= 32'sd0) ? OFF
                                                                : add_levels(glow_level_rom(index), level);
        end
    endfunction

    // Two colored glows on the prism (a blue one and a pink one), whose sizes and levels the
    // sequencer animates.
    wire [3:0] glow0_now        = glow_level(log_radius_signed, glow0_log, glow0_level);
    wire [3:0] glow1_now        = glow_level(log_radius_signed, glow1_log, glow1_level);

    // The starburst's one big glow, of a fixed size: pale blue in its inner half (more than 32
    // log units, one octave, inside the edge), pink outside.
    wire [3:0] burst_glow_now   = glow_level(log_radius_signed, BURST_GLOW_LOG, burst_glow_level);
    wire       burst_glow_inner = s32({BURST_GLOW_LOG}) - log_radius_signed > 32'sd32;

    // Two white glows: the flash on the prism, and the starburst's.
    wire [3:0] glow_white_level = brighter(glow_level(log_radius_signed, white_glow_log, white_glow_level),
                                           glow_level(log_radius_signed, BURST_WHITE_LOG, burst_white_level));

    // ==============================================================================================
    // Four-point flares
    // ==============================================================================================
    //
    // A flare is a star with thin arms.  One arm pair is the diamond
    //
    //     |dx| + 7 |dy|  <  reach
    //
    // which reaches 'reach' pixels left and right but only a seventh of that up and down.  The
    // upright pair is the same with the parts exchanged (and 9 for 7, so it is a little thinner),
    // and the two diagonal pairs are the same again on the coordinates |dx + dy| and |dx - dy|,
    // which are the picture turned an eighth of a turn.
    //
    // Times 7 is times 8 minus once, and times 9 is times 8 plus once: a shift and an add.
    //
    // These use dx and dy and not the radius and angle; they are the reason for the late position.

    wire signed [31:0] abs_dx_wide   = dx[31] ? -dx : dx;
    wire signed [31:0] abs_dy_wide   = dy[31] ? -dy : dy;
    wire [10:0]        abs_dx        = abs_dx_wide[10:0];
    wire [10:0]        abs_dy        = abs_dy_wide[10:0];

    wire signed [31:0] diagonal_sum  = dx + dy;
    wire signed [31:0] diagonal_diff = dx - dy;
    wire signed [31:0] abs_sum_wide  = diagonal_sum[31]  ? -diagonal_sum  : diagonal_sum;
    wire signed [31:0] abs_diff_wide = diagonal_diff[31] ? -diagonal_diff : diagonal_diff;
    wire [11:0]        abs_sum       = abs_sum_wide[11:0];
    wire [11:0]        abs_diff      = abs_diff_wide[11:0];

    wire [15:0]        arm_wide      = abs_dx   + {abs_dy, 3'b0}   - abs_dy;      // x + 7 y: the level arms
    wire [15:0]        arm_tall      = abs_dy   + {abs_dx, 3'b0}   + abs_dx;      // y + 9 x: the upright arms
    wire [15:0]        arm_slash     = abs_sum  + {abs_diff, 3'b0} - abs_diff;    // one diagonal pair
    wire [15:0]        arm_backslash = abs_diff + {abs_sum, 3'b0}  - abs_sum;     // the other

    // Two flares, each with its own three reaches: the one of every hit, at flare_level, and the
    // starburst's, at burst_level.
    wire               flare1        = arm_wide      < flare_a
                                    || arm_tall      < flare_tall
                                    || arm_slash     < flare_b
                                    || arm_backslash < flare_b;
    wire               flare2        = arm_wide      < flare2_a
                                    || arm_tall      < flare2_tall
                                    || arm_slash     < flare2_b
                                    || arm_backslash < flare2_b;

    wire [3:0]         flare_white_level = !ENABLE_FLARES ? OFF :
                                           brighter(flare1 ? flare_level : OFF, flare2 ? burst_level : OFF);

    // ==============================================================================================
    // Sparks
    // ==============================================================================================
    //
    // The circle around the prism is cut into 128 bins of 32 angle units, and each bin may hold
    // one spark flying straight out along the bin's middle.  A hash of the bin number and the
    // event's seed gives the spark its character:
    //
    //   bits 1:0   how long it lives: 32, 43, 64 or 85 frames
    //   bits 7:6   how fast it flies: 1/8, 3/16, 1/4 or 3/8 of the sequencer's spark_travel
    //   bit  9     whether this bin has a spark at all (half of them do)

    wire [6:0]         spark_bin  = theta[11:5];
    wire [15:0]        spark_hash = hash16({9'd0, spark_bin}, seed ^ 16'h0051);
    wire [9:0]         spark_age  = {2'b0, age};

    // The spark's age as a fraction of its life, 0..127: the frame count times 4, 3, 2 or 1.5,
    // each a shift and an add.  At 128 the spark is over.
    wire [9:0]         spark_frac =
        (spark_hash[1:0] == 2'd0) ? {age, 2'b0} :                               // x 4:   lives 32 frames
        (spark_hash[1:0] == 2'd1) ? {spark_age[8:0], 1'b0} + spark_age :        // x 3:   43
        (spark_hash[1:0] == 2'd2) ? {spark_age[8:0], 1'b0} :                    // x 2:   64
                                    spark_age + {3'b0, age[7:1]};               // x 1.5: 85

    // How far out it is this frame.  The sequencer's spark_travel already follows the curve of a
    // spark that slows down; the spark's own speed is a fraction of it, again by shifts.
    wire [1:0]         spark_speed      = spark_hash[7:6];
    wire [10:0]        spark_travel_now =
        (spark_speed == 2'd0) ? {3'b0, spark_travel[10:3]} :                                    // 1/8
        (spark_speed == 2'd1) ? {3'b0, spark_travel[10:3]} + {4'b0, spark_travel[10:4]} :       // 3/16
        (spark_speed == 2'd2) ? {2'b0, spark_travel[10:2]} :                                    // 1/4
                                {2'b0, spark_travel[10:2]} + {3'b0, spark_travel[10:3]};        // 3/8
    wire signed [31:0] spark_reach      = {2'b0, spark_travel_now};
    wire signed [31:0] spark_radius     = {3'b0, radius};

    // The distance of this pixel from the middle of its bin, which is the spark's path.
    wire signed [31:0] spark_from_axis      = s32({theta[4:0]}) - 32'sd16;
    wire signed [31:0] spark_from_axis_wide = spark_from_axis[31] ? -spark_from_axis : spark_from_axis;
    wire [5:0]         spark_from_axis_size = spark_from_axis_wide[5:0];
    wire signed [31:0] spark_log_across     = log_across(log_radius_signed, {6'd0, spark_from_axis_size});

    // The spark is a short dash: the last 4 to 7 pixels of its travel (longer the faster it is),
    // within about 1.7 pixels of its path.  Its tip, the last 2 pixels within one pixel of the
    // path, is white.  It dims a step for every eighth of its life.
    wire               spark_alive = ENABLE_SPARKS && spark_on && spark_frac < 10'd128 && spark_hash[9];
    wire               spark_dot   = spark_alive
                                  && spark_radius <= spark_reach
                                  && spark_radius > spark_reach - 32'sd4 - s32({spark_speed})
                                  && spark_log_across < 32'sd24;
    wire               spark_core  = spark_dot
                                  && spark_radius > spark_reach - 32'sd2
                                  && spark_log_across < 32'sd0;
    wire [3:0]         spark_fade  = {1'b0, spark_frac[6:4]};

    wire [3:0]         spark_color_level = spark_dot  ? spark_fade : OFF;
    wire [3:0]         spark_white_level = spark_core ? spark_fade : OFF;

    // ==============================================================================================
    // The starburst's spokes
    // ==============================================================================================
    //
    // Sets of 64 spokes (SPOKE_SETS of them; a second set sits half a spoke round from the
    // first).  The whole wheel turns slowly: spoke_turn is subtracted from the pixel's angle.
    // A spoke owns a bin of 64 angle units and runs along the bin's middle, and a hash of the
    // bin number and the event's seed gives it its character:
    //
    //   bits 2:0     its half width, 3..45 angle units (most are thin, a few wide)
    //   bits 7:3     its length, 0.26 to 1.0 of the longest (2 log units a step, up to 62)
    //   bits 10:8    its brightness
    //   bits 12:11   a white line down its middle when both are 0 (one spoke in four)
    //
    // All the spokes grow together as the sequencer raises spoke_log_grow, the log radius the
    // longest reaches.

    wire [11:0] spoke_theta = theta - spoke_turn;
    wire [7:0]  spoke_color_level;          // 4 bits per set
    wire [7:0]  spoke_white_level;          // 4 bits per set
    wire [5:0]  spoke_tint;                 // 3 bits per set

    genvar set;
    generate
        for (set = 0; set < 2; set = set + 1) begin : spokes
            // The angle for this set, the spoke's bin and its hash.
            wire [11:0]        turned      = spoke_theta + (set ? 12'd32 : 12'd0);
            wire [5:0]         bin         = turned[11:6];
            wire [15:0]        hash        = hash16({10'd0, bin}, seed ^ (set ? 16'h1281 : 16'h1234));

            // The angle from the spoke's axis, the middle of the bin.
            wire signed [31:0] offset      = s32({turned[5:0]}) - 32'sd32;
            wire signed [31:0] offset_size = offset[31] ? -offset : offset;
            wire [7:0]         off_axis    = offset_size[7:0];

            // How far short of the spoke's tip this pixel is, in log units; from that the fade
            // toward the tip, a table over every two units (0 is off, 15 and beyond is full).
            wire signed [31:0] back        = s32({spoke_log_grow}) + s32({hash[7:3], 1'b0})
                                           - 32'sd62 - log_radius_signed;
            wire signed [31:0] back_half   = back >>> 1;
            wire [3:0]         fall_step   = back_half[31]         ? 4'd0  :
                                             (back_half > 32'sd15) ? 4'd15 :
                                                                     back_half[3:0];
            wire [3:0]         fall        = spoke_fall_level(fall_step);

            // On the spoke: within its half width, and short of its tip.
            wire               lit         = ENABLE_SPOKES
                                          && set < SPOKE_SETS
                                          && off_axis < {2'b0, spoke_half(hash[2:0])}
                                          && back > 32'sd0;

            // Neighboring spokes in pairs share a color of the spectrum.  The spoke's level is its
            // fade, its own brightness and the starburst's; the white line is within two angle
            // units of the axis.
            assign spoke_tint[set*3 +: 3]        = bin[3:1];
            assign spoke_color_level[set*4 +: 4] =
                lit ? add_levels(add_levels(fall, spoke_alpha_level(hash[10:8])), burst_level) : OFF;
            assign spoke_white_level[set*4 +: 4] =
                (lit && off_axis < 8'd2 && hash[12:11] == 2'd0) ? add_levels(fall, burst_level) : OFF;
        end
    endgenerate

    // ==============================================================================================
    // The starburst's expanding rings
    // ==============================================================================================
    //
    // Eight thin rings, each a fixed ratio larger than the one inside it.  In the fine logarithm
    // (1/128 octave) a fixed ratio is a fixed spacing: the rings are eight units apart (4.4 % in
    // radius) and two units wide, starting at ring_log, which the sequencer raises to make them
    // expand.  So the low three bits of "how far past the innermost ring" say whether the pixel
    // is on a ring, and the next three say which, and that picks its color.

    wire signed [31:0] ring_beyond      = s32({log_fine}) - s32({ring_log});
    wire               in_ring          = ENABLE_RINGS
                                       && ring_beyond >= 32'sd0
                                       && ring_beyond < 32'sd64
                                       && ring_beyond[2:0] < 3'd2;
    wire [2:0]         ring             = ring_beyond[5:3];
    wire [3:0]         ring_color_level = in_ring ? add_levels(burst_level, 4'd3) : OFF;

    // ==============================================================================================
    // The starburst's particles
    // ==============================================================================================
    //
    // Sets of 256 particles (PARTICLE_SETS of them; a second set sits half a bin round from the
    // first), one to a bin of 16 angle units, flying straight out as if toward the viewer: slow
    // near the center, ever faster and wider toward the edge of the screen.
    //
    // That is perspective.  With 'frac' the part of its life a particle has lived, 0..63 of 64,
    // its distance from the prism is
    //
    //     base * frac / (64 - frac)
    //
    // which would be a divide for every particle.  In logarithms it is an addition: the log of
    // the particle's base distance (107 plus seven bits of its hash, about 10 to 160 pixels) plus
    // a table of the log of frac / (64 - frac), called odds().  Comparing that with the log of
    // the pixel's radius places the pixel along the particle's path.
    //
    // A hash of the bin number and the event's seed gives the particle its character (hash2 is
    // the same bits turned round by five places, for more of them):
    //
    //   hash  bits 3:0     how late it starts, 0..28 frames
    //   hash  bits 5:4     how long it lives: 64, 43, 85 or 102 frames
    //   hash  bits 13:7    its base distance
    //   hash2 bits 3:0     the length of its streak (bits 3:1 once more in the second half of life)
    //   hash2 bits 6:4     its width
    //   hash2 bits 10:8    its color, with the bin number

    wire [7:0] particle_color_level;        // 4 bits per set
    wire [7:0] particle_white_level;        // 4 bits per set
    wire [5:0] particle_tint;               // 3 bits per set

    generate
        for (set = 0; set < 2; set = set + 1) begin : particles
            // The angle for this set (the seed turns the whole pattern, differently every event),
            // the particle's bin and its two hashes.
            wire [11:0]        turned         = theta + (set ? 12'd8 : 12'd0) + seed[14:3];
            wire [7:0]         bin            = turned[11:4];
            wire [15:0]        hash           = hash16({8'd0, bin}, seed ^ (set ? 16'h0B06 : 16'h0777));
            wire [15:0]        hash2          = {hash[10:0], hash[15:11]};

            // Frames since this particle started, and how far through its life that is: the
            // frame count times 1, 1.5, 0.75 or 0.625, by shifts.  64 is the end.
            wire signed [31:0] since          = s32({age}) - s32({particle_delay(hash[3:0])});
            wire signed [31:0] progress       =
                (hash[5:4] == 2'd0) ? since :                               // lives 64 frames
                (hash[5:4] == 2'd1) ? since + (since >>> 1) :               // 43
                (hash[5:4] == 2'd2) ? since - (since >>> 2) :               // 85
                                      (since >>> 1) + (since >>> 3);        // 102
            wire               alive          = ENABLE_PARTICLES
                                             && set < PARTICLE_SETS
                                             && particles_on
                                             && since > 32'sd0
                                             && progress < 32'sd64;
            wire [5:0]         frac           = progress[5:0];

            // How far behind the particle's head this pixel is, toward the prism, in log units
            // (the perspective formula above), and how long the streak behind the head is.
            wire signed [31:0] back           = 32'sd107 + s32({hash[13:7]}) + odds(frac) - log_radius_signed;
            wire signed [31:0] tail           = 32'sd3 + s32({hash2[3:0]})
                                              + (frac[5] ? s32({hash2[3:1]}) : 32'sd0);

            // The log of its half width, which grows through its life (about 0.8 to 5 pixels),
            // and the log of this pixel's distance from the particle's path, the bin's middle.
            wire signed [31:0] log_width      = particle_width(hash2[6:4]) + s32({frac[5:1]}) + 32'sd8;
            wire signed [31:0] from_axis      = s32({turned[3:0]}) - 32'sd8;
            wire signed [31:0] from_axis_wide = from_axis[31] ? -from_axis : from_axis;
            wire [4:0]         from_axis_size = from_axis_wide[4:0];
            wire signed [31:0] across         = log_across(log_radius_signed, {7'd0, from_axis_size});

            // It fades in at the start of its life and out at the end: the table is indexed by
            // the distance to the nearer end.
            wire [5:0]         to_end         = 6'd63 - frac;
            wire [3:0]         fade           = particle_fade((frac < to_end) ? frac[4:0] : to_end[4:0]);

            // The particle's body, and inside it a white core: the leading half of the streak,
            // much nearer the path (48 log units less: about a third of the width).
            wire               body           = alive && back >= 32'sd0 && back < tail && across < log_width;
            wire               core           = body && back < (tail >>> 1) && across < log_width - 32'sd48;

            assign particle_tint[set*3 +: 3]        = bin[2:0] + hash2[10:8];
            assign particle_color_level[set*4 +: 4] = body ? fade : OFF;
            assign particle_white_level[set*4 +: 4] = core ? fade : OFF;
        end
    endgenerate

    // ==============================================================================================
    // Adding it all up
    // ==============================================================================================

    // All the white light shares one level: the brightest source wins (the lowest level).
    wire [3:0] white_level =
        brighter(brighter(brighter(ray_white_level, glow_white_level),
                          brighter(flare_white_level, spark_white_level)),
                 brighter(brighter(spoke_white_level[3:0], spoke_white_level[7:4]),
                          brighter(particle_white_level[3:0], particle_white_level[7:4])));

    // The twelve sources are added (the white light, the ray's color, the spray, three glows, the
    // sparks, two sets of spokes, the rings and two sets of particles), each its color dimmed to
    // its level (at_level: a shift, and three quarters for an odd level).  The running total is
    // three 10-bit sums, {red, green, blue}: twelve times 63 fits in 10 bits, so nothing overflows
    // before the end.
    function automatic [29:0] add_term(input [29:0] total, input [17:0] term);
        add_term = {total[29:20] + {4'd0, term[17:12]},
                    total[19:10] + {4'd0, term[11:6]},
                    total[9:0]   + {4'd0, term[5:0]}};
    endfunction

    wire [29:0] total_0  = add_term(30'd0,    at_level(C_FFFFFF, white_level));
    wire [29:0] total_1  = add_term(total_0,  at_level(ray_color, ray_color_level));
    wire [29:0] total_2  = add_term(total_1,  at_level(spectrum(fan_position[5:3]), fan_color_level));
    wire [29:0] total_3  = add_term(total_2,  at_level(C_477CFF, glow0_now));
    wire [29:0] total_4  = add_term(total_3,  at_level(C_FFBEF7, glow1_now));
    wire [29:0] total_5  = add_term(total_4,  at_level(burst_glow_inner ? C_7ECAFF : C_F281CB, burst_glow_now));
    // (The sparks' color: its place in the spectrum is ANDed with 'spark_on', without which the
    // level is OFF and the color is not looked at.  The place comes straight from the polar
    // converter's register, and a table of constants addressed straight from a register has
    // that register moved to its 18 outputs by Yosys: see body_color() in fp_frame.v.)
    wire [29:0] total_6  = add_term(total_5,  at_level(spectrum(spark_bin[2:0] & {3{spark_on}}), spark_color_level));
    wire [29:0] total_7  = add_term(total_6,  at_level(spectrum(spoke_tint[2:0]), spoke_color_level[3:0]));
    wire [29:0] total_8  = add_term(total_7,  at_level(spectrum(spoke_tint[5:3]), spoke_color_level[7:4]));
    wire [29:0] total_9  = add_term(total_8,  at_level(spectrum(ring), ring_color_level));
    wire [29:0] total_10 = add_term(total_9,  at_level(spectrum(particle_tint[2:0]), particle_color_level[3:0]));
    wire [29:0] total    = add_term(total_10, at_level(spectrum(particle_tint[5:3]), particle_color_level[7:4]));

    // Each sum saturates at 63, the brightest a channel can be.
    assign light = {(total[29:20] > 10'd63) ? 6'd63 : total[25:20],
                    (total[19:10] > 10'd63) ? 6'd63 : total[15:10],
                    (total[9:0]   > 10'd63) ? 6'd63 : total[5:0]};

endmodule

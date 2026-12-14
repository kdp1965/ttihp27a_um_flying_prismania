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
 * The per-frame inputs come from the event sequencer (not written yet; see impact_setup() in
 * model/fancy.py for their meaning).  Output: the color to add, saturated at 63 per channel,
 * two clocks after the pixel goes in (the converter is two pipeline stages).
 * Signed values are 32 bits wide (see fp_signed.vh).
 * Matches impact_pixels() in model/fancy.py bit for bit.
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
    parameter SPOKE_SETS       = 1,        // 64 spokes each (1 or 2)
    parameter PARTICLE_SETS    = 1         // 256 particles each (1 or 2)
) (
    input  wire        clk,
    input  wire [9:0]  pixel_x,             // the pixel entering the pipeline
    input  wire [8:0]  pixel_y,
    input  wire [9:0]  late_x,              // the same pixel two clocks later, when its light comes out
    input  wire [8:0]  late_y,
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
    input  wire [8:0]  glow0_log, glow1_log, white_glow_log,      // log radius of each glow
    input  wire [3:0]  glow0_level, glow1_level, white_glow_level,
    input  wire [9:0]  flare_a, flare_tall, flare_b,      // reach of the flare's arms, pixels
    input  wire [3:0]  flare_level,
    input  wire        spark_on,
    input  wire [10:0] spark_travel,        // distance scale of the sparks this frame
    input  wire [3:0]  burst_level,         // 15 = no starburst
    input  wire [3:0]  burst_white_level, burst_glow_level,
    input  wire [11:0] spoke_turn,
    input  wire [8:0]  spoke_log_grow,
    input  wire [9:0]  flare2_a, flare2_tall, flare2_b,
    input  wire [10:0] ring_log,            // fine log of the innermost ring's radius
    input  wire        particles_on,
    // ---- result
    output wire [17:0] light
);
`include "fp_signed.vh"
`include "fp_levels.vh"
`include "fp_hash.vh"
`include "fp_colors.vh"
`include "fp_impact_tables.vh"

    // ------------------------------------------------------------------ polar coordinates
    // The converter takes two clocks.  What follows it works on the pixel as it comes out, so
    // the offsets it needs besides radius and angle are formed again from the late position.
    wire signed [31:0] early_dx = s32({pixel_x}) - s32({center_x});
    wire signed [31:0] early_dy = s32({pixel_y}) - s32({center_y});
    wire signed [31:0] dx = s32({late_x}) - s32({center_x});
    wire signed [31:0] dy = s32({late_y}) - s32({center_y});
    wire [9:0]  radius;
    wire [11:0] theta;
    fp_polar polar (.clk(clk), .dx(early_dx[10:0]), .dy(early_dy[10:0]), .radius(radius), .theta(theta));

    wire [10:0]        log_fine          = log128(radius);                // 1/128 octave
    wire [8:0]         log_radius        = log_fine[10:2];                // 1/32 octave
    wire signed [31:0] log_radius_signed = {2'b0, log_radius};

    // Log of the distance from a radial axis, given the angle offset from that axis.
    function automatic signed [31:0] log_across(input signed [31:0] log_r, input [11:0] offset_size);
        log_across = (offset_size == 12'd0) ? -32'sd64 : log_r + s32({log32(offset_size)}) - LOG_UNITS_PER_PIXEL;
    endfunction

    // ------------------------------------------------------------------ incoming ray
    wire signed [31:0] ray_offset      = sx12(theta - ray_angle);           // wraps to -2048..2047
    wire signed [31:0] ray_offset_wide = ray_offset[31] ? -ray_offset : ray_offset;
    wire [11:0]        ray_offset_size = ray_offset_wide[11:0];
    wire signed [31:0] ray_log_perp    = (radius == 10'd0) ? -32'sd64 : log_across(log_radius_signed, ray_offset_size);
    wire signed [31:0] ray_along       = s32({radius}) - s32({ray_head});
    wire signed [31:0] ray_quarter_1   = {4'b0, ray_length[9:2]};
    wire signed [31:0] ray_quarter_2   = {3'b0, ray_length[9:1]};
    wire signed [31:0] ray_quarter_3   = ray_quarter_1 + ray_quarter_2;
    wire signed [31:0] ray_quarter_4   = {2'b0, ray_length};
    wire [1:0]         ray_quarter     = (ray_along >= ray_quarter_1) + (ray_along >= ray_quarter_2) + (ray_along >= ray_quarter_3);
    wire signed [31:0] ray_taper_now   = {4'b0, ray_taper(ray_quarter)};    // the tail is thinner
    wire               on_ray          = ENABLE_RAY && ray_along >= 32'sd0 && ray_along < ray_quarter_4 && ray_offset_size < 12'd1024;
    wire               ray_core        = on_ray && ray_log_perp < -32'sd8  - ray_taper_now;
    wire               ray_mid         = on_ray && ray_log_perp <  32'sd26 - ray_taper_now;
    wire               ray_halo        = on_ray && ray_log_perp <  32'sd80;
    wire signed [31:0] ray_halo_ramp   = (32'sd84 - ray_log_perp) >>> 3;
    wire [2:0]         ray_halo_step   = ray_halo_ramp[31] ? 3'd0 : (ray_halo_ramp > 32'sd5) ? 3'd5 : ray_halo_ramp[2:0];
    wire [3:0]         ray_white_level = ray_core ? ray_level : OFF;
    wire [17:0]        ray_color       = ray_mid ? C_A4D6FF : C_619BFF;
    wire [3:0]         ray_color_level = ray_mid  ? add_levels(ray_level, 4'd1) :
                                         ray_halo ? add_levels(ray_halo_level(ray_halo_step), ray_level) : OFF;

    // ------------------------------------------------------------------ spray
    wire signed [31:0] fan_offset      = sx12(theta - fan_angle);
    wire signed [31:0] fan_phi         = fan_mirror ? -fan_offset : fan_offset;
    wire signed [31:0] fan_phi_wide    = fan_phi[31] ? -fan_phi : fan_phi;
    wire [12:0]        fan_phi_size    = fan_phi_wide[12:0];
    wire signed [31:0] fan_from_edge   = fan_phi + s32({fan_half});
    wire [16:0]        fan_position_product = fan_from_edge[8:0] * fan_inverse;
    wire [5:0]         fan_position    = fan_position_product[14:9];        // 0..63 across the wedge
    wire               in_wedge        = ENABLE_FAN && fan_phi_size < {4'b0, fan_half} && log_radius < fan_log_length;
    wire signed [31:0] fan_back        = s32({fan_log_length}) - log_radius_signed;
    wire signed [31:0] fan_back_half   = fan_back >>> 1;
    wire [4:0]         fan_fall_index  = fan_back_half[31] ? 5'd0 : (fan_back_half > 32'sd31) ? 5'd31 : fan_back_half[4:0];
    wire [15:0]        fan_hash        = hash16({10'd0, fan_position}, seed);
    wire signed [31:0] fan_tail        = {4'b0, fan_hash[4:0] * 7'd3};
    wire signed [31:0] fan_span        = 32'sd12 + s32({fan_hash[10:5]});
    wire               fan_blink       = fan_hash[13] && frame[2];
    wire               fan_streak_on   = fan_hash[12:11] != 2'd0 && fan_back >= fan_tail && fan_back < fan_tail + fan_span && !fan_blink;
    wire [3:0]         fan_color_level = !in_wedge ? OFF :
        add_levels(add_levels(fan_level_rom(fan_fall_index), fan_level), fan_streak_on ? 4'd0 : 4'd1);

    // ------------------------------------------------------------------ glows
    // A soft disc: its level from a table of (log of its radius - log of this radius).
    function automatic [3:0] glow_level(input signed [31:0] log_r, input [8:0] log_size, input [3:0] level);
        reg signed [31:0] inside_by;
        reg [5:0]         index;
        begin
            inside_by  = s32({log_size}) - log_r;
            index      = (inside_by[10:2] > 9'd47) ? 6'd47 : inside_by[7:2];
            glow_level = (!ENABLE_GLOWS || inside_by <= 32'sd0) ? OFF : add_levels(glow_level_rom(index), level);
        end
    endfunction
    wire [3:0] glow0_now       = glow_level(log_radius_signed, glow0_log, glow0_level);
    wire [3:0] glow1_now       = glow_level(log_radius_signed, glow1_log, glow1_level);
    // The starburst's one big glow: pale blue in its inner half, pink outside.
    wire [3:0] burst_glow_now  = glow_level(log_radius_signed, BURST_GLOW_LOG, burst_glow_level);
    wire       burst_glow_inner = s32({BURST_GLOW_LOG}) - log_radius_signed > 32'sd32;
    wire [3:0] glow_white_level = brighter(glow_level(log_radius_signed, white_glow_log, white_glow_level),
                                           glow_level(log_radius_signed, BURST_WHITE_LOG, burst_white_level));

    // ------------------------------------------------------------------ four-point flares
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
    wire [15:0]        arm_wide      = abs_dx   + {abs_dy, 3'b0}   - abs_dy;      // x + 7 y: a thin horizontal arm
    wire [15:0]        arm_tall      = abs_dy   + {abs_dx, 3'b0}   + abs_dx;      // y + 9 x: a thin vertical arm
    wire [15:0]        arm_slash     = abs_sum  + {abs_diff, 3'b0} - abs_diff;
    wire [15:0]        arm_backslash = abs_diff + {abs_sum, 3'b0}  - abs_sum;
    wire flare1 = arm_wide < flare_a  || arm_tall < flare_tall  || arm_slash < flare_b  || arm_backslash < flare_b;
    wire flare2 = arm_wide < flare2_a || arm_tall < flare2_tall || arm_slash < flare2_b || arm_backslash < flare2_b;
    wire [3:0] flare_white_level = !ENABLE_FLARES ? OFF : brighter(flare1 ? flare_level : OFF, flare2 ? burst_level : OFF);

    // ------------------------------------------------------------------ sparks
    wire [6:0]         spark_bin      = theta[11:5];                        // 128 bins around the prism
    wire [15:0]        spark_hash     = hash16({9'd0, spark_bin}, seed ^ 16'h0051);
    wire [9:0]         spark_age      = {2'b0, age};
    wire [9:0]         spark_frac     = (spark_hash[1:0] == 2'd0) ? {age, 2'b0} :                 // lives 32 frames
                                        (spark_hash[1:0] == 2'd1) ? {spark_age[8:0], 1'b0} + spark_age :   // 43
                                        (spark_hash[1:0] == 2'd2) ? {spark_age[8:0], 1'b0} :      // 64
                                                                    spark_age + {3'b0, age[7:1]}; // 85
    wire [1:0]         spark_speed    = spark_hash[7:6];
    wire [10:0]        spark_travel_now = (spark_speed == 2'd0) ? {3'b0, spark_travel[10:3]} :
                                          (spark_speed == 2'd1) ? {3'b0, spark_travel[10:3]} + {4'b0, spark_travel[10:4]} :
                                          (spark_speed == 2'd2) ? {2'b0, spark_travel[10:2]} :
                                                                  {2'b0, spark_travel[10:2]} + {3'b0, spark_travel[10:3]};
    wire signed [31:0] spark_reach    = {2'b0, spark_travel_now};
    wire signed [31:0] spark_radius   = {3'b0, radius};
    wire signed [31:0] spark_from_axis = s32({theta[4:0]}) - 32'sd16;
    wire signed [31:0] spark_from_axis_wide = spark_from_axis[31] ? -spark_from_axis : spark_from_axis;
    wire [5:0]         spark_from_axis_size = spark_from_axis_wide[5:0];
    wire signed [31:0] spark_log_across  = log_across(log_radius_signed, {6'd0, spark_from_axis_size});
    wire               spark_alive    = ENABLE_SPARKS && spark_on && spark_frac < 10'd128 && spark_hash[9];
    wire               spark_dot      = spark_alive && spark_radius <= spark_reach
                                     && spark_radius > spark_reach - 32'sd4 - s32({spark_speed})
                                     && spark_log_across < 32'sd24;
    wire               spark_core     = spark_dot && spark_radius > spark_reach - 32'sd2 && spark_log_across < 32'sd0;
    wire [3:0]         spark_fade     = {1'b0, spark_frac[6:4]};
    wire [3:0]         spark_color_level = spark_dot  ? spark_fade : OFF;
    wire [3:0]         spark_white_level = spark_core ? spark_fade : OFF;

    // ------------------------------------------------------------------ starburst spokes
    // Sets of 64 spokes (SPOKE_SETS, interleaved when there are two); each bin's hash picks width, length, brightness.
    wire [11:0] spoke_theta = theta - spoke_turn;
    wire [7:0]  spoke_color_level; // 4 bits per set
    wire [7:0]  spoke_white_level; // 4 bits per set
    wire [5:0]  spoke_tint;        // 3 bits per set
    genvar set;
    generate
        for (set = 0; set < 2; set = set + 1) begin : spokes
            wire [11:0]        turned   = spoke_theta + (set ? 12'd32 : 12'd0);
            wire [5:0]         bin      = turned[11:6];
            wire [15:0]        hash     = hash16({10'd0, bin}, seed ^ (set ? 16'h1281 : 16'h1234));
            wire signed [31:0] offset   = s32({turned[5:0]}) - 32'sd32;
            wire signed [31:0] offset_size = offset[31] ? -offset : offset;
            wire [7:0]         off_axis = offset_size[7:0];                 // angle units from the spoke's axis
            wire signed [31:0] back     = s32({spoke_log_grow}) + s32({hash[7:3], 1'b0}) - 32'sd62 - log_radius_signed;
            wire signed [31:0] back_half = back >>> 1;
            wire [3:0]         fall_step = back_half[31] ? 4'd0 : (back_half > 32'sd15) ? 4'd15 : back_half[3:0];
            wire [3:0]         fall     = spoke_fall_level(fall_step);         // fades toward the tip
            wire               lit      = ENABLE_SPOKES && set < SPOKE_SETS && off_axis < {2'b0, spoke_half(hash[2:0])} && back > 32'sd0;
            assign spoke_tint[set*3 +: 3]        = bin[3:1];
            assign spoke_color_level[set*4 +: 4] = lit ? add_levels(add_levels(fall, spoke_alpha_level(hash[10:8])), burst_level) : OFF;
            assign spoke_white_level[set*4 +: 4] = (lit && off_axis < 8'd2 && hash[12:11] == 2'd0) ? add_levels(fall, burst_level) : OFF;
        end
    endgenerate

    // ------------------------------------------------------------------ expanding rings
    // Eight rings spaced by a fixed ratio of radius: in logs, eight units apart, two units wide.
    wire signed [31:0] ring_beyond = s32({log_fine}) - s32({ring_log});   // 1/128 octave past the innermost ring
    wire        in_ring    = ENABLE_RINGS && ring_beyond >= 32'sd0 && ring_beyond < 32'sd64 && ring_beyond[2:0] < 3'd2;
    wire [2:0]  ring       = ring_beyond[5:3];
    wire [3:0]  ring_color_level = in_ring ? add_levels(burst_level, 4'd3) : OFF;

    // ------------------------------------------------------------------ starburst particles
    // One particle per angle bin and set.  Its distance is base * frac / (1 - frac), which in
    // logs is an addition; so is the width test across the bin.
    wire [7:0] particle_color_level; // 4 bits per set
    wire [7:0] particle_white_level; // 4 bits per set
    wire [5:0] particle_tint;        // 3 bits per set
    generate
        for (set = 0; set < 2; set = set + 1) begin : particles
            wire [11:0]        turned   = theta + (set ? 12'd8 : 12'd0) + seed[14:3];
            wire [7:0]         bin      = turned[11:4];                        // 256 bins
            wire [15:0]        hash     = hash16({8'd0, bin}, seed ^ (set ? 16'h0B06 : 16'h0777));
            wire [15:0]        hash2    = {hash[10:0], hash[15:11]};           // the same bits in another order
            wire signed [31:0]  since    = s32({age}) - s32({particle_delay(hash[3:0])});   // starts 0..28 frames late
            wire signed [31:0]  progress = (hash[5:4] == 2'd0) ? since :                       // lives 64 frames
                                          (hash[5:4] == 2'd1) ? since + (since >>> 1) :       // 43
                                          (hash[5:4] == 2'd2) ? since - (since >>> 2) :       // 85
                                                                (since >>> 1) + (since >>> 3); // 102
            wire               alive    = ENABLE_PARTICLES && set < PARTICLE_SETS && particles_on && since > 32'sd0 && progress < 32'sd64;
            wire [5:0]         frac     = progress[5:0];
            wire signed [31:0] back     = 32'sd107 + s32({hash[13:7]}) + odds(frac) - log_radius_signed;
            wire signed [31:0] tail     = 32'sd3 + s32({hash2[3:0]}) + (frac[5] ? s32({hash2[3:1]}) : 32'sd0);
            wire signed [31:0] log_width = particle_width(hash2[6:4]) + s32({frac[5:1]}) + 32'sd8;
            wire signed [31:0] from_axis = s32({turned[3:0]}) - 32'sd8;
            wire signed [31:0] from_axis_wide = from_axis[31] ? -from_axis : from_axis;
            wire [4:0]         from_axis_size = from_axis_wide[4:0];
            wire signed [31:0] across   = log_across(log_radius_signed, {7'd0, from_axis_size});
            wire [5:0]         to_end   = 6'd63 - frac;
            wire [3:0]         fade     = particle_fade((frac < to_end) ? frac[4:0] : to_end[4:0]);
            wire               body     = alive && back >= 32'sd0 && back < tail && across < log_width;
            wire               core     = body && back < (tail >>> 1) && across < log_width - 32'sd48;
            assign particle_tint[set*3 +: 3]        = bin[2:0] + hash2[10:8];
            assign particle_color_level[set*4 +: 4] = body ? fade : OFF;
            assign particle_white_level[set*4 +: 4] = core ? fade : OFF;
        end
    endgenerate

    // ------------------------------------------------------------------ add it all up
    // All white light: the brightest source wins.
    wire [3:0] white_level = brighter(brighter(brighter(ray_white_level, glow_white_level), brighter(flare_white_level, spark_white_level)),
                                      brighter(brighter(spoke_white_level[3:0], spoke_white_level[7:4]),
                                               brighter(particle_white_level[3:0], particle_white_level[7:4])));

    // Add the twelve sources.  The running total is three 10-bit sums, {red, green, blue}.
    function automatic [29:0] add_term(input [29:0] total, input [17:0] term);
        add_term = {total[29:20] + {4'd0, term[17:12]}, total[19:10] + {4'd0, term[11:6]}, total[9:0] + {4'd0, term[5:0]}};
    endfunction
    wire [29:0] total_0  = add_term(30'd0,    at_level(C_FFFFFF, white_level));
    wire [29:0] total_1  = add_term(total_0,  at_level(ray_color, ray_color_level));
    wire [29:0] total_2  = add_term(total_1,  at_level(spectrum(fan_position[5:3]), fan_color_level));
    wire [29:0] total_3  = add_term(total_2,  at_level(C_477CFF, glow0_now));
    wire [29:0] total_4  = add_term(total_3,  at_level(C_FFBEF7, glow1_now));
    wire [29:0] total_5  = add_term(total_4,  at_level(burst_glow_inner ? C_7ECAFF : C_F281CB, burst_glow_now));
    wire [29:0] total_6  = add_term(total_5,  at_level(spectrum(spark_bin[2:0]), spark_color_level));
    wire [29:0] total_7  = add_term(total_6,  at_level(spectrum(spoke_tint[2:0]), spoke_color_level[3:0]));
    wire [29:0] total_8  = add_term(total_7,  at_level(spectrum(spoke_tint[5:3]), spoke_color_level[7:4]));
    wire [29:0] total_9  = add_term(total_8,  at_level(spectrum(ring), ring_color_level));
    wire [29:0] total_10 = add_term(total_9,  at_level(spectrum(particle_tint[2:0]), particle_color_level[3:0]));
    wire [29:0] total    = add_term(total_10, at_level(spectrum(particle_tint[5:3]), particle_color_level[7:4]));

    assign light = {(total[29:20] > 10'd63) ? 6'd63 : total[25:20],
                    (total[19:10] > 10'd63) ? 6'd63 : total[15:10],
                    (total[9:0]   > 10'd63) ? 6'd63 : total[5:0]};

endmodule

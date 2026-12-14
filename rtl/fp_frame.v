/*
 * One pixel of the whole picture.
 *
 *   sky + stars  ->  three bird planes, far to near  ->  + light  ->  dither to RGB222
 *
 * Everything is a combinational function of (pixel_x, pixel_y, frame) and the per-frame
 * setup, except two things that step along the raster: the shooting star's two coordinates
 * (running sums) and the sky's grid values (one table lookup shared over each cell).  So pixel_x / pixel_y must scan the
 * full 800 x 525 raster, one pixel per clock.
 *
 * The per-frame setup comes from fp_sequencer.  Matches render() in model/fancy.py bit for bit.
 */
`default_nettype none

module fp_frame (
    input  wire        clk,
    input  wire [9:0]  pixel_x,             // 0..799, visible below 640
    input  wire [9:0]  pixel_y,             // 0..524, visible below 480
    input  wire [10:0] frame,
    // ---- per-frame setup: the light engine

    // ---- per-frame setup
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
    // ---- per-frame setup: the shooting star
    input  wire        streak_on,
    input  wire [9:0]  streak_cos,          // its direction, 8 fraction bits, two's complement
    input  wire [9:0]  streak_sin,
    input  wire [9:0]  streak_length,
    input  wire [21:0] streak_along,        // the two coordinates at pixel (0, 0), two's complement
    input  wire [21:0] streak_across,
    // ---- result
    output wire [21:0] along_now,           // the shooting star's running sums at this pixel
    output wire [21:0] across_now,          //   (the sequencer reads them to aim a new one)
    output wire [5:0]  rgb                  // {red[1:0], green[1:0], blue[1:0]}
);
`include "fp_tables.vh"

    localparam LAST_X = 10'd799;
    localparam LAST_Y = 10'd524;

    // ------------------------------------------------------------------ background
    wire [17:0] sky_color, star_light;
    fp_sky   sky   (.clk(clk), .pixel_x(pixel_x), .pixel_y(pixel_y), .color(sky_color));
    fp_stars stars (.pixel_x(pixel_x), .pixel_y(pixel_y[8:0]), .frame(frame), .light(star_light));

    // ------------------------------------------------------------------ birds
    wire        far_opaque, middle_opaque, near_opaque;
    wire [17:0] far_paint,  middle_paint,  near_paint;
    wire [17:0] far_light,  middle_light,  near_light;
    fp_bird_plane #(.PLANE(1)) far_plane    (.pixel_x(pixel_x), .pixel_y(pixel_y[8:0]), .frame(frame),
        .opaque(far_opaque),    .paint(far_paint),    .light(far_light));
    fp_bird_plane #(.PLANE(2)) middle_plane (.pixel_x(pixel_x), .pixel_y(pixel_y[8:0]), .frame(frame),
        .opaque(middle_opaque), .paint(middle_paint), .light(middle_light));
    fp_bird_plane #(.PLANE(3)) near_plane   (.pixel_x(pixel_x), .pixel_y(pixel_y[8:0]), .frame(frame),
        .opaque(near_opaque),   .paint(near_paint),   .light(near_light));

    // ------------------------------------------------------------------ light
    wire [17:0] impact_light;
    fp_impact impact (.pixel_x(pixel_x), .pixel_y(pixel_y[8:0]), .frame(frame),
        .center_x(center_x), .center_y(center_y), .seed(seed), .age(age),
        .ray_angle(ray_angle), .ray_head(ray_head), .ray_length(ray_length), .ray_level(ray_level),
        .fan_angle(fan_angle), .fan_mirror(fan_mirror), .fan_half(fan_half), .fan_inverse(fan_inverse),
        .fan_log_length(fan_log_length), .fan_level(fan_level), .glow0_log(glow0_log), .glow1_log(glow1_log),
        .white_glow_log(white_glow_log), .glow0_level(glow0_level), .glow1_level(glow1_level), .white_glow_level(white_glow_level),
        .flare_a(flare_a), .flare_tall(flare_tall), .flare_b(flare_b), .flare_level(flare_level),
        .spark_on(spark_on), .spark_travel(spark_travel), .burst_level(burst_level), .burst_white_level(burst_white_level),
        .burst_glow_level(burst_glow_level), .spoke_turn(spoke_turn), .spoke_log_grow(spoke_log_grow), .flare2_a(flare2_a),
        .flare2_tall(flare2_tall), .flare2_b(flare2_b), .ring_log(ring_log), .particles_on(particles_on),
        .light(impact_light));

    // The shooting star's coordinates: along = x cos + y sin + start, across = x sin - y cos + start,
    // kept as running sums.  Each holds the value for the pixel now on pixel_x / pixel_y.
    // They are 22 bits of two's complement; adding and subtracting need no sign handling.
    reg  [21:0] along_sum, along_row, across_sum, across_row;
    wire [21:0] cos_step = {{12{streak_cos[9]}}, streak_cos};
    wire [21:0] sin_step = {{12{streak_sin[9]}}, streak_sin};
    always @(posedge clk) begin
        if (pixel_x == LAST_X && pixel_y == LAST_Y) begin          // next: pixel (0, 0)
            along_sum  <= streak_along;   along_row  <= streak_along;
            across_sum <= streak_across;  across_row <= streak_across;
        end else if (pixel_x == LAST_X) begin                      // next: the start of the next line
            along_sum  <= along_row  + sin_step;  along_row  <= along_row  + sin_step;
            across_sum <= across_row - cos_step;  across_row <= across_row - cos_step;
        end else begin                                             // next: one pixel to the right
            along_sum  <= along_sum  + cos_step;
            across_sum <= across_sum + sin_step;
        end
    end
    assign along_now  = along_sum;
    assign across_now = across_sum;
    wire [21:0] across_size = across_sum[21] ? 22'd0 - across_sum : across_sum;
    wire [17:0] streak_light;
    fp_streak streak (.on(streak_on), .along(along_sum[21:8]), .across(across_size[21:6]), .length(streak_length),
                      .light(streak_light));

    // ------------------------------------------------------------------ compose
    function automatic [5:0] add_clamped(input [5:0] a, input [5:0] b);
        reg [6:0] sum;
        begin
            sum = a + b;
            add_clamped = sum[6] ? 6'd63 : sum[5:0];
        end
    endfunction
    function automatic [17:0] add_color(input [17:0] a, input [17:0] b);
        add_color = {add_clamped(a[17:12], b[17:12]), add_clamped(a[11:6], b[11:6]), add_clamped(a[5:0], b[5:0])};
    endfunction
    // The far plane is three-quarters opaque: a quarter of what is behind shows through.
    function automatic [5:0] veil(input [5:0] behind, input [5:0] paint);
        veil = {2'b0, behind[5:2]} + (paint - {2'b0, paint[5:2]});
    endfunction

    wire [17:0] background = add_color(sky_color, star_light);
    wire [17:0] veiled     = {veil(background[17:12], far_paint[17:12]), veil(background[11:6], far_paint[11:6]),
                              veil(background[5:0], far_paint[5:0])};
    wire [17:0] after_far  = add_color(far_opaque    ? veiled       : background, far_light);
    wire [17:0] after_mid  = add_color(middle_opaque ? middle_paint : after_far,  middle_light);
    wire [17:0] after_near = add_color(near_opaque   ? near_paint   : after_mid,  near_light);
    wire [17:0] lit        = add_color(add_color(after_near, impact_light), streak_light);

    // ------------------------------------------------------------------ dither to two bits a channel
    // The page's reduced-amplitude 4 x 4 ordered dither: three thresholds per Bayer cell.
    wire [3:0] bayer_cell = {pixel_y[1:0], pixel_x[1:0]};
    function automatic [1:0] quantize(input [5:0] channel, input [3:0] where);
        quantize = {1'b0, channel >= dither_threshold_1(where)} + {1'b0, channel >= dither_threshold_2(where)}
                 + {1'b0, channel >= dither_threshold_3(where)};
    endfunction
    wire visible = pixel_x < 10'd640 && pixel_y < 10'd480;
    assign rgb = visible ? {quantize(lit[17:12], bayer_cell), quantize(lit[11:6], bayer_cell), quantize(lit[5:0], bayer_cell)} : 6'd0;

endmodule

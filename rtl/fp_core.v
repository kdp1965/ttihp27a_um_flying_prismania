/*
 * The whole design short of the video timing: the sequencer deciding what happens, and the
 * picture drawn from it.  Wants the raster position and the frame number from outside.
 */
`default_nettype none

module fp_core (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        advance,             // low: stay on this frame (freeze)
    input  wire        burst_request,       // high: make the next hit a starburst
    input  wire [9:0]  pixel_x,             // 0..799, visible below 640
    input  wire [9:0]  pixel_y,             // 0..524, visible below 480
    input  wire [10:0] frame,               // counts frames, wraps at 2048
    output wire [5:0]  rgb                  // {red[1:0], green[1:0], blue[1:0]}
);
    // The per-frame setup, from the sequencer to the picture.
    wire [9:0] center_x;
    wire [8:0] center_y;
    wire [15:0] seed;
    wire [7:0] age;
    wire [11:0] ray_angle;
    wire [10:0] ray_head;
    wire [9:0] ray_length;
    wire [3:0] ray_level;
    wire [11:0] fan_angle;
    wire fan_mirror;
    wire [8:0] fan_half;
    wire [7:0] fan_inverse;
    wire [8:0] fan_log_length;
    wire [3:0] fan_level;
    wire [8:0] glow0_log;
    wire [8:0] glow1_log;
    wire [8:0] white_glow_log;
    wire [3:0] glow0_level;
    wire [3:0] glow1_level;
    wire [3:0] white_glow_level;
    wire [9:0] flare_a;
    wire [9:0] flare_tall;
    wire [9:0] flare_b;
    wire [3:0] flare_level;
    wire spark_on;
    wire [10:0] spark_travel;
    wire [3:0] burst_level;
    wire [3:0] burst_white_level;
    wire [3:0] burst_glow_level;
    wire [11:0] spoke_turn;
    wire [8:0] spoke_log_grow;
    wire [9:0] flare2_a;
    wire [9:0] flare2_tall;
    wire [9:0] flare2_b;
    wire [10:0] ring_log;
    wire particles_on;
    wire streak_on;
    wire signed [9:0] streak_cos;
    wire signed [9:0] streak_sin;
    wire [9:0] streak_length;
    wire signed [21:0] streak_along;
    wire signed [21:0] streak_across;
    wire signed [21:0] along_now, across_now;

    fp_sequencer sequencer (.clk(clk), .rst_n(rst_n), .advance(advance), .burst_request(burst_request), .pixel_x(pixel_x), .pixel_y(pixel_y), .frame(frame),
        .along_sum(along_now), .across_sum(across_now),
        .center_x(center_x), .center_y(center_y), .seed(seed), .age(age), .ray_angle(ray_angle),
        .ray_head(ray_head), .ray_length(ray_length), .ray_level(ray_level), .fan_angle(fan_angle), .fan_mirror(fan_mirror),
        .fan_half(fan_half), .fan_inverse(fan_inverse), .fan_log_length(fan_log_length), .fan_level(fan_level), .glow0_log(glow0_log),
        .glow1_log(glow1_log), .white_glow_log(white_glow_log), .glow0_level(glow0_level), .glow1_level(glow1_level), .white_glow_level(white_glow_level),
        .flare_a(flare_a), .flare_tall(flare_tall), .flare_b(flare_b), .flare_level(flare_level), .spark_on(spark_on),
        .spark_travel(spark_travel), .burst_level(burst_level), .burst_white_level(burst_white_level), .burst_glow_level(burst_glow_level), .spoke_turn(spoke_turn),
        .spoke_log_grow(spoke_log_grow), .flare2_a(flare2_a), .flare2_tall(flare2_tall), .flare2_b(flare2_b), .ring_log(ring_log),
        .particles_on(particles_on), .streak_on(streak_on), .streak_cos(streak_cos), .streak_sin(streak_sin), .streak_length(streak_length),
        .streak_along(streak_along), .streak_across(streak_across));

    fp_frame picture (.clk(clk), .pixel_x(pixel_x), .pixel_y(pixel_y), .frame(frame),
        .center_x(center_x), .center_y(center_y), .seed(seed), .age(age), .ray_angle(ray_angle),
        .ray_head(ray_head), .ray_length(ray_length), .ray_level(ray_level), .fan_angle(fan_angle), .fan_mirror(fan_mirror),
        .fan_half(fan_half), .fan_inverse(fan_inverse), .fan_log_length(fan_log_length), .fan_level(fan_level), .glow0_log(glow0_log),
        .glow1_log(glow1_log), .white_glow_log(white_glow_log), .glow0_level(glow0_level), .glow1_level(glow1_level), .white_glow_level(white_glow_level),
        .flare_a(flare_a), .flare_tall(flare_tall), .flare_b(flare_b), .flare_level(flare_level), .spark_on(spark_on),
        .spark_travel(spark_travel), .burst_level(burst_level), .burst_white_level(burst_white_level), .burst_glow_level(burst_glow_level), .spoke_turn(spoke_turn),
        .spoke_log_grow(spoke_log_grow), .flare2_a(flare2_a), .flare2_tall(flare2_tall), .flare2_b(flare2_b), .ring_log(ring_log),
        .particles_on(particles_on), .streak_on(streak_on), .streak_cos(streak_cos), .streak_sin(streak_sin), .streak_length(streak_length),
        .streak_along(streak_along), .streak_across(streak_across),
        .along_now(along_now), .across_now(across_now), .rgb(rgb));

endmodule

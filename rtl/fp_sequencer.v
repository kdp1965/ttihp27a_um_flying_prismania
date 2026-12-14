/*
 * The event sequencer: decides, once per frame, everything the picture needs beyond
 * (pixel_x, pixel_y, frame).
 *
 * One event at a time on each of the two light engines:
 *
 *   - A ray strikes a prism.  Three frames draw the event's random choices, then a search
 *     (one prism per frame) finds one away from the screen's edge.  The ray takes 26 frames to
 *     arrive (age -26..-1); at age 0 it hits, and the spray, glows, sparks and, one time in
 *     eight or when asked for (burst_request), the starburst play out as tables indexed by the age.  After a random 104..183
 *     frames the next event takes its turn.
 *   - A shooting star crosses the screen, started at a random age of most events.  Its picture
 *     needs "x cos + y sin" at a random aim point; rather than multiply, one frame is spent with
 *     the star dark and its running sums (in fp_frame) started from zero, and the sums are
 *     simply read as the scan passes the aim point.
 *
 * There is no multiplier here: every curve over time is a table of the age, and distances that
 * grow steadily are registers stepped once a frame.
 *
 * The state advances on the next-to-last pixel of the raster, so that the outputs are already
 * those of the coming frame when fp_frame loads its running sums on the last pixel.
 * Signed values are 32 bits wide (see fp_tables.vh); the registers that hold a signed number
 * keep it as plain two's complement bits.
 * Matches class Sequencer and sequencer_outputs() in model/fancy.py bit for bit.
 */
`default_nettype none

module fp_sequencer #(
    // Each part can be left out, to measure what it costs.
    parameter ENABLE_CURVES = 1,           // the tables of the hit's aftermath over time
    parameter ENABLE_BURST  = 1,           // the starburst's own tables
    parameter ENABLE_FOLLOW = 1,           // following the struck prism across the screen
    parameter ENABLE_STREAK = 1            // the shooting star
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        advance,             // low: stay on this frame (freeze)
    input  wire        burst_request,       // high: make the next hit a starburst
    input  wire [9:0]  pixel_x,             // 0..799
    input  wire [9:0]  pixel_y,             // 0..524
    input  wire [10:0] frame,
    input  wire [21:0] along_sum,           // fp_frame's running sums at this pixel (two's complement)
    input  wire [21:0] across_sum,
    // ---- the light engine's setup
    output wire [9:0]  center_x,
    output wire [8:0]  center_y,
    output wire [15:0] seed,
    output wire [7:0]  age,
    output wire [11:0] ray_angle,
    output wire [10:0] ray_head,
    output wire [9:0]  ray_length,
    output wire [3:0]  ray_level,
    output wire [11:0] fan_angle,
    output wire        fan_mirror,
    output wire [8:0]  fan_half,
    output wire [7:0]  fan_inverse,
    output wire [8:0]  fan_log_length,
    output wire [3:0]  fan_level,
    output wire [8:0]  glow0_log, glow1_log, white_glow_log,
    output wire [3:0]  glow0_level, glow1_level, white_glow_level,
    output wire [9:0]  flare_a, flare_tall, flare_b,
    output wire [3:0]  flare_level,
    output wire        spark_on,
    output wire [10:0] spark_travel,
    output wire [3:0]  burst_level,
    output wire [3:0]  burst_white_level, burst_glow_level,
    output wire [11:0] spoke_turn,
    output wire [8:0]  spoke_log_grow,
    output wire [9:0]  flare2_a, flare2_tall, flare2_b,
    output wire [10:0] ring_log,
    output wire        particles_on,
    // ---- the shooting star's setup
    output wire        streak_on,
    output wire [9:0]  streak_cos,          // two's complement, 8 fraction bits
    output wire [9:0]  streak_sin,
    output wire [9:0]  streak_length,
    output wire [21:0] streak_along,        // two's complement
    output wire [21:0] streak_across
);
`include "fp_tables.vh"

    localparam [8:0] MINUS_APPROACH  = 9'd486;      // -26: the ray takes 26 frames to arrive
    localparam [6:0] STREAK_FRAMES   = 7'd64;       // how long a shooting star lasts

    // Phases of an event, and of a shooting star.
    localparam [2:0] CHOOSE_A = 3'd0, CHOOSE_B = 3'd1, CHOOSE_C = 3'd2, SEARCH = 3'd3, RUN = 3'd4;
    localparam [1:0] IDLE = 2'd0, AIM = 2'd1, MEASURE = 2'd2, FLY = 2'd3;

    wire tick = pixel_x == 10'd798 && pixel_y == 10'd524 && advance;

    // ------------------------------------------------------------------ state
    reg [15:0]       lfsr;
    reg [2:0]        phase;
    reg              first;                 // no starburst by chance on the very first event
    reg              burst_pending;         // a starburst has been asked for
    reg [8:0]        age_now;               // frames since the hit, two's complement: negative while the ray approaches, stops at 255
    reg [7:0]        period;                // age at which the next event takes its turn
    reg [4:0]        candidate, target;
    reg [15:0]       seed_now;
    reg              burst;
    reg [7:0]        angle;                 // the ray's direction, 256 per turn
    reg              bend_sign;
    reg [8:0]        bend;                  // angle between ray and spray, 4096 per turn
    reg [2:0]        speed;                 // the ray moves 16 + speed pixels a frame
    reg [1:0]        ray_length_choice, reach;
    reg [2:0]        spread;                // the spray's width, 0..5
    reg [10:0]       head;                  // distance of the ray's head from the prism
    reg [10:0]       travel;                // the sparks' common distance scale
    reg              streak_enable;
    reg [6:0]        streak_start;          // age at which this event's shooting star starts
    reg [1:0]        streak_state;
    reg [6:0]        streak_count;
    reg [4:0]        streak_direction;
    reg [2:0]        streak_speed;
    reg [1:0]        streak_length_choice;
    reg [9:0]        streak_x;              // the point it is aimed through
    reg [8:0]        streak_y;
    reg [21:0]       along_start, across_start;     // where its running sums start each frame (two's complement)

    // ------------------------------------------------------------------ randomness
    // Sixteen steps of a 16-bit shift register (taps 16, 14, 13, 11): sixteen fresh bits a frame.
    function automatic [15:0] lfsr_frame(input [15:0] value);
        integer n;
        reg [15:0] v;
        begin
            v = value;
            for (n = 0; n < 16; n = n + 1)
                v = {v[0] ^ v[2] ^ v[3] ^ v[5], v[15:1]};
            lfsr_frame = v;
        end
    endfunction
    wire [15:0] random = lfsr_frame(lfsr);

    // ------------------------------------------------------------------ where a prism is
    // The same motion as in fp_bird_plane, for one bird: the target, or, at the tick of a
    // search frame, the candidate being considered.
    wire [4:0] bird = (tick && phase == SEARCH) ? candidate : target;
    wire [9:0] bird_x0;
    wire [8:0] bird_y0, bird_white_glow_log;
    wire [7:0] bird_phase, bird_spin;
    wire [1:0] bird_beat, bird_plane;
    fp_bird_rom bird_rom (.bird(bird), .x0(bird_x0), .y0(bird_y0), .phase(bird_phase), .spin(bird_spin),
                          .beat(bird_beat), .plane(bird_plane), .white_glow_log(bird_white_glow_log));

    wire [12:0] plane_frames     = bird_plane * frame;
    wire [15:0] scroll_x_product = plane_frames * 3'd5;
    wire [16:0] scroll_y_product = plane_frames * 4'd15;
    wire [10:0] scroll_x_long    = scroll_x_product[14:4];
    wire [10:0] scroll_y_long    = scroll_y_product[16:6];
    wire [9:0]  scroll_x = (scroll_x_long >= 11'd1280) ? scroll_x_long - 11'd1280 :
                           (scroll_x_long >= 11'd640)  ? scroll_x_long - 11'd640  : scroll_x_long[9:0];
    wire [8:0]  scroll_y = (scroll_y_long >= 11'd960)  ? scroll_y_long - 11'd960  :
                           (scroll_y_long >= 11'd480)  ? scroll_y_long - 11'd480  : scroll_y_long[8:0];

    wire signed [31:0] minus_frame = -s32({21'd0, frame});
    wire signed [31:0] half_back   = minus_frame >>> 1;
    wire [7:0]  beat_extra  = (bird_beat == 2'd0) ? half_back[7:0] : (bird_beat == 2'd1) ? 8'd0 :
                              (bird_beat == 2'd2) ? frame[8:1]     : frame[7:0];
    wire [7:0]  flap_phase  = {frame[5:0], 2'b0} + beat_extra + bird_phase;
    wire [10:0] slow_frame  = frame - {3'b0, frame[10:3]};
    wire signed [31:0] sway_x_wave    = triangle(frame[8:1] + bird_phase);
    wire signed [31:0] sway_flap_wave = triangle(flap_phase - 8'd37);
    wire signed [31:0] sway_y_wave    = triangle(slow_frame[7:0] + bird_spin);
    wire signed [31:0] sway_x = (bird_plane == 2'd1) ? sway_x_wave >>> 5 : sway_x_wave >>> 4;
    wire signed [31:0] sway_y = ((bird_plane == 2'd3) ? sway_flap_wave >>> 5 : sway_flap_wave >>> 6)
                              + ((bird_plane == 2'd1) ? sway_y_wave >>> 5 : (bird_plane == 2'd2) ? sway_y_wave >>> 4 : sway_y_wave >>> 3);

    wire signed [31:0] bird_x_long = s32({22'd0, bird_x0}) - s32({22'd0, scroll_x}) + sway_x;
    wire signed [31:0] bird_y_long = s32({23'd0, bird_y0}) + s32({23'd0, scroll_y}) + sway_y;
    wire signed [31:0] bird_x = bird_x_long[31] ? bird_x_long + 32'sd640 : (bird_x_long >= 32'sd640) ? bird_x_long - 32'sd640 : bird_x_long;
    wire signed [31:0] bird_y = bird_y_long[31] ? bird_y_long + 32'sd480 : (bird_y_long >= 32'sd480) ? bird_y_long - 32'sd480 : bird_y_long;
    wire away_from_edge = !ENABLE_FOLLOW || bird_x >= 32'sd64 && bird_x < 32'sd576 && bird_y >= 32'sd64 && bird_y < 32'sd416;

    // ------------------------------------------------------------------ one step per frame
    wire        before_hit   = age_now[8];
    wire [6:0]  table_age    = before_hit ? 7'd0 : age_now[7] ? 7'd127 : age_now[6:0];
    // How far the sparks' distance scale advances this frame: fast, then slowing.
    wire signed [31:0] spark_slowing = 32'sd8 - s32({29'd0, table_age[6:4]}) - s32({30'd0, table_age[6:5]});
    wire [10:0] spark_step   = (spark_slowing < 32'sd1) ? 11'd1 : {7'b0, spark_slowing[3:0]};
    wire [11:0] travel_sum   = {1'b0, travel} + {1'b0, spark_step};
    wire [4:0]  ray_step     = 5'd16 + {2'b0, speed};

    wire [5:0]  bend_six     = random[14:9];
    wire [2:0]  spread_three = random[7:5];
    wire [5:0]  period_six   = random[15:10];
    wire [4:0]  candidate_five = random[14:10] ^ random[4:0];
    wire        accept       = phase == SEARCH && away_from_edge;
    wire        turn_over    = phase == RUN && age_now == {1'b0, period};
    wire [2:0]  phase_next   = (phase == CHOOSE_A) ? CHOOSE_B :
                               (phase == CHOOSE_B) ? CHOOSE_C :
                               (phase == CHOOSE_C) ? SEARCH :
                               (phase == SEARCH)   ? (accept ? RUN : SEARCH) :
                               turn_over ? CHOOSE_A : RUN;
    wire [4:0]  streak_step  = 5'd16 + {2'b0, streak_speed};

    always @(posedge clk) begin
        if (!rst_n) begin
            lfsr <= SEQ_LFSR_RESET;  phase <= CHOOSE_A;  first <= 1'b1;  burst_pending <= 1'b0;  age_now <= 9'd255;  period <= 8'd0;
            candidate <= 5'd0;  target <= 5'd0;  seed_now <= 16'd0;  burst <= 1'b0;  angle <= 8'd0;
            bend_sign <= 1'b0;  bend <= 9'd192;  speed <= 3'd0;  ray_length_choice <= 2'd0;  reach <= 2'd0;
            spread <= 3'd0;  head <= 11'd0;  travel <= 11'd0;  streak_enable <= 1'b0;  streak_start <= 7'd0;
            streak_state <= IDLE;  streak_count <= 7'd0;  streak_direction <= 5'd0;  streak_speed <= 3'd0;
            streak_length_choice <= 2'd0;  streak_x <= 10'd0;  streak_y <= 9'd0;
            along_start <= 22'd0;  across_start <= 22'd0;
        end else begin
            // While a shooting star is being aimed, read the running sums as the scan passes its aim point.
            if (streak_state == MEASURE && pixel_x == streak_x && pixel_y == {1'b0, streak_y}) begin
                along_start  <= 22'd0 - along_sum;
                across_start <= 22'd0 - across_sum;
            end
            if (burst_request)
                burst_pending <= 1'b1;
            if (tick) begin
                lfsr  <= random;
                phase <= phase_next;

                // The clock of the event.
                if (age_now != 9'd255)
                    age_now <= age_now + 9'd1;
                if (before_hit)
                    head <= head - {6'b0, ray_step};
                else
                    travel <= travel_sum[11] ? 11'd2047 : travel_sum[10:0];

                case (phase)
                    CHOOSE_A: begin
                        seed_now      <= random;
                        burst         <= (random[2:0] == 3'd0 && !first) || burst_pending || burst_request;
                        burst_pending <= burst_request;
                        streak_enable <= random[5:3] != 3'd0;
                    end
                    CHOOSE_B: begin
                        angle     <= random[7:0];
                        bend_sign <= random[8];
                        bend      <= 9'd192 + {1'b0, bend_six, 2'b0} + {3'b0, bend_six};      // 192 + 5 * six
                    end
                    CHOOSE_C: begin
                        speed             <= random[2:0];
                        ray_length_choice <= random[4:3];
                        reach             <= random[9:8];
                        spread            <= (spread_three >= 3'd6) ? spread_three - 3'd4 : spread_three;
                        period            <= 8'd104 + {2'b0, period_six} - {4'b0, period_six[5:2]} + (burst ? 8'd32 : 8'd0);
                        candidate         <= (candidate_five >= 5'd18) ? candidate_five - 5'd14 : candidate_five;
                        streak_start      <= 7'd40 + {2'b0, random[12:8] ^ random[6:2]};
                    end
                    SEARCH: begin
                        if (accept) begin
                            target  <= candidate;
                            first   <= 1'b0;
                            age_now <= MINUS_APPROACH;
                            travel  <= 11'd0;
                            head    <= {2'b0, ray_step, 4'b0} + {3'b0, ray_step, 3'b0} + {5'b0, ray_step, 1'b0};   // 26 steps
                        end else
                            candidate <= (candidate == 5'd17) ? 5'd0 : candidate + 5'd1;
                    end
                    default:
                        // The event's turn is over.  Its age jumps to "long ago" so that nothing
                        // of it is still drawn while the next event's choices replace its own.
                        if (turn_over)
                            age_now <= 9'd255;
                endcase

                // The shooting star.
                case (streak_state)
                    IDLE:
                        if (phase_next == RUN && age_now == {2'b0, streak_start} && streak_enable)
                            streak_state <= AIM;
                    AIM: begin
                        streak_direction     <= random[4:0];
                        streak_speed         <= random[7:5];
                        streak_length_choice <= random[9:8];
                        streak_x             <= 10'd64 + {1'b0, random[15:10], random[2:0]};
                        streak_y             <= 9'd112 + {1'b0, random[12:5]};
                        streak_state         <= MEASURE;
                    end
                    MEASURE: begin
                        // Start 32 frames of travel short of the aim point.
                        along_start  <= along_start + {4'b0, streak_step, 13'b0};
                        streak_count <= 7'd0;
                        streak_state <= FLY;
                    end
                    FLY: begin
                        along_start  <= along_start - {9'b0, streak_step, 8'b0};
                        streak_count <= streak_count + 7'd1;
                        if (streak_count == STREAK_FRAMES - 7'd1)
                            streak_state <= IDLE;
                    end
                endcase
            end
        end
    end

    // ------------------------------------------------------------------ the setup, from the state
    wire        hit         = !before_hit;
    wire        bursting    = ENABLE_BURST && hit && burst;
    wire [6:0]  curve_age   = ENABLE_CURVES ? table_age : 7'd0;       // the tables' index
    wire [12:0] spray_angle = {1'b0, angle, 4'b0} + (bend_sign ? -{4'b0, bend} : {4'b0, bend});
    wire [1:0]  fan_step    = (curve_age[6:2] > 5'd3) ? 2'd3 : curve_age[3:2];        // the spray opens over 12 frames
    wire [8:0]  fan_log_now = seq_fan_log(curve_age);
    wire [8:0]  fan_reach   = seq_fan_reach(reach);
    wire [3:0]  burst_now   = bursting ? seq_burst_level(curve_age) : OFF;
    wire [11:0] spoke_product = curve_age * 5'd21;

    assign center_x       = ENABLE_FOLLOW ? bird_x[9:0] : 10'd320;
    assign center_y       = ENABLE_FOLLOW ? bird_y[8:0] : 9'd240;
    assign seed           = seed_now;
    assign age            = before_hit ? 8'd0 : age_now[7:0];
    assign ray_angle      = {angle, 4'b0} + 12'd2048;
    assign ray_head       = hit ? 11'd0 : head;
    assign ray_length     = hit ? 10'd320 : 10'd160 + {3'b0, ray_length_choice, 5'b0};
    assign ray_level      = hit ? seq_ray_level(curve_age) : 4'd0;
    assign fan_angle      = spray_angle[11:0];
    assign fan_mirror     = spray_angle[11] ^ spray_angle[10];
    assign fan_half       = seq_fan_half({spread, fan_step});
    assign fan_inverse    = seq_fan_inverse({spread, fan_step});
    assign fan_log_length = (fan_log_now < fan_reach) ? fan_log_now : fan_reach;
    assign fan_level      = hit ? seq_fan_level(curve_age) : OFF;
    assign glow0_log      = SEQ_GLOW0_LOG;
    assign glow1_log      = SEQ_GLOW1_LOG;
    assign white_glow_log = bird_white_glow_log;
    assign glow0_level    = hit ? seq_glow0_level(curve_age) : OFF;
    assign glow1_level    = hit ? seq_glow1_level(curve_age) : OFF;
    assign white_glow_level = hit ? seq_white_level(curve_age) : OFF;
    assign flare_a        = hit ? {4'b0, seq_flare_a(curve_age)}    : 10'd0;
    assign flare_tall     = hit ? {4'b0, seq_flare_tall(curve_age)} : 10'd0;
    assign flare_b        = hit ? {4'b0, seq_flare_b(curve_age)}    : 10'd0;
    assign flare_level    = hit ? seq_flare_level(curve_age) : OFF;
    assign spark_on       = hit;
    assign spark_travel   = travel;
    assign burst_level       = burst_now;
    assign burst_white_level = add_levels(burst_now, 4'd1);
    assign burst_glow_level  = add_levels(burst_now, 4'd1);
    assign spoke_turn     = {3'b0, spoke_product[11:3]} + seed_now[11:0];
    assign spoke_log_grow = ENABLE_BURST ? seq_spoke_grow(curve_age) : 9'd0;
    assign flare2_a       = bursting ? {3'b0, seq_flare2_a(curve_age)}    : 10'd0;
    assign flare2_tall    = bursting ? {2'b0, seq_flare2_tall(curve_age)} : 10'd0;
    assign flare2_b       = bursting ? {3'b0, seq_flare2_b(curve_age)}    : 10'd0;
    assign ring_log       = bursting ? seq_ring_log(curve_age) : 11'd2047;
    assign particles_on   = bursting;

    wire flying = ENABLE_STREAK && streak_state == FLY;
    assign streak_on     = flying;
    wire signed [31:0] cos_wide = seq_streak_cos(streak_direction);
    wire signed [31:0] sin_wide = seq_streak_sin(streak_direction);
    assign streak_cos    = ENABLE_STREAK ? cos_wide[9:0] : 10'd0;
    assign streak_sin    = ENABLE_STREAK ? sin_wide[9:0] : 10'd0;
    assign streak_length = ENABLE_STREAK ? 10'd160 + {3'b0, streak_length_choice, 5'b0} : 10'd0;
    assign streak_along  = flying ? along_start  : 22'd0;
    assign streak_across = flying ? across_start : 22'd0;

endmodule

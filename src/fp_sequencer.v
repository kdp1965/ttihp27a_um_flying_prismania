/*
 * The event sequencer: decides, once per frame, everything the picture needs beyond
 * (pixel_x, pixel_y, frame).
 *
 * The picture itself (fp_frame) has no memory of what is going on: it draws whatever "setup" it
 * is given.  This module is the memory.  It holds a little state, steps it once a frame, and
 * turns it into the setup: where the light is centered, which way the ray comes in, how bright
 * each part of the light is right now, and where the shooting stars are.
 *
 * Two things happen, independently:
 *
 *   - A ray of light strikes a prism.  This is an "event", and there is one at a time:
 *
 *       three frames   draw the event's random choices (phases CHOOSE_A, CHOOSE_B, CHOOSE_C)
 *       a search       looks at one prism per frame until it finds one that is not too close
 *                      to the edge of the screen (phase SEARCH)
 *       26 frames      the ray approaches: the event's age runs from -26 to -1 (phase RUN)
 *       age 0          the ray hits.  From here the spray, the glows, the flare, the sparks
 *                      and, one time in eight or when asked for (burst_request), the starburst
 *                      play out.  Each is a table indexed by the age.
 *       age = period   104 to 152 frames after the hit (32 more after a starburst) the next
 *                      event takes its turn.
 *
 *   - Shooting stars cross the screen, up to two at once, each along one of a small family of
 *     lines chosen at random when it enters (see fp_shooting_star.v).
 *
 * The struck prism is followed by watching for it in the picture: its plane flags the pixel at
 * its center, and the scan position at that moment is noted.  The light is centered where the
 * prism was one frame ago.
 *
 * There is no multiplier here.  Every curve over time is a table of the age, and distances that
 * grow steadily are registers stepped once a frame.
 *
 * The state steps on the next-to-last pixel of the raster, so that the outputs are already
 * those of the coming frame when fp_frame loads its running sums on the last pixel.
 *
 * Signed values are 32 bits wide (see fp_signed.vh); the registers that hold a signed number
 * keep it as plain two's complement bits.
 *
 * Matches class Sequencer and sequencer_outputs() in model/prismania.py bit for bit.
 */
`default_nettype none

module fp_sequencer #(
    // Each part can be left out, to measure what it costs.
    parameter ENABLE_CURVES = 1,            // the tables of the hit's aftermath over time
    parameter ENABLE_BURST  = 1,            // the starburst's own tables
    parameter ENABLE_FOLLOW = 1,            // following the struck prism across the screen
    parameter ENABLE_STARS  = 1             // the shooting stars
) (
    input  wire        clk,
    input  wire        rst_n,               // active low, synchronous
    input  wire        advance,             // low: stay on this frame (freeze)
    input  wire        burst_request,       // high: make the next hit a starburst
    input  wire [9:0]  pixel_x,             // the raster position, 0..799
    input  wire [9:0]  pixel_y,             // 0..524
    input  wire        watch_here,          // the pixel now being drawn is the center of the watched prism
    input  wire        script_on,           // the player directs the show: the random number comes from its script
    input  wire [15:0] script_random,       // ... this frame's number
    input  wire        script_center_on,    // ... and the light is centered where the script says, not on a prism
    input  wire [9:0]  script_center_x,
    input  wire [8:0]  script_center_y,
    input  wire        star_half,           // ... and the shooting stars fly at half their speed

    // ---- the prism to follow, and where the light is centered
    output wire [4:0]  watch,               // the one struck or, during a search, the candidate
    output wire [9:0]  center_x,            // where the watched prism was one frame ago
    output wire [8:0]  center_y,

    // ---- the event
    output wire [15:0] seed,                // sixteen random bits per event: its sparks, spokes and streaks
    output wire [7:0]  age,                 // frames since the hit (0 before it), stops at 255

    // ---- the incoming ray
    output wire [11:0] ray_angle,           // the side it arrives from, 4096 per turn
    output wire [10:0] ray_head,            // pixels from its head to the prism (0 once it has hit)
    output wire [9:0]  ray_length,          // pixels from its head to its tail
    output wire [3:0]  ray_level,           // its brightness level (0 = full, each step dimmer)

    // ---- the spray of spectrum beyond the prism
    output wire [11:0] fan_angle,           // the direction it leaves in, 4096 per turn
    output wire        fan_mirror,          // it points into the left half: the band order flips
    output wire [8:0]  fan_half,            // half the angle of its wedge, 4096 per turn
    output wire [7:0]  fan_inverse,         // 16384 / fan_half: turns an angle into a place across the wedge
    output wire [8:0]  fan_log_length,      // log of its length (32 per octave)
    output wire [3:0]  fan_level,           // its brightness level

    // ---- the glows around the hit: log of each one's radius (32 per octave), and its level
    output wire [8:0]  glow0_log,           // the wide colored glow
    output wire [8:0]  glow1_log,           // the small colored glow
    output wire [8:0]  white_glow_log,      // the white glow, fitted to the struck prism's size
    output wire [3:0]  glow0_level,
    output wire [3:0]  glow1_level,
    output wire [3:0]  white_glow_level,

    // ---- the flare: a star of thin arms through the hit, each kind's reach in pixels
    output wire [9:0]  flare_a,             // along the row
    output wire [9:0]  flare_tall,          // along the column
    output wire [9:0]  flare_b,             // along the diagonals
    output wire [3:0]  flare_level,

    // ---- the sparks thrown out by the hit
    output wire        spark_on,
    output wire [10:0] spark_travel,        // their common distance scale: grows fast, then slower

    // ---- the starburst (level 15 = none)
    output wire [3:0]  burst_level,         // of its spokes and rings
    output wire [3:0]  burst_white_level,   // of its white heart
    output wire [3:0]  burst_glow_level,    // of its glow
    output wire [11:0] spoke_turn,          // how far its spokes have turned, 4096 per turn
    output wire [8:0]  spoke_log_grow,      // log of the spokes' length so far (32 per octave)
    output wire [9:0]  flare2_a,            // its own, larger flare: reach along the row,
    output wire [9:0]  flare2_tall,         //   the column
    output wire [9:0]  flare2_b,            //   and the diagonals
    output wire [10:0] ring_log,            // log of the innermost ring's radius (128 per octave)
    output wire        particles_on,

    // ---- the two shooting stars: frames since each entered (63 = not flying) and its path
    output wire [5:0]  star_a_age,
    output wire [8:0]  star_a_path,
    output wire [5:0]  star_b_age,
    output wire [8:0]  star_b_path,
    output wire        star_half_step       // half-speed flight: this frame the stars are half a step further on
);
`include "fp_signed.vh"
`include "fp_levels.vh"
`include "fp_sequencer_tables.vh"

    // ==============================================================================================
    // Constants
    // ==============================================================================================

    // The ray takes 26 frames to arrive, so an event's age starts at -26.  The age is nine bits
    // of two's complement: -26 is 512 - 26 = 486.
    localparam [8:0] MINUS_APPROACH = 9'd486;

    // The phases of an event.
    localparam [2:0] CHOOSE_A = 3'd0;               // draw the seed, and whether it is a starburst
    localparam [2:0] CHOOSE_B = 3'd1;               // draw the ray's direction and the spray's bend
    localparam [2:0] CHOOSE_C = 3'd2;               // draw speeds, sizes, the period, the first candidate
    localparam [2:0] SEARCH   = 3'd3;               // look for a prism away from the screen's edge
    localparam [2:0] RUN      = 3'd4;               // the ray approaches, hits, and the light plays out

    // The age of a shooting star that is not flying.
    localparam [5:0] STAR_IDLE = 6'd63;

    // ==============================================================================================
    // The step: once a frame
    // ==============================================================================================
    //
    // The state changes on one clock per frame: pixel 798 of line 524, the next-to-last pixel of
    // the raster.  Everything the picture is given is then steady for the whole of the next
    // frame, and already in place on the very last pixel, where fp_frame gets ready for it.
    //
    // 'advance' is low while the freeze button is held: no step, so the same frame is drawn again.

    wire tick = pixel_x == 10'd798 && pixel_y == 10'd524 && advance;

    // ==============================================================================================
    // The state
    // ==============================================================================================

    // Randomness, and where the event has got to.
    reg  [15:0] lfsr;                       // the random number generator
    reg  [2:0]  phase;                      // CHOOSE_A .. RUN
    reg         first;                      // this is the very first event: no starburst by chance
    reg         burst_pending;              // a starburst has been asked for and not yet given

    // The event's clock.  Frames since the hit, in two's complement: negative while the ray
    // approaches, 0 at the hit, counting up afterwards and stopping at 255.
    reg  [8:0]  age_now;
    reg  [7:0]  period;                     // the age at which the next event takes its turn

    // The prisms.  They are numbered 0..17 over the three planes.
    reg  [4:0]  candidate;                  // the prism the search is looking at
    reg  [4:0]  target;                     // the prism this event strikes

    // The event's random choices.
    reg  [15:0] seed_now;                   // sixteen bits for the picture's own random details
    reg         burst;                      // this hit is a starburst
    reg  [7:0]  angle;                      // the ray's direction of travel, 256 per turn
    reg         bend_sign;                  // the spray bends to one side of the ray or the other...
    reg  [8:0]  bend;                       // ...by this angle, 4096 per turn
    reg  [2:0]  speed;                      // the ray moves 16 + speed pixels a frame
    reg  [1:0]  ray_length_choice;          // the ray is 160 + 32 x this pixels long
    reg  [1:0]  reach;                      // how far the spray gets: one of four lengths
    reg  [2:0]  spread;                     // the spray's width: one of six, 0..5

    // Distances that grow or shrink steadily: stepped once a frame instead of multiplied out.
    reg  [10:0] head;                       // pixels from the ray's head to the prism
    reg  [10:0] travel;                     // the sparks' common distance scale

    // Where the watched prism is.
    reg  [9:0]  seen_x;                     // where its center was seen in the frame being drawn
    reg  [8:0]  seen_y;
    reg  [9:0]  center_x_now;               // where the light is centered: where it was seen last frame
    reg  [8:0]  center_y_now;

    // The two shooting stars.
    reg  [3:0]  star_gap;                   // frames that must still pass before another may enter
    reg         star_turn;                  // flips every frame: the half steps of half-speed flight
    reg  [5:0]  age_a;                      // frames since star A entered (STAR_IDLE = not flying)
    reg  [5:0]  age_b;                      // the same for star B
    reg  [8:0]  path_a;                     // the line star A flies along (see fp_shooting_star.v)
    reg  [8:0]  path_b;                     // the same for star B

    // ==============================================================================================
    // Randomness
    // ==============================================================================================
    //
    // A 16-bit shift register with feedback from four of its bits (taps 16, 14, 13 and 11, a
    // maximum-length choice: it visits all 65535 nonzero values before repeating).  One step
    // makes one new bit, so one step a frame would give successive frames numbers that are
    // mostly the same bits moved along.  The function below takes sixteen steps at once: sixteen
    // fresh bits a frame.  It is a loop only in the writing; what is built is sixteen bits of XOR.
    //
    // 'random' is the value the register is about to take.  Every choice made on a tick reads
    // different bits of it.

    function automatic [15:0] lfsr_frame(input [15:0] value);
        integer    n;
        reg [15:0] v;
        begin
            v = value;
            for (n = 0; n < 16; n = n + 1)
                v = {v[0] ^ v[2] ^ v[3] ^ v[5], v[15:1]};
            lfsr_frame = v;
        end
    endfunction

    // A player program can direct the show.  Every choice the sequencer makes reads this one
    // number, so a script that supplies it, frame by frame, decides everything the dice would
    // have: when an event starts, the ray's angle, whether it is a starburst, when a shooting
    // star enters and on which path.
    wire [15:0] random = script_on ? script_random : lfsr_frame(lfsr);

    // ==============================================================================================
    // Where a prism is
    // ==============================================================================================
    //
    // The sequencer does not know where the prisms are; working that out is the bird planes'
    // arithmetic, and it is not repeated here.  Instead the sequencer names a prism ('watch'), and
    // the picture raises watch_here on the one pixel at that prism's center as the scan passes
    // it.  Noting the scan position at that moment gives the prism's place in the frame being
    // drawn.  At the end of the frame it becomes the center of the light for the next frame.
    //
    // While an event runs the watched prism is its target.  During the search it is the
    // candidate, which is how the search learns where the candidate is.
    //
    // A prism is acceptable if its center is at least 64 pixels inside every edge of the
    // 640 x 480 picture, so the light around it is not cut off.

    assign watch = (phase == SEARCH) ? candidate : target;

    wire away_from_edge = !ENABLE_FOLLOW ||
                          seen_x >= 10'd64 && seen_x < 10'd576 && seen_y >= 9'd64 && seen_y < 9'd416;

    // ==============================================================================================
    // What the next step will do
    // ==============================================================================================

    // The age, as the tables see it.  They have 128 entries: frame 0 is the hit and by frame 127
    // everything has died away.  Before the hit (the age's sign bit is set) the index is 0; from
    // 128 on it stays at 127.
    wire               before_hit    = age_now[8];
    wire [6:0]         table_age     = before_hit ? 7'd0 : age_now[7] ? 7'd127 : age_now[6:0];

    // The sparks fly outward fast at first and then slow down.  Their distance scale grows each
    // frame by 8 - age / 16 - age / 32 (the divisions are just the age's upper bits), and by at
    // least 1.  It stops at 2047.
    wire signed [31:0] spark_slowing = 32'sd8 - s32({29'd0, table_age[6:4]}) - s32({30'd0, table_age[6:5]});
    wire [10:0]        spark_step    = (spark_slowing < 32'sd1) ? 11'd1 : {7'b0, spark_slowing[3:0]};
    wire [11:0]        travel_sum    = {1'b0, travel} + {1'b0, spark_step};

    // The ray's head moves this many pixels toward the prism each frame: 16 to 23.
    wire [4:0]         ray_step      = 5'd16 + {2'b0, speed};

    // Pieces of the random number that the choices below shape into the ranges they need.
    wire [5:0]         bend_six       = random[14:9];               // 0..63, for the spray's bend
    wire [2:0]         spread_three   = random[7:5];                // 0..7, for the spray's width
    wire [5:0]         period_six     = random[15:10];              // 0..63, for the event's length
    wire [4:0]         candidate_five = random[14:10] ^ random[4:0];    // 0..31, for the first prism to try

    // The search accepts its candidate; the running event's time is up.
    wire               accept        = phase == SEARCH && away_from_edge;
    wire               turn_over     = phase == RUN && age_now == {1'b0, period};

    // The phases follow one another; SEARCH waits for a prism it can accept, RUN for the period.
    wire [2:0]         phase_next    = (phase == CHOOSE_A) ? CHOOSE_B :
                                       (phase == CHOOSE_B) ? CHOOSE_C :
                                       (phase == CHOOSE_C) ? SEARCH :
                                       (phase == SEARCH)   ? (accept ? RUN : SEARCH) :
                                       turn_over ? CHOOSE_A : RUN;

    // Shooting stars: two can fly at once, in slots A and B.  On about one frame in 64 (six
    // random bits all zero) a new one is proposed.  It enters if eight frames have passed since
    // the last one entered and a slot is free; it takes slot A if that is free, otherwise B.
    //
    // Its path is nine random bits.  If a star already flying has exactly that path, bit 7 is
    // flipped, which sends the new one across the screen the other way: never two on one line.
    //
    // A star's age counts up from 0 as it crosses.  A fast one (bit 8 of its path) has left the
    // screen after frame 25, a slow one after frame 34; its slot is then free again.
    wire               a_flying      = age_a != STAR_IDLE;
    wire               b_flying      = age_b != STAR_IDLE;
    wire               same_line     = (a_flying && random[8:0] == path_a) ||
                                       (b_flying && random[8:0] == path_b);
    wire [8:0]         new_path      = same_line ? random[8:0] ^ 9'h080 : random[8:0];
    wire               star_launch   = star_gap == 4'd0 && random[15:10] == 6'd0 && !(a_flying && b_flying);
    wire [5:0]         last_a        = path_a[8] ? 6'd25 : 6'd34;
    wire [5:0]         last_b        = path_b[8] ? 6'd25 : 6'd34;
    wire               star_moves    = !star_half || star_turn;       // the stars age at this frame's end

    // ==============================================================================================
    // The step itself
    // ==============================================================================================

    always @(posedge clk) begin
        if (!rst_n) begin
            lfsr              <= SEQ_LFSR_RESET;
            phase             <= CHOOSE_A;
            first             <= 1'b1;
            burst_pending     <= 1'b0;
            age_now           <= 9'd255;            // "long ago": nothing of an event is drawn
            period            <= 8'd0;
            candidate         <= 5'd0;
            target            <= 5'd0;
            seed_now          <= 16'd0;
            burst             <= 1'b0;
            angle             <= 8'd0;
            bend_sign         <= 1'b0;
            bend              <= 9'd192;
            speed             <= 3'd0;
            ray_length_choice <= 2'd0;
            reach             <= 2'd0;
            spread            <= 3'd0;
            head              <= 11'd0;
            travel            <= 11'd0;
            seen_x            <= 10'd0;
            seen_y            <= 9'd0;
            center_x_now      <= 10'd0;
            center_y_now      <= 9'd0;
            star_gap          <= 4'd0;
            star_turn         <= 1'b0;
            age_a             <= STAR_IDLE;
            age_b             <= STAR_IDLE;
            path_a            <= 9'd0;
            path_b            <= 9'd0;
        end else begin
            // ---- on any clock

            // The starburst button is remembered from whenever it is pressed until the next
            // event makes its choices.
            if (burst_request)
                burst_pending <= 1'b1;

            // The scan is at the center of the watched prism: note where that is.
            if (watch_here) begin
                seen_x <= pixel_x;
                seen_y <= pixel_y[8:0];
            end

            // ---- once a frame
            if (tick) begin
                lfsr         <= random;
                center_x_now <= script_center_on ? script_center_x : seen_x;
                center_y_now <= script_center_on ? script_center_y : seen_y;
                phase        <= phase_next;

                // The clock of the event.  Before the hit the ray's head closes in on the prism;
                // from the hit on the sparks fly outward.
                if (age_now != 9'd255)
                    age_now <= age_now + 9'd1;
                if (before_hit)
                    head <= head - {6'b0, ray_step};
                else
                    travel <= travel_sum[11] ? 11'd2047 : travel_sum[10:0];

                case (phase)
                    // The seed, and whether this hit is a starburst: one time in eight by chance
                    // (three random bits all zero), though never the very first event, and
                    // always if the button has been pressed since the last event's choices.  A
                    // button still held now is kept for the event after this one too.
                    CHOOSE_A: begin
                        seed_now      <= random;
                        burst         <= (random[2:0] == 3'd0 && !first) || burst_pending || burst_request;
                        burst_pending <= burst_request;
                    end

                    // The ray's direction, any of 256.  The spray leaves bent away from the
                    // ray's line, to one side or the other, by 192 + 5 x (0..63) = 192..507
                    // of 4096 per turn: 17 to 45 degrees.  Five times is four times plus once.
                    CHOOSE_B: begin
                        angle     <= random[7:0];
                        bend_sign <= random[8];
                        bend      <= 9'd192 + {1'b0, bend_six, 2'b0} + {3'b0, bend_six};
                    end

                    // The rest.
                    //   spread     0..5 from three bits: 6 and 7 become 2 and 3
                    //   period     104 + six - six / 4 = 104..152 frames after the hit, and 32
                    //              more for a starburst, which takes longer to play out
                    //   candidate  the first prism the search will look at, 0..17 from five
                    //              bits: 18..31 become 4..17
                    CHOOSE_C: begin
                        speed             <= random[2:0];
                        ray_length_choice <= random[4:3];
                        reach             <= random[9:8];
                        spread            <= (spread_three >= 3'd6) ? spread_three - 3'd4 : spread_three;
                        period            <= 8'd104 + {2'b0, period_six} - {4'b0, period_six[5:2]}
                                             + (burst ? 8'd32 : 8'd0);
                        candidate         <= (candidate_five >= 5'd18) ? candidate_five - 5'd14
                                                                       : candidate_five;
                    end

                    // The candidate has been watched for one frame, so 'seen' is where it is.
                    // If that is away from the edge it becomes the target and the ray sets off:
                    // the age starts at -26 and the head 26 steps from the prism (26 = 16 + 8 + 2,
                    // so three shifted copies of the step).  Otherwise try the next prism.
                    SEARCH: begin
                        if (accept) begin
                            target  <= candidate;
                            first   <= 1'b0;
                            age_now <= MINUS_APPROACH;
                            travel  <= 11'd0;
                            head    <= {2'b0, ray_step, 4'b0} + {3'b0, ray_step, 3'b0} + {5'b0, ray_step, 1'b0};
                        end else
                            candidate <= (candidate == 5'd17) ? 5'd0 : candidate + 5'd1;
                    end

                    // RUN.  When the event's turn is over its age jumps to "long ago", so that
                    // nothing of it is still drawn while the next event's choices replace its own.
                    default: begin
                        if (turn_over)
                            age_now <= 9'd255;
                    end
                endcase

                // The shooting stars: a new one enters a free slot; one that is flying ages, and
                // goes idle after its last frame on screen.  At half speed a star ages only on
                // every other frame (see star_half_step below).
                star_turn <= !star_turn;
                star_gap <= star_launch ? 4'd8 : (star_gap != 4'd0) ? star_gap - 4'd1 : 4'd0;
                if (star_launch && !a_flying) begin
                    age_a  <= 6'd0;
                    path_a <= new_path;
                end else if (a_flying && star_moves)
                    age_a <= (age_a == last_a) ? STAR_IDLE : age_a + 6'd1;
                if (star_launch && a_flying) begin
                    age_b  <= 6'd0;
                    path_b <= new_path;
                end else if (b_flying && star_moves)
                    age_b <= (age_b == last_b) ? STAR_IDLE : age_b + 6'd1;
            end
        end
    end

    // ==============================================================================================
    // The setup, from the state
    // ==============================================================================================
    //
    // Everything below is combinational: the picture's setup is a function of the registers
    // above, which hold still for the whole frame.
    //
    // Most of it is tables over the age (fp_sequencer_tables.vh).  A table gives either a
    // brightness level (0 = full, each step about 0.71 times dimmer, 15 = off), a length in
    // pixels, or the logarithm of a length, whichever form the picture uses that quantity in.

    wire        hit         = !before_hit;                              // the ray has arrived
    wire        bursting    = ENABLE_BURST && hit && burst;             // ...and this one is a starburst
    wire [6:0]  curve_age   = ENABLE_CURVES ? table_age : 7'd0;         // the tables' index

    // The spray's direction: the ray's direction of travel (16 units of 4096 per unit of
    // 'angle') bent one way or the other.  One bit wider than a turn, so the sum cannot be
    // misread; the bits kept below wrap as an angle should.
    wire [12:0] spray_angle = {1'b0, angle, 4'b0} + (bend_sign ? -{4'b0, bend} : {4'b0, bend});

    // The spray opens over the first 12 frames, in four steps of four frames; then it stays open.
    wire [1:0]  fan_step    = (curve_age[6:2] > 5'd3) ? 2'd3 : curve_age[3:2];

    // The spray's length grows with the age until it reaches as far as this event's goes.
    wire [8:0]  fan_log_now = seq_fan_log(curve_age);
    wire [8:0]  fan_reach   = seq_fan_reach(reach);

    // The starburst's level: it swells over the first dozen frames and then fades.  Off if this
    // hit is not one.
    wire [3:0]  burst_now   = bursting ? seq_burst_level(curve_age) : OFF;

    // The spokes turn 21 / 8 of a unit a frame (a constant times the age: 16 + 4 + 1, two adds).
    wire [11:0] spoke_product = curve_age * 5'd21;

    // ---- where, and which event
    // Without the follower the light sits in the middle of the screen.
    assign center_x          = ENABLE_FOLLOW ? center_x_now : 10'd320;
    assign center_y          = ENABLE_FOLLOW ? center_y_now : 9'd240;
    assign seed              = seed_now;
    assign age               = before_hit ? 8'd0 : age_now[7:0];

    // ---- the ray
    // It is seen at the angle it comes from: half a turn (2048) from its direction of travel.
    // On the way in it is a streak of the chosen length whose head closes in on the prism.  Once
    // it has hit, what is left is a line 320 pixels long ending at the prism, fading with the age.
    assign ray_angle         = {angle, 4'b0} + 12'd2048;
    assign ray_head          = hit ? 11'd0 : head;
    assign ray_length        = hit ? 10'd320 : 10'd160 + {3'b0, ray_length_choice, 5'b0};
    assign ray_level         = hit ? seq_ray_level(curve_age) : 4'd0;

    // ---- the spray
    // fan_mirror is set for directions between a quarter and three quarters of a turn (the top
    // two bits of the angle differ): the spray then points into the left half of the screen.
    // The wedge's half angle and its inverse come from one table each, by width and opening step.
    assign fan_angle         = spray_angle[11:0];
    assign fan_mirror        = spray_angle[11] ^ spray_angle[10];
    assign fan_half          = seq_fan_half({spread, fan_step});
    assign fan_inverse       = seq_fan_inverse({spread, fan_step});
    assign fan_log_length    = (fan_log_now < fan_reach) ? fan_log_now : fan_reach;
    assign fan_level         = hit ? seq_fan_level(curve_age) : OFF;

    // ---- the glows
    // The two colored glows have fixed sizes; the white one is sized to the struck prism (the
    // prisms of the far plane are smaller).  Each fades along its own curve.
    assign glow0_log         = SEQ_GLOW0_LOG;
    assign glow1_log         = SEQ_GLOW1_LOG;
    assign white_glow_log    = seq_white_glow_log(target);
    assign glow0_level       = hit ? seq_glow0_level(curve_age) : OFF;
    assign glow1_level       = hit ? seq_glow1_level(curve_age) : OFF;
    assign white_glow_level  = hit ? seq_white_level(curve_age) : OFF;

    // ---- the flare
    // Its arms are longest at the hit and draw in as it fades.  The tables are narrower than the
    // ports; the padding is zeros.
    assign flare_a           = hit ? {4'b0, seq_flare_a(curve_age)}    : 10'd0;
    assign flare_tall        = hit ? {4'b0, seq_flare_tall(curve_age)} : 10'd0;
    assign flare_b           = hit ? {4'b0, seq_flare_b(curve_age)}    : 10'd0;
    assign flare_level       = hit ? seq_flare_level(curve_age) : OFF;

    // ---- the sparks
    assign spark_on          = hit;
    assign spark_travel      = travel;

    // ---- the starburst
    // Its white heart and its glow are one level dimmer than its spokes and rings.  The spokes
    // start at an angle taken from the seed and turn slowly; their length and the rings' radius
    // grow with the age.  A ring radius of 2047 (in log form) is beyond the screen: no rings.
    assign burst_level       = burst_now;
    assign burst_white_level = add_levels(burst_now, 4'd1);
    assign burst_glow_level  = add_levels(burst_now, 4'd1);
    assign spoke_turn        = {3'b0, spoke_product[11:3]} + seed_now[11:0];
    assign spoke_log_grow    = ENABLE_BURST ? seq_spoke_grow(curve_age) : 9'd0;
    assign flare2_a          = bursting ? {3'b0, seq_flare2_a(curve_age)}    : 10'd0;
    assign flare2_tall       = bursting ? {2'b0, seq_flare2_tall(curve_age)} : 10'd0;
    assign flare2_b          = bursting ? {3'b0, seq_flare2_b(curve_age)}    : 10'd0;
    assign ring_log          = bursting ? seq_ring_log(curve_age) : 11'd2047;
    assign particles_on      = bursting;

    // ---- the shooting stars
    assign star_a_age        = ENABLE_STARS ? age_a : STAR_IDLE;
    assign star_a_path       = path_a;
    assign star_b_age        = ENABLE_STARS ? age_b : STAR_IDLE;
    assign star_b_path       = path_b;

    // Half-speed flight.  A star's place along its path is its age times its speed, so to fly
    // at half speed it ages on every other frame, and on the frames in between the picture is
    // told to draw it half a step further on.  'star_turn' flips every frame: in a frame where
    // it is high the stars are drawn the half step on, and at that frame's end they age.
    assign star_half_step    = star_half && star_turn;

endmodule

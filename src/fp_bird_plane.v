/*
 * One depth plane of winged prisms.
 *
 * All birds of one speed live in a 640 x 480 world that scrolls left and down and wraps.
 * For the pixel being drawn this finds the bird whose box covers it, moves into that
 * bird's own coordinates (sway, size, a few degrees of tilt) and paints wings from the
 * wing ROM and the pyramid from four edge equations.
 *
 *   opaque : the pixel belongs to a wing or the pyramid
 *   paint  : its color, {red, green, blue} six bits each
 *   light  : two white glints to add on top (may fall outside the opaque part)
 *
 * It also says when the pixel being drawn is the exact center of the bird numbered 'watch'.
 * The sequencer uses that to learn where a prism is without working it out a second time.
 *
 * Kept small on purpose: a bird's 1/size is a 5-bit number times a per-plane power of two,
 * sways and sparkles are triangle waves, edge slopes have six fraction bits and meet 7-bit
 * distances, and the far plane uses a quarter-size wing ROM.
 *
 * Two pipeline stages.  The first finds the bird and the pixel's place in bird space; the
 * second paints it.  The three outputs come two clocks after the pixel goes in.
 * Signed values are 32 bits wide (see fp_signed.vh).
 * Matches bird_plane() in model/fancy.py bit for bit.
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
    input  wire [10:0] frame,
    input  wire [4:0]  watch,               // a bird's number: flag the pixel at its center
    output wire        watch_here,          // (this one is not delayed: it is about the pixel going in)
    output reg         opaque,              // two clocks after the pixel goes in
    output reg  [17:0] paint,
    output reg  [17:0] light
);
`include "fp_signed.vh"
`include "fp_colors.vh"
`include "fp_bird_plane_tables.vh"

    // Per-plane constants (PLANES in the model).
    localparam INVERSE_SHIFT = (PLANE == 1) ? 4 : (PLANE == 2) ? 3 : 2;    // 1/size = inverse << INVERSE_SHIFT
    localparam SWAY_X_SHIFT    = (PLANE == 1) ? 5 : 4;
    localparam SWAY_FLAP_SHIFT = (PLANE == 3) ? 5 : 6;
    localparam SWAY_Y_SHIFT    = (PLANE == 1) ? 5 : (PLANE == 2) ? 4 : 3;
    localparam WING_TURNS      = (PLANE == 3);                             // one flat wing picture, turned per pixel
    localparam WING_SHIFT      = (PLANE == 1) ? 2 : 1;                     // log2 of the pose pictures' texel size
    localparam WING_COLUMNS    = (PLANE == 1) ? 20 : 40;
    localparam WING_ROWS       = (PLANE == 1) ? 26 : 52;
    localparam signed [31:0] EDGE_REACH = (PLANE == 3) ? 32'sd0 : 32'sd1;  // edge lines are wider on small birds
    localparam signed [31:0] TIP_Y      = -32'sd35;

    // ------------------------------------------------------------------ scroll
    // The world moves 5/16 pixel left and 15/64 pixel down per frame, times the plane number.
    wire [14:0] scroll_x_product = frame * (5 * PLANE);
    wire [16:0] scroll_y_product = frame * (15 * PLANE);
    wire [10:0] scroll_x_long    = scroll_x_product[14:4];
    wire [10:0] scroll_y_long    = scroll_y_product[16:6];
    wire [9:0]  scroll_x = (scroll_x_long >= 11'd1280) ? scroll_x_long - 11'd1280 :
                           (scroll_x_long >= 11'd640)  ? scroll_x_long - 11'd640  : scroll_x_long[9:0];
    wire [8:0]  scroll_y = (scroll_y_long >= 11'd960)  ? scroll_y_long - 11'd960  :
                           (scroll_y_long >= 11'd480)  ? scroll_y_long - 11'd480  : scroll_y_long[8:0];

    wire [10:0]        world_x_long = pixel_x + scroll_x;
    wire [9:0]         world_x      = (world_x_long >= 11'd640) ? world_x_long - 11'd640 : world_x_long[9:0];
    wire [10:0]        world_y_long = {2'b0, pixel_y} + 11'd480 - {2'b0, scroll_y};          // kept positive
    wire [8:0]         world_y      = (world_y_long >= 11'd480) ? world_y_long - 11'd480 : world_y_long[8:0];

    // ------------------------------------------------------------------ which bird
    wire       hit_now;
    wire [4:0] bird_number;
    wire [9:0] bird_x0;
    wire [8:0] bird_y0;
    wire [4:0] bird_inverse;
    wire [7:0] bird_phase, bird_spin;
    wire [1:0] bird_beat, bird_turn;

    generate
        if (PLANE == 1) begin : plane
            fp_bird_select_1 select (.world_x(world_x), .world_y(world_y), .hit(hit_now), .number(bird_number), .x0(bird_x0), .y0(bird_y0),
                .inverse(bird_inverse), .phase(bird_phase), .spin(bird_spin), .beat(bird_beat), .turn(bird_turn));
        end else if (PLANE == 2) begin : plane
            fp_bird_select_2 select (.world_x(world_x), .world_y(world_y), .hit(hit_now), .number(bird_number), .x0(bird_x0), .y0(bird_y0),
                .inverse(bird_inverse), .phase(bird_phase), .spin(bird_spin), .beat(bird_beat), .turn(bird_turn));
        end else begin : plane
            fp_bird_select_3 select (.world_x(world_x), .world_y(world_y), .hit(hit_now), .number(bird_number), .x0(bird_x0), .y0(bird_y0),
                .inverse(bird_inverse), .phase(bird_phase), .spin(bird_spin), .beat(bird_beat), .turn(bird_turn));
        end
    endgenerate

    // ------------------------------------------------------------------ animation phases and sway
    // A short triangular bump around 'center' of an 8-bit phase.
    function automatic [4:0] pulse(input [7:0] phase, input [7:0] center, input [7:0] width);
        reg [7:0] difference, distance;
        begin
            difference = phase - center;
            distance   = difference[7] ? 8'd0 - difference : difference;
            pulse      = (width > distance) ? width - distance : 5'd0;
        end
    endfunction

    // Wing beats per loop: 28, 32, 36 or 40.  Rocks of the pyramid per loop: 4..7.
    wire signed [31:0] minus_frame = -s32({21'd0, frame});
    wire signed [31:0] half_back   = minus_frame >>> 1;
    wire [7:0]  beat_extra  = (bird_beat == 2'd0) ? half_back[7:0] : (bird_beat == 2'd1) ? 8'd0 :
                              (bird_beat == 2'd2) ? frame[8:1]     : frame[7:0];
    wire [7:0]  flap_now    = {frame[5:0], 2'b0} + beat_extra + bird_phase;      // 256 per wing beat
    wire [12:0] turn_product = bird_turn * frame;
    wire [7:0]  spin_now    = frame[8:1] + turn_product[10:3] + bird_spin;       // 256 per rock of the pyramid

    wire [10:0] slow_frame  = frame - {3'b0, frame[10:3]};
    wire signed [31:0] sway_x_wave    = triangle(frame[8:1] + bird_phase);
    wire signed [31:0] sway_flap_wave = triangle(flap_now - 8'd37);
    wire signed [31:0] sway_y_wave    = triangle(slow_frame[7:0] + bird_spin);
    wire signed [31:0] sway_x = ENABLE_SWAY ? (sway_x_wave >>> SWAY_X_SHIFT) : 32'sd0;
    wire signed [31:0] sway_y = ENABLE_SWAY ? (sway_flap_wave >>> SWAY_FLAP_SHIFT) + (sway_y_wave >>> SWAY_Y_SHIFT) : 32'sd0;

    // ------------------------------------------------------------------ into bird space
    // Offset from the bird's center, wrapped around the world.
    wire signed [31:0] raw_x  = s32({22'd0, world_x}) - s32({22'd0, bird_x0});
    wire signed [31:0] raw_y  = s32({23'd0, world_y}) - s32({23'd0, bird_y0});
    wire signed [31:0] wrap_x = (raw_x >= 32'sd320)  ? raw_x - 32'sd640 : (raw_x < -32'sd320) ? raw_x + 32'sd640 : raw_x;
    wire signed [31:0] wrap_y = (raw_y >= 32'sd240)  ? raw_y - 32'sd480 : (raw_y < -32'sd240) ? raw_y + 32'sd480 : raw_y;
    wire signed [31:0] offset_x_long = wrap_x - sway_x;
    wire signed [31:0] offset_y_long = wrap_y - sway_y;
    assign watch_here = hit_now && bird_number == watch && offset_x_long == 32'sd0 && offset_y_long == 32'sd0;
    wire signed [31:0] offset_x = sx9(offset_x_long[8:0]);     // inside a bird's box these fit nine bits
    wire signed [31:0] offset_y = sx9(offset_y_long[8:0]);

    // Divide by the bird's size (multiply by its 5-bit reciprocal); keep three fraction bits.
    wire signed [31:0] inverse  = ENABLE_SCALE ? s32({27'd0, bird_inverse}) : 32'sd16;
    wire signed [31:0] scaled_x = offset_x * inverse;
    wire signed [31:0] scaled_y = offset_y * inverse;
    wire signed [31:0] fine_u   = (scaled_x <<< INVERSE_SHIFT) >>> 3;
    wire signed [31:0] fine_v   = (scaled_y <<< INVERSE_SHIFT) >>> 3;

    // The body rocks a few degrees with the spin: a small-angle rotation as two shears.
    wire [7:0]         tilt_phase = spin_now + 8'd16;
    wire signed [31:0] tilt       = ENABLE_TILT ? tilt_rom(tilt_phase[7:4]) : 32'sd0;            // sixteenths of a radian, -3..0
    wire signed [31:0] tilt_v     = tilt * fine_v;
    wire signed [31:0] tilt_u     = tilt * fine_u;
    wire signed [31:0] turned_u   = fine_u + (tilt_v >>> 4) + 32'sd4;
    wire signed [31:0] turned_v   = fine_v - (tilt_u >>> 4) + 32'sd4;

    // The tip's sparkle: a glint whose arms flare now and then.
    wire [7:0]  frame_times_3 = frame[7:0] + {frame[6:0], 1'b0};
    wire [4:0]  tip_pulse     = pulse(frame_times_3 + bird_phase, 8'd64, 8'd24);

    // ------------------------------------------------------------------ between the stages
    // What the painting needs about this pixel: whether a bird is here, where in bird space,
    // and that bird's wing, spin and sparkle.
    reg        hit;
    reg [8:0]  u_held, v_held;
    reg [7:0]  flap_phase, spin_phase;
    reg [4:0]  tip_arm;
    always @(posedge clk) begin
        hit        <= hit_now;
        u_held     <= turned_u[11:3];
        v_held     <= turned_v[11:3];
        flap_phase <= flap_now;
        spin_phase <= spin_now;
        tip_arm    <= 5'd2 + {2'b0, tip_pulse[4:2]};
    end
    wire signed [31:0] u = sx9(u_held);                                    // bird space: x right, y down, about +-120
    wire signed [31:0] v = sx9(v_held);

    // ------------------------------------------------------------------ wings
    // The left wing mirrors the right.  The near plane has one picture of the wing lying flat,
    // at full resolution in seven shades, and turns it about the shoulder: each pixel is rotated
    // back into the picture by the wing's angle, one of sixteen through a beat.  The other two
    // planes have five pictures of the whole wing at lower resolution, played forward and back.
    wire signed [31:0] abs_u = u[31] ? -u : u;
    wire               wing_opaque;
    wire [17:0]        wing_color;
    generate
        if (WING_TURNS) begin : wings
            wire [7:0]         angle_phase = flap_phase + 8'd8;
            wire signed [31:0] turn_cos    = wing_cos(angle_phase[7:4]);       // 5 fraction bits
            wire signed [31:0] turn_sin    = wing_sin(angle_phase[7:4]);
            wire signed [31:0] reach_x_long = abs_u - SHOULDER_X;             // from the shoulder, in bird space
            wire signed [31:0] reach_y_long = v     - SHOULDER_Y;
            wire signed [31:0] reach_x     = sx9(reach_x_long[8:0]);
            wire signed [31:0] reach_y     = sx9(reach_y_long[8:0]);
            wire signed [31:0] along_sum   = turn_cos * reach_x + turn_sin * reach_y;
            wire signed [31:0] down_sum    = turn_cos * reach_y - turn_sin * reach_x;
            wire signed [31:0] texel_x     = (along_sum >>> 5) - FLAT_X0;      // in the picture
            wire signed [31:0] texel_y     = (down_sum  >>> 5) - FLAT_Y0;
            wire               in_rom      = ENABLE_WINGS && hit && texel_x >= 32'sd0 && texel_x < 32'sd80 && texel_y >= 32'sd0 && texel_y < 32'sd50;
            wire [2:0]         rom_texel;
            fp_wing_flat rom (.row(texel_y[5:0]), .column(texel_x[6:0]), .texel(rom_texel));
            wire [2:0]         texel       = in_rom ? rom_texel : 3'd0;
            assign wing_opaque = texel != 3'd0;
            assign wing_color  = wing_flat_palette(texel);
        end else begin : wings
            wire [8:0]         pose_sum  = {1'b0, flap_phase} + 9'd16;
            wire [2:0]         pose      = wing_pose(pose_sum[7:5]);
            wire signed [31:0] texel_x   = (abs_u - 32'sd8)  >>> WING_SHIFT;
            wire signed [31:0] texel_y   = (v     + 32'sd64) >>> WING_SHIFT;
            wire               in_rom    = ENABLE_WINGS && hit && texel_x >= 32'sd0 && texel_x < WING_COLUMNS && texel_y >= 32'sd0 && texel_y < WING_ROWS;
            wire [1:0]         rom_texel;
            if (PLANE == 1) begin : far
                fp_wing_rom_far rom (.pose(pose), .row(texel_y[5:0]), .column(texel_x[5:0]), .texel(rom_texel));
            end else begin : middle
                fp_wing_rom     rom (.pose(pose), .row(texel_y[5:0]), .column(texel_x[5:0]), .texel(rom_texel));
            end
            wire [1:0]         texel     = in_rom ? rom_texel : 2'd0;
            assign wing_opaque = texel != 2'd0;
            assign wing_color  = wing_palette(texel);
        end
    endgenerate

    // ------------------------------------------------------------------ pyramid
    wire signed [31:0] left_x, left_y, front_x, front_y, right_x, right_y;
    wire signed [31:0] slope_tip_left, slope_tip_front, slope_tip_right, slope_bottom_left, slope_bottom_right;
    wire               wide_face;
    fp_crystal_rom crystal_rom (.step(spin_phase[7:3]), .lx(left_x), .ly(left_y), .mx(front_x), .my(front_y),
        .rx(right_x), .ry(right_y), .s_tl(slope_tip_left), .s_tf(slope_tip_front), .s_tr(slope_tip_right),
        .s_bl(slope_bottom_left), .s_br(slope_bottom_right), .wide(wide_face));

    // Clamp a distance to 0..127 so the edge multipliers stay 8 x 8.
    function automatic signed [31:0] clamp7(input signed [31:0] value);
        clamp7 = value[31] ? 32'sd0 : (value > 32'sd127) ? 32'sd127 : value;
    endfunction

    wire signed [31:0] below_tip     = v - TIP_Y;
    wire signed [31:0] rows_down     = clamp7(below_tip);
    wire signed [31:0] from_left     = u - left_x;
    wire signed [31:0] from_front    = u - front_x;
    wire               left_of_front = u < front_x;
    wire signed [31:0] along         = clamp7(left_of_front ? from_left : from_front);     // along the bottom edge
    wire signed [31:0] product_tl    = slope_tip_left  * rows_down;
    wire signed [31:0] product_tf    = slope_tip_front * rows_down;
    wire signed [31:0] product_tr    = slope_tip_right * rows_down;
    wire signed [31:0] product_bottom = (left_of_front ? slope_bottom_left : slope_bottom_right) * along;
    wire signed [31:0] edge_tl       = product_tl >>> 6;                   // x of each edge from the tip, on this row
    wire signed [31:0] edge_tf       = product_tf >>> 6;
    wire signed [31:0] edge_tr       = product_tr >>> 6;
    wire signed [31:0] edge_bottom   = (left_of_front ? left_y : front_y) + (product_bottom >>> 6);

    wire on_left_side = u < edge_tf;
    wire in_pyramid = ENABLE_PYRAMID && hit && below_tip >= 32'sd0  && u >= edge_tl          && u <= edge_tr          && v <= edge_bottom;
    wire outline    = ENABLE_PYRAMID && hit && below_tip >= -32'sd2 && u >= edge_tl - 32'sd2 && u <= edge_tr + 32'sd2 && v <= edge_bottom + 32'sd2;
    wire left_face  = in_pyramid &&  on_left_side;
    wire right_face = in_pyramid && !on_left_side;

    // Face shading: a gradient across each face, a bright rim along the bottom, a sliver by the outer edge.
    wire signed [31:0] across_clamped = clamp7(from_left);
    wire [7:0]         across_left = across_clamped[7:0];
    wire [9:0]         across_left_3 = {2'b0, across_left} + {1'b0, across_left, 1'b0};
    wire [5:0]         left_ramp   = wide_face ? across_left_3[9:4] : across_left[7:2];
    wire [2:0]         left_step   = (left_ramp > 6'd7) ? 3'd7 : left_ramp[2:0];
    wire signed [31:0] right_ramp  = (from_front + v + 32'sd14) >>> 3;
    wire [2:0]         right_step  = right_ramp[31] ? 3'd0 : (right_ramp > 32'sd7) ? 3'd7 : right_ramp[2:0];
    wire               rim         = v > edge_bottom - 32'sd4;

    // Light inside: the white ray in from the left, the spectrum out to the right.
    wire signed [31:0] tip_clamped = clamp7(-u);
    wire [7:0]         left_of_tip = tip_clamped[7:0];
    wire [9:0]         ray_drop    = {2'b0, left_of_tip} + {left_of_tip, 2'b0};
    wire signed [31:0] ray_y       = -32'sd2 + s32({26'd0, ray_drop[9:4]});
    wire signed [31:0] ray_miss    = v - ray_y;
    wire               ray         = ENABLE_INSIDE && left_face && u <= 32'sd0 && ray_miss >= -32'sd1 && ray_miss <= 32'sd1;

    wire signed [31:0] rise = (v + 32'sd2) <<< 4;
    wire signed [31:0] u_1 = u, u_2 = u <<< 1, u_3 = u_1 + u_2, u_4 = u <<< 2, u_5 = u_4 + u_1;
    wire [3:0] band_count = {3'b0, rise >= -u_3} + {3'b0, rise >= -u_2} + {3'b0, rise >= -u_1} + {3'b0, rise >= 32'sd0}
                          + {3'b0, rise >= u_1}  + {3'b0, rise >= u_2}  + {3'b0, rise >= u_3}  + {3'b0, rise >= u_4} + {3'b0, rise >= u_5};
    wire       rainbow = ENABLE_INSIDE && right_face && u > 32'sd0 && band_count >= 4'd1 && band_count <= 4'd8;
    wire [3:0] band    = band_count - 4'd1;

    wire [17:0] left_shade  = ray ? ((ray_miss == 32'sd0) ? C_FFFFFF : C_8EECFF) :
                              (u - edge_tl <= 32'sd4 && v < -32'sd12) ? C_D0F6FF :
                              rim ? C_39D8F4 : left_gradient(left_step);
    wire [17:0] right_shade = rainbow ? spectrum(band[2:0]) :
                              (edge_tr - u <= 32'sd4 && v < -32'sd6) ? C_C9A0EE :
                              rim ? C_E884F0 : right_gradient(right_step);

    // Bright lines on the edges, dark ink around the whole pyramid.
    function automatic close_to(input signed [31:0] difference, input signed [31:0] reach);
        close_to = difference >= -reach && difference <= reach;
    endfunction
    wire near_edge = close_to(u - edge_tl, EDGE_REACH) || close_to(u - edge_tf, EDGE_REACH)
                  || close_to(u - edge_tr, EDGE_REACH) || close_to(v - edge_bottom, EDGE_REACH);
    wire [17:0] crystal = (in_pyramid && near_edge) ? (on_left_side ? C_CEFFFF : C_FFE1FF) :
                          on_left_side ? left_shade : right_shade;

    wire        opaque_now = wing_opaque || outline;
    wire [17:0] paint_now  = outline ? (in_pyramid ? crystal : C_0A0925) : wing_color;

    // ------------------------------------------------------------------ glints
    // Two glints, added on top, which may spill outside the pyramid: a sparkle on the tip that
    // flares now and then, and a small steady one where the ray meets the spectrum.
    function automatic signed [31:0] magnitude(input signed [31:0] value);
        magnitude = value[31] ? -value : value;
    endfunction
    // A small four-point glint: horizontal arm 'arm', vertical arm a little longer.
    function automatic plus(input signed [31:0] du, input signed [31:0] dv, input [4:0] arm);
        plus = (dv == 32'sd0 && magnitude(du) <= s32({27'd0, arm}))
            || (du == 32'sd0 && magnitude(dv) <= s32({27'd0, arm}) + s32({29'd0, arm[4:2]}) + 32'sd1);
    endfunction

    wire signed [31:0] from_tip_y   = v - TIP_Y;
    wire signed [31:0] from_heart_y = v + 32'sd2;
    wire glint = ENABLE_GLINTS && hit && (plus(u, from_tip_y, tip_arm) || plus(u, from_heart_y, 5'd2));

    always @(posedge clk) begin
        opaque <= opaque_now;
        paint  <= paint_now;
        light  <= glint ? C_FFFFFF : 18'd0;
    end

endmodule

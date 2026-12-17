/*
 * A shooting star, drawn from two distances measured from its head:
 *
 *   along  : pixels along its path, positive ahead of the head (14 bits of two's complement)
 *   across : quarter pixels to either side of the path (no sign: both sides look the same)
 *
 * fp_shooting_star works both out from the pixel position; nothing here knows where on the
 * screen the star is or which way it flies.
 *
 * The star is three lights added together:
 *
 *   white   a thin core along the tail, and a four-point glint on the head
 *   tail    a paler sheath around the core, and a blue glow around the part nearest the head
 *   head    a small diamond of light-blue glow, brightest at the head itself
 *
 * Brightness is a level (0 = full, each step about 0.71 times dimmer, OFF = dark; see
 * fp_levels.vh), so dimming a color is a shift and there is no multiplier.
 *
 * Output: the light to add, saturated at 63 per channel.  Purely combinational.
 * Signed values are 32 bits wide (see fp_signed.vh).
 * Matches the drawing half of star_pixels() in model/prismania.py bit for bit.
 */
`default_nettype none

module fp_streak (
    input  wire        on,                  // the star is flying
    input  wire [13:0] along,               // two's complement
    input  wire [15:0] across,
    input  wire [9:0]  length,              // the length of the tail, pixels
    output wire [17:0] light                // {red[5:0], green[5:0], blue[5:0]}
);
`include "fp_signed.vh"
`include "fp_levels.vh"
`include "fp_colors.vh"
`include "fp_streak_tables.vh"

    // ==========================================================================================
    // Along the tail
    // ==========================================================================================
    //
    // 'behind' is how far this pixel is behind the head: 0 at the head, 'length' at the tip of
    // the tail, negative in front of the head.
    //
    // The tail narrows toward its tip in four steps, so the only thing its width needs to know
    // is which quarter of the tail the pixel is in: 0 next to the head, 3 at the tip.  A quarter
    // and a half of the length are shifts, three quarters is their sum, and the quarter number
    // is how many of those three marks the pixel has passed.

    wire signed [31:0] ahead     = sx14(along);
    wire signed [31:0] behind    = -ahead;
    wire signed [31:0] quarter_1 = s32({24'd0, length[9:2]});      // a quarter of the length
    wire signed [31:0] quarter_2 = s32({23'd0, length[9:1]});      // half
    wire signed [31:0] quarter_3 = quarter_1 + quarter_2;          // three quarters
    wire signed [31:0] quarter_4 = s32({22'd0, length});           // all of it
    wire [1:0]         quarter   = {1'b0, behind >= quarter_1}
                                 + {1'b0, behind >= quarter_2}
                                 + {1'b0, behind >= quarter_3};

    // ==========================================================================================
    // The tail
    // ==========================================================================================
    //
    //   tail   the pixel is level with the tail: between the head and the tip
    //   core   ... and within the white core, whose half width shrinks from three quarter-pixels
    //          beside the head to nothing at the tip (streak_core)
    //   mid    ... and within the paler sheath around the core, 8 down to 2 quarter-pixels
    //          (streak_mid)
    //   glow   near the head: from 8 pixels in front of it to 90 behind, out to 6 pixels
    //          (24 quarter-pixels) to either side

    wire        tail = on && behind >= 32'sd0 && behind < quarter_4;
    wire        core = tail && across <= {12'b0, streak_core(quarter)};
    wire        mid  = tail && across <= {12'b0, streak_mid(quarter)};
    wire        glow = on && behind > -32'sd8 && behind < 32'sd90 && across < 16'd24;

    // ==========================================================================================
    // The head
    // ==========================================================================================
    //
    // A small diamond of glow around the head.  A diamond is the set of points whose distances
    // along and across ADD UP to less than its size, so it needs no squares:
    //
    //   left_over = 14 - |along| - across / 4          (pixels; across / 4 turns quarter-pixels to pixels)
    //
    // is 14 at the head, falls by one for each pixel away from it in either direction, and is
    // 0 or less outside the diamond.  Limited to 0..15 it is 'nearness', which a table turns
    // into a brightness (streak_head_level).
    //
    // On top of the diamond, a four-point glint in white: a short bar along the path (4 pixels
    // each way from the head, under a pixel to either side) and a longer one across it (the
    // head's own column, out to 6 pixels on either side).

    wire signed [31:0] along_size = ahead[31] ? behind : ahead;    // |along|
    wire signed [31:0] left_over  = 32'sd14 - along_size - s32({18'd0, across[15:2]});
    wire [3:0]         nearness   = left_over[31]          ? 4'd0  :
                                    (left_over > 32'sd15) ? 4'd15 :
                                                            left_over[3:0];
    wire               glint      = on && ((along_size <= 32'sd4 && across < 16'd4)
                                        || (along == 14'd0 && across < 16'd24));

    // ==========================================================================================
    // The three lights
    // ==========================================================================================
    //
    //   white   the core and the glint, at full brightness
    //   tail    the sheath in pale blue, two steps down from full; outside the sheath the glow in
    //           a deeper blue, fading with the pixels to the side (streak_glow_level; 6 pixels
    //           and beyond is dark)
    //   head    the diamond in light blue, by nearness

    wire [3:0]  white_level = (core || glint) ? 4'd0 : OFF;
    wire [17:0] tail_color  = mid ? C_88BDFF : C_367EFF;
    wire [3:0]  tail_level  = mid  ? 4'd2 :
                              glow ? streak_glow_level((across[15:2] > 14'd7) ? 3'd7 : across[4:2]) :
                                     OFF;
    wire [3:0]  head_level  = on ? streak_head_level(nearness) : OFF;

    wire [17:0] white_term  = at_level(C_FFFFFF,   white_level);
    wire [17:0] tail_term   = at_level(tail_color, tail_level);
    wire [17:0] head_term   = at_level(C_8ECFFF,   head_level);

    // Each channel is the sum of the three, stopped at full brightness.  Three 6-bit numbers
    // can add up to 189, so the sum is 8 bits wide.
    function automatic [5:0] saturate(input [7:0] sum);
        saturate = (sum > 8'd63) ? 6'd63 : sum[5:0];
    endfunction

    assign light = {saturate({2'b0, white_term[17:12]} + {2'b0, tail_term[17:12]} + {2'b0, head_term[17:12]}),
                    saturate({2'b0, white_term[11:6]}  + {2'b0, tail_term[11:6]}  + {2'b0, head_term[11:6]}),
                    saturate({2'b0, white_term[5:0]}   + {2'b0, tail_term[5:0]}   + {2'b0, head_term[5:0]})};

endmodule

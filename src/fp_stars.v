/*
 * The star field.
 *
 * No list of stars is stored anywhere.  The sky is divided into a lattice of 16 x 16 pixel
 * cells, and a hash of a cell's address decides everything about it: whether it holds a star,
 * which kind, where in the cell the star sits, its tint and the phase of its twinkle.  The same
 * cell always hashes to the same answer, so the stars stay put on the lattice, and the lattice
 * as a whole drifts slowly left and down.
 *
 * Three kinds of star:
 *
 *   faint      one pixel that pulses gently                        (about 59 cells in 100)
 *   haloed     one bright pixel with a dim pixel on each side      (about 3 in 100)
 *   glinting   a four-armed cross whose arms grow and shrink,
 *              inside a dim diamond                                (fewer than 1 in 100)
 *
 * The remaining cells are empty.
 *
 * Purely combinational: a function of the pixel position and the frame number.
 * Matches stars() in model/prismania.py bit for bit.
 * Signed values are 32 bits wide (see fp_signed.vh).
 */
`default_nettype none

module fp_stars (
    input  wire [9:0]  pixel_x,
    input  wire [8:0]  pixel_y,
    input  wire [14:0] frame,
    output wire [17:0] light                // the light to add: {red[5:0], green[5:0], blue[5:0]}
);
`include "fp_signed.vh"
`include "fp_levels.vh"
`include "fp_hash.vh"
`include "fp_stars_tables.vh"

    // ==========================================================================================
    // The drifting lattice
    // ==========================================================================================
    //
    // World coordinates are screen coordinates plus the drift.  Adding to x moves the stars
    // left, one pixel every 16 frames; subtracting from y moves them down, one pixel every 32
    // frames.  Both are 10 bits and wrap, so the world is 1024 pixels (64 cells) each way.
    //
    // The drift is 10 bits too, so it wraps exactly when the stars have gone once around that
    // world: after 16,384 frames across (frame[13:4]) and 32,768 down (frame[14:5]).  That is why
    // the frame counter is 15 bits when the prisms need only 11: with fewer the star field would
    // jump back every time the counter wrapped.
    //
    // The upper six bits of each coordinate are the cell's address and the lower four are the
    // pixel's place inside the cell.  The hash of the address is the cell's "random" number; the
    // constant only makes this hash different from the others in the design.

    wire [9:0]  world_x = pixel_x + frame[13:4];
    wire [9:0]  world_y = {1'b0, pixel_y} - frame[14:5];
    wire [15:0] hash    = hash16({4'd0, world_x[9:4], world_y[9:4]}, 16'h3A71);

    // ==========================================================================================
    // What the cell holds
    // ==========================================================================================
    //
    // The hash's upper byte picks the kind: 150 values of 256 a faint star, 8 a haloed one, 2 a
    // glinting one, and the other 96 nothing.

    wire [7:0]  kind     = hash[15:8];
    wire        faint    = kind < 8'd150;
    wire        haloed   = kind >= 8'd150 && kind < 8'd158;
    wire        glinting = kind >= 8'd158 && kind < 8'd160;

    // Where the star sits in its cell.  A faint star may be anywhere (0..15 each way).  The
    // brighter kinds stay four pixels inside the cell (4..11) so their halo and arms fit in it:
    // a star is only ever drawn from its own cell, so nothing may cross into a neighbor.
    wire [3:0]  star_x   = faint ? hash[3:0] : 4'd4 + {1'b0, hash[2:0]};
    wire [3:0]  star_y   = faint ? hash[7:4] : 4'd4 + {1'b0, hash[5:3]};

    // ==========================================================================================
    // This pixel's distance from the star
    // ==========================================================================================
    //
    // The offset from the star each way (-15..15), and its size without the sign.

    wire signed [31:0] offset_x        = s32({28'd0, world_x[3:0]}) - s32({28'd0, star_x});
    wire signed [31:0] offset_y        = s32({28'd0, world_y[3:0]}) - s32({28'd0, star_y});
    wire signed [31:0] distance_x_wide = offset_x[31] ? -offset_x : offset_x;
    wire signed [31:0] distance_y_wide = offset_y[31] ? -offset_y : offset_y;
    wire [4:0]         distance_x      = distance_x_wide[4:0];
    wire [4:0]         distance_y      = distance_y_wide[4:0];

    // ==========================================================================================
    // The twinkle
    // ==========================================================================================
    //
    // A counter that steps every 8 frames, offset by six bits of the hash so that no two stars
    // keep time.  Two of its bits give four steps of 128 frames each, about two seconds a step.
    // Each kind of star reads its brightness or its arm length from a four-entry table of that
    // step (fp_stars_tables.vh).

    wire [7:0]  twinkle_phase = frame[10:3] + {2'b0, hash[5:0]};
    wire [1:0]  twinkle       = twinkle_phase[5:4];
    wire [4:0]  arm           = {2'b0, star_arm(twinkle)};         // a glinting star's arm: 1, 2, 4, 2 pixels

    // ==========================================================================================
    // The star's pixels
    // ==========================================================================================
    //
    //   center     the star's own pixel
    //   on_arms    a glinting star's cross: along its row out to the arm's length, and along its
    //              column one pixel further
    //   halo       the dim surround: the four pixels touching a haloed star, or the diamond
    //              (|x| + |y| <= 4) around a glinting one where the cross is not
    //
    // Brightness is a level: 0 is full and OFF is dark (see fp_levels.vh).

    wire        center  = distance_x == 5'd0 && distance_y == 5'd0;
    wire        on_arms = (distance_y == 5'd0 && distance_x <= arm)
                       || (distance_x == 5'd0 && distance_y <= arm + 5'd1);

    wire [3:0]  level   = (faint    && center)  ? star_dim(twinkle)    :
                          (haloed   && center)  ? star_bright(twinkle) :
                          (glinting && on_arms) ? 4'd0                 :
                                                  OFF;

    wire        halo    = (haloed   && distance_x + distance_y == 5'd1)
                       || (glinting && !on_arms && distance_x + distance_y <= 5'd4);

    // The star itself is one of four tints (two more bits of the hash) dimmed to its level; the
    // halo is one fixed dim blue.  A star's own pixels and its halo never coincide, so choosing
    // between them is the same as adding them.
    assign light = halo ? STAR_HALO : at_level(star_tint(hash[7:6]), level);

endmodule

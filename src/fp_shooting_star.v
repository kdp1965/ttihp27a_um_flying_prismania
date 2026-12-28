/*
 * One shooting star.
 *
 * A star flies in a straight line across the screen, a bright head with a tail behind it.
 * What makes it cheap is that it may only fly along one of a small family of lines.  Then the
 * two numbers the drawing needs, how far a pixel is ALONG the path from the head and how far
 * to the SIDE of the path, are shifts and adds of the pixel position (and one multiplication
 * by a slope of 1 to 4), and the star's whole state is the nine bits of 'path' and its age:
 *
 *   path[8]    fast (32 pixels a frame) or slow (24)
 *   path[7]    flying leftward       } the picture is mirrored;
 *   path[6]    flying upward         } the arithmetic stays the same
 *   path[5:2]  the height at which it enters the screen, in steps of 8 pixels
 *   path[1:0]  how steeply it descends: 1/8, 2/8, 3/8 or 4/8 of a pixel per pixel
 *
 *   age        frames since it entered; 63 = not flying
 *
 * This module turns (pixel, path, age) into those two distances; fp_streak draws the star
 * from them.  The sequencer chooses the path and counts the age.
 *
 * Output: the light to add, saturated at 63 per channel.  Purely combinational.
 * Matches star_pixels() in model/prismania.py bit for bit.
 */
`default_nettype none

module fp_shooting_star (
    input  wire [9:0]  pixel_x,
    input  wire [9:0]  pixel_y,
    input  wire [5:0]  age,                 // frames since the star entered; 63 = not flying
    input  wire [8:0]  path,                // which line it flies along, and how fast (see above)
    input  wire        half_step,           // half-speed flight: it is half a frame's travel further on
    output wire [17:0] light                // {red[5:0], green[5:0], blue[5:0]}
);
    localparam [5:0] IDLE   = 6'd63;        // the age of a star that is not flying
    localparam [9:0] LENGTH = 10'd192;      // the length of the tail, pixels

    // ==========================================================================================
    // The star's own view of the screen
    // ==========================================================================================
    //
    // Every star is worked out as if it flew rightward and downward.  One that flies leftward
    // is the same star on a screen mirrored left to right, and one that flies upward the same
    // on a screen mirrored top to bottom: only these two coordinates know.

    wire [9:0]  forward  = path[7] ? 10'd639 - pixel_x : pixel_x;      // pixels along its direction of flight
    wire [9:0]  downward = path[6] ? 10'd479 - pixel_y : pixel_y;      // pixels down the screen as it sees it

    // ==========================================================================================
    // To the side: how far this pixel is from the path
    // ==========================================================================================
    //
    // The path is the line that enters at height 'entry' and descends 'slope' eighths of a pixel
    // for every pixel forward.  Heights are kept in eighths of a pixel so the slope needs no
    // fraction:
    //
    //   line   the path's height in this pixel's column    entry * 8 + forward * slope
    //   here   this pixel's own height                     downward * 8
    //   off    the distance between them, without its sign
    //
    // The distance is measured straight down the column, not at right angles to the path.  The
    // path is shallow, so the two differ by about a tenth at most.

    wire [2:0]  slope    = 3'd1 + {1'b0, path[1:0]};                   // 1..4 eighths of a pixel per pixel
    wire [7:0]  entry    = 8'd36 + {1'b0, path[5:2], 3'b0};            // 36, 44, ... 156 pixels
    wire [12:0] line     = {2'b0, entry, 3'b0} + forward * slope;
    wire [12:0] here     = {downward, 3'b0};
    wire [12:0] off      = (line >= here) ? line - here : here - line;

    // ==========================================================================================
    // Along: where the head has got to
    // ==========================================================================================
    //
    // The head moves 24 or 32 pixels forward every frame and is one step in on the star's first
    // frame, hence age + 1.  Times 32 is a shift by five; times 24 is 16 + 8, two shifts and an
    // add.  No multiplier.

    wire [6:0]  frames   = {1'b0, age} + 7'd1;
    wire [11:0] whole    = path[8] ? {frames, 5'b0}
                                   : {1'b0, frames, 4'b0} + {2'b0, frames, 3'b0};

    // At half speed the star's age counts every other frame (fp_sequencer.v), and in the frames
    // between it is drawn half a frame's travel on: 16 or 12 pixels.
    wire [11:0] half     = !half_step ? 12'd0 : path[8] ? 12'd16 : 12'd12;
    wire [11:0] head     = whole + half;

    // ==========================================================================================
    // The drawing
    // ==========================================================================================
    //
    // fp_streak wants the distance ahead of the head as a 14-bit two's complement number
    // (negative behind the head, where the tail is) and the distance to either side in quarter
    // pixels, which is 'off' with its lowest bit dropped.

    wire [13:0] along    = {4'b0, forward} - {2'b0, head};
    wire [15:0] across   = {4'b0, off[12:1]};

    fp_streak draw (
        .on     ( age != IDLE ),
        .along  ( along       ),
        .across ( across      ),
        .length ( LENGTH      ),
        .light  ( light       )
    );

endmodule

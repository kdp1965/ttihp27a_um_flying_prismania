/*
 * One shooting star.
 *
 * A star flies along one of a small family of lines, which is what makes it cheap: its two
 * coordinates are nothing but shifts and adds of the pixel position, with no state beyond
 * the nine bits of 'path' and the star's age.
 *
 *   path[8]    fast (32 pixels a frame) or slow (24)
 *   path[7]    flying leftward       } the picture is mirrored;
 *   path[6]    flying upward         } the arithmetic stays the same
 *   path[5:2]  the height at which it enters, in steps of 8 pixels
 *   path[1:0]  how steeply it descends: 1/8, 2/8, 3/8 or 4/8
 *
 *   age        frames since it entered; 63 = not flying
 *
 * Output: the light to add, saturated at 63.  Purely combinational.
 * Matches star_pixels() in model/fancy.py bit for bit.
 */
`default_nettype none

module fp_shooting_star (
    input  wire [9:0]  pixel_x,
    input  wire [9:0]  pixel_y,
    input  wire [5:0]  age,
    input  wire [8:0]  path,
    output wire [17:0] light
);
    localparam [5:0] IDLE   = 6'd63;
    localparam [9:0] LENGTH = 10'd192;      // the tail

    // Pixels along its direction of flight and down the screen as it sees it.
    wire [9:0]  forward  = path[7] ? 10'd639 - pixel_x : pixel_x;
    wire [9:0]  downward = path[6] ? 10'd479 - pixel_y : pixel_y;

    // The path's height in this column, and how far this pixel is from it, in eighths of a pixel.
    wire [2:0]  slope    = 3'd1 + {1'b0, path[1:0]};
    wire [7:0]  entry    = 8'd36 + {1'b0, path[5:2], 3'b0};
    wire [12:0] line     = {2'b0, entry, 3'b0} + forward * slope;
    wire [12:0] here     = {downward, 3'b0};
    wire [12:0] off      = (line >= here) ? line - here : here - line;

    // Where the head has got to: 24 or 32 pixels for every frame of age.
    wire [6:0]  frames   = {1'b0, age} + 7'd1;
    wire [11:0] head     = path[8] ? {frames, 5'b0} : {1'b0, frames, 4'b0} + {2'b0, frames, 3'b0};

    // The drawing wants the distance ahead of the head (two's complement) and the distance to
    // either side in quarter pixels.
    wire [13:0] along    = {4'b0, forward} - {2'b0, head};
    wire [15:0] across   = {4'b0, off[12:1]};

    fp_streak draw (.on(age != IDLE), .along(along), .across(across), .length(LENGTH), .light(light));

endmodule

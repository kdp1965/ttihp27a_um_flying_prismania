/*
 * The nebula: a 21 x 16 grid of blue and red (one entry per 32 pixels), blended bilinearly
 * in eighths of a cell.  Green never reaches the first dither threshold, so it is half of red.
 *
 * A pixel needs the four grid entries at the corners of its cell, but they change only once
 * per 32 pixels, so one table lookup is shared out over time:
 *
 *   - Each grid column is first blended down its two entries for this line (top and bottom of
 *     the cell row), giving one "column value" per column.
 *   - A pixel is then blended across between the column values to its left and right.
 *   - While the scan crosses a cell, the column two to the right is prepared: its top entry is
 *     fetched on the cell's first pixel and its bottom entry on the second.  At the end of the
 *     cell the column values shift along: right becomes left, the prepared one becomes right.
 *   - The last two cells of horizontal blanking prepare columns 0 and 1 of the next line.
 *
 * That needs the full 800 x 525 raster on pixel_x / pixel_y, one pixel per clock (800 is
 * exactly 25 cells).  Blending down and then across gives exactly the same number as blending
 * across and then down, so this matches sky() in model/fancy.py bit for bit.
 * Signed values are 32 bits wide (see fp_tables.vh).
 */
`default_nettype none

module fp_sky (
    input  wire        clk,
    input  wire [9:0]  pixel_x,             // 0..799, visible below 640
    input  wire [9:0]  pixel_y,             // 0..524, visible below 480
    output wire [17:0] color
);
`include "fp_tables.vh"

    localparam LAST_Y = 10'd524;

    wire [4:0] column      = pixel_x[9:5];              // the cell being crossed, 0..24; 20 and up are blanking
    wire [4:0] place       = pixel_x[4:0];              // pixel within the cell
    wire [3:0] step_x      = {1'b0, pixel_x[4:2]};      // eighths of a cell

    // Which column to prepare, and for which line: two ahead, wrapping into the next line.
    wire       for_next_line = column >= 5'd23;
    wire [4:0] prepare_column = for_next_line ? column - 5'd23 : column + 5'd2;
    wire [9:0] next_y      = (pixel_y == LAST_Y) ? 10'd0 : pixel_y + 10'd1;
    wire [9:0] prepare_y   = for_next_line ? next_y : pixel_y;
    wire [3:0] prepare_step = {1'b0, prepare_y[4:2]};   // eighths of a cell, down

    // The one lookup: the column's top entry on the cell's first pixel, its bottom entry after.
    // Entries are {blue[3:0], red[2:0]}.
    wire [3:0] lookup_row = prepare_y[8:5] + {3'b0, place != 5'd0};
    wire [6:0] lookup     = sky_rom({lookup_row, prepare_column});

    // top * 8 + (bottom - top) * step: a column's value for this line, 0..8 times an entry.
    function automatic [6:0] down(input [3:0] top, input [3:0] bottom, input [3:0] step);
        reg signed [31:0] value;
        begin
            value = s32({25'd0, top, 3'b0}) + (s32({28'd0, bottom}) - s32({28'd0, top})) * s32({28'd0, step});
            down  = value[6:0];
        end
    endfunction

    reg [6:0]  held_top;                                // the prepared column's top entry
    reg [12:0] value_left, value_right, value_next;     // column values: {blue[6:0], red[5:0]}
    wire [6:0] down_blue = down(held_top[6:3], lookup[6:3], prepare_step);
    wire [6:0] down_red  = down({1'b0, held_top[2:0]}, {1'b0, lookup[2:0]}, prepare_step);
    always @(posedge clk) begin
        if (place == 5'd0)
            held_top <= lookup;
        if (place == 5'd1)
            value_next <= {down_blue, down_red[5:0]};
        if (place == 5'd31) begin
            value_left  <= value_right;
            value_right <= value_next;
        end
    end

    // left * 8 + (right - left) * step, then drop the six fraction bits.
    function automatic [3:0] across(input [6:0] left, input [6:0] right, input [3:0] step);
        reg signed [31:0] value;
        begin
            value  = s32({22'd0, left, 3'b0}) + (s32({25'd0, right}) - s32({25'd0, left})) * s32({28'd0, step});
            across = value[9:6];
        end
    endfunction

    wire [3:0] blue   = across(value_left[12:6], value_right[12:6], step_x);
    wire [3:0] red    = across({1'b0, value_left[5:0]}, {1'b0, value_right[5:0]}, step_x);
    wire [5:0] blue_3 = {2'b0, blue} + {1'b0, blue, 1'b0};

    assign color = {{1'b0, red, 1'b0}, {2'b0, red}, blue_3};

endmodule

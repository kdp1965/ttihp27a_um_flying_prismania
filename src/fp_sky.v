/*
 * The nebula: a 41 x 31 grid (one entry per 16 pixels) of red and blue, blended bilinearly in
 * sixteenths of a cell.  Green is half of red, which keeps the cloud's purple.
 *
 * A pixel needs the four grid entries at the corners of its cell, but they change only once
 * per 16 pixels, so one table lookup is shared out over time:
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
 * exactly 50 cells).  Blending down and then across gives exactly the same number as blending
 * across and then down, so this matches sky() in model/fancy.py bit for bit.
 * Signed values are 32 bits wide (see fp_signed.vh).
 */
`default_nettype none

module fp_sky (
    input  wire        clk,
    input  wire [9:0]  pixel_x,             // 0..799, visible below 640
    input  wire [9:0]  pixel_y,             // 0..524, visible below 480
    output wire [17:0] color
);
`include "fp_signed.vh"
`include "fp_sky_tables.vh"

    localparam LAST_Y = 10'd524;

    wire [5:0] column      = pixel_x[9:4];              // the cell being crossed, 0..49; 40 and up are blanking
    wire [3:0] place       = pixel_x[3:0];              // pixel within the cell: sixteenths of it, across

    // Which column to prepare, and for which line: two ahead, wrapping into the next line.
    wire       for_next_line  = column >= 6'd48;
    wire [5:0] prepare_column = for_next_line ? column - 6'd48 : column + 6'd2;
    wire [9:0] next_y         = (pixel_y == LAST_Y) ? 10'd0 : pixel_y + 10'd1;
    wire [9:0] prepare_y      = for_next_line ? next_y : pixel_y;
    wire [3:0] prepare_step   = prepare_y[3:0];          // sixteenths of a cell, down

    // The one lookup: the column's top entry on the cell's first pixel, its bottom entry after.
    // Entries are {blue[4:0], red[2:0]}, each half the channel's value.
    wire [4:0]  lookup_row = prepare_y[8:4] + {4'b0, place != 4'd0};
    wire [7:0]  lookup     = sky_rom({lookup_row, prepare_column});

    // top * 16 + (bottom - top) * step: a column's value for this line, 0..16 times an entry.
    function automatic [8:0] down(input [4:0] top, input [4:0] bottom, input [3:0] step);
        reg signed [31:0] value;
        begin
            value = s32({23'd0, top, 4'b0}) + (s32({27'd0, bottom}) - s32({27'd0, top})) * s32({28'd0, step});
            down  = value[8:0];
        end
    endfunction

    reg [7:0]  held_top;                                // the prepared column's top entry
    reg [15:0] value_left, value_right, value_next;     // column values: {blue[8:0], red[6:0]}
    wire [8:0] down_blue = down(held_top[7:3],         lookup[7:3],         prepare_step);
    wire [8:0] down_red  = down({2'b0, held_top[2:0]}, {2'b0, lookup[2:0]}, prepare_step);
    always @(posedge clk) begin
        if (place == 4'd0)
            held_top <= lookup;
        if (place == 4'd1)
            value_next <= {down_blue, down_red[6:0]};
        if (place == 4'd15) begin
            value_left  <= value_right;
            value_right <= value_next;
        end
    end

    // left * 16 + (right - left) * step is 256 times an entry: drop seven bits for the channel value.
    function automatic [5:0] across(input [8:0] left, input [8:0] right, input [3:0] step);
        reg signed [31:0] value;
        begin
            value  = s32({19'd0, left, 4'b0}) + (s32({23'd0, right}) - s32({23'd0, left})) * s32({28'd0, step});
            across = value[12:7];
        end
    endfunction

    wire [5:0] blue = across(value_left[15:7],        value_right[15:7],        place);
    wire [5:0] red  = across({2'b0, value_left[6:0]}, {2'b0, value_right[6:0]}, place);

    assign color = {red, {1'b0, red[5:1]}, blue};

endmodule

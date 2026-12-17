/*
 * The nebula behind everything: a soft cloud of blue and purple that does not move.
 *
 * The cloud is far too smooth to need a value per pixel.  It is stored as a coarse grid, one
 * entry every 16 pixels each way (41 x 31 entries for the corners of 40 x 30 cells), and each
 * pixel is blended from the four entries at the corners of its cell (a bilinear blend), in
 * sixteenths of a cell.  An entry holds blue and red only; green is made from red.
 *
 * A pixel needs four grid entries, but they change only once per 16 pixels, so ONE table
 * lookup is shared out over time instead of four tables side by side:
 *
 *   - Each grid column is first blended DOWN between its two entries for this line (the top
 *     and the bottom of the cell row), giving one "column value" per column.
 *   - A pixel is then blended ACROSS between the column values to its left and its right.
 *   - While the scan crosses a cell, the column two to the right is prepared: its top entry is
 *     fetched on the cell's first pixel and its bottom entry on the second.  At the end of the
 *     cell the column values shift along: right becomes left, the prepared one becomes right.
 *   - The last two cells of horizontal blanking prepare columns 0 and 1 of the next line.
 *
 * That is why pixel_x / pixel_y must scan the full 800 x 525 raster, one pixel per clock,
 * blanking included: the registers are stepped by the scan itself (800 is exactly 50 cells).
 * Nothing here is reset; whatever the registers hold at power-up is replaced within one line.
 *
 * Blending down and then across gives exactly the same number as blending across and then
 * down, so this matches sky() in model/prismania.py bit for bit.
 * Signed values are 32 bits wide (see fp_signed.vh).
 */
`default_nettype none

module fp_sky (
    input  wire        clk,
    input  wire [9:0]  pixel_x,             // 0..799, visible below 640
    input  wire [9:0]  pixel_y,             // 0..524, visible below 480
    output wire [17:0] color                // {red[5:0], green[5:0], blue[5:0]}
);
`include "fp_signed.vh"
`include "fp_sky_tables.vh"

    localparam LAST_Y = 10'd524;

    // ==========================================================================================
    // Where the scan is on the grid
    // ==========================================================================================
    //
    // A cell is 16 pixels, so dividing by the cell size is taking the upper bits and the remainder
    // is the lower four: no divider.

    wire [5:0]  column         = pixel_x[9:4];      // the cell being crossed: 0..49; 40 and up are blanking
    wire [3:0]  place          = pixel_x[3:0];      // the pixel within the cell: sixteenths of it, across

    // ==========================================================================================
    // Which column to prepare
    // ==========================================================================================
    //
    // Always the one two cells ahead.  While the scan crosses cell c it is blending between
    // columns c and c + 1, so c + 2 is the next one it will need.
    //
    // In the last two cells of a line (48 and 49, the end of horizontal blanking) "two ahead" is
    // column 0 and then column 1 of the NEXT line, which has its own place down its cell row.
    // After the last line of the raster the next line is line 0.
    //
    // In blanking the scan also asks for columns and rows that are not in the table.  The table
    // answers 0 for those and nothing visible uses them.

    wire        for_next_line  = column >= 6'd48;
    wire [5:0]  prepare_column = for_next_line ? column - 6'd48 : column + 6'd2;
    wire [9:0]  next_y         = (pixel_y == LAST_Y) ? 10'd0 : pixel_y + 10'd1;
    wire [9:0]  prepare_y      = for_next_line ? next_y : pixel_y;
    wire [3:0]  prepare_step   = prepare_y[3:0];    // the line within its cell row: sixteenths, down

    // ==========================================================================================
    // The one lookup
    // ==========================================================================================
    //
    // The table is addressed by {grid row, grid column}.  On a cell's first pixel the lookup
    // fetches the prepared column's TOP entry (the grid row above this line); on every later
    // pixel of the cell it fetches the BOTTOM entry (one grid row further down).
    //
    // An entry is {blue[4:0], red[2:0]}, each HALF the channel's 6-bit value: the cloud is
    // mostly blue with a little red, so five bits of blue and three of red are enough.

    wire [4:0]  lookup_row     = prepare_y[8:4] + {4'b0, place != 4'd0};
    wire [7:0]  lookup         = sky_rom({lookup_row, prepare_column});

    // ==========================================================================================
    // Blending down: one value per column for this line
    // ==========================================================================================
    //
    // A blend of two numbers in sixteenths is  top * (16 - step) + bottom * step,  which is the
    // same as
    //
    //   top * 16  +  (bottom - top) * step
    //
    // a shift and one small multiplication (by the 4-bit step).  The result is 16 times an
    // entry: the four extra bits are kept, so the second blend loses nothing.  The difference
    // may be negative, hence the signed arithmetic; the result never is.

    function automatic [8:0] down(input [4:0] top, input [4:0] bottom, input [3:0] step);
        reg signed [31:0] value;
        begin
            value = s32({23'd0, top, 4'b0})
                  + (s32({27'd0, bottom}) - s32({27'd0, top})) * s32({28'd0, step});
            down  = value[8:0];
        end
    endfunction

    // Column values are held as {blue[8:0], red[6:0]}: 16 times a 5-bit entry and 16 times a
    // 3-bit one.
    reg  [7:0]  held_top;                           // the prepared column's top entry
    reg  [15:0] value_left;                         // the column at the left edge of the cell being crossed
    reg  [15:0] value_right;                        // the column at its right edge
    reg  [15:0] value_next;                         // the column after that, prepared during this cell

    // On a cell's second pixel the lookup holds the bottom entry and held_top the top one.
    wire [8:0]  down_blue      = down(held_top[7:3],         lookup[7:3],         prepare_step);
    wire [8:0]  down_red       = down({2'b0, held_top[2:0]}, {2'b0, lookup[2:0]}, prepare_step);

    always @(posedge clk) begin
        // First pixel of a cell: remember the top entry.
        if (place == 4'd0)
            held_top <= lookup;

        // Second pixel: the bottom entry is here, so the prepared column's value is complete.
        if (place == 4'd1)
            value_next <= {down_blue, down_red[6:0]};

        // Last pixel: the scan moves on to the next cell, and so do the columns.
        if (place == 4'd15) begin
            value_left  <= value_right;
            value_right <= value_next;
        end
    end

    // ==========================================================================================
    // Blending across: the pixel
    // ==========================================================================================
    //
    // The same formula between the column values to the left and to the right, with the pixel's
    // place across the cell as the step.  The result is 16 x 16 = 256 times an entry, and an
    // entry is half a channel value, so the channel is the result divided by 128: bits 12 to 7.
    //
    // The values to blend come in as arguments: a function may read only its arguments.

    function automatic [5:0] across(input [8:0] left, input [8:0] right, input [3:0] step);
        reg signed [31:0] value;
        begin
            value  = s32({19'd0, left, 4'b0})
                   + (s32({23'd0, right}) - s32({23'd0, left})) * s32({28'd0, step});
            across = value[12:7];
        end
    endfunction

    wire [5:0]  blue           = across(value_left[15:7],        value_right[15:7],        place);
    wire [5:0]  red            = across({2'b0, value_left[6:0]}, {2'b0, value_right[6:0]}, place);

    // Green is half of red (a shift), which keeps the cloud purple where red rises and costs no
    // table bits.
    wire [5:0]  green          = {1'b0, red[5:1]};

    assign color = {red, green, blue};

endmodule

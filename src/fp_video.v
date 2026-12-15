/*
 * Video timing: 640 x 480 at 60 Hz from a 25.175 MHz pixel clock (25.2 MHz works too).
 *
 *              visible   front porch   sync   back porch   total
 *   across       640         16         96        48        800 pixels
 *   down         480         10          2        33        525 lines
 *
 * One pixel per clock, 800 x 525 = 420,000 clocks a frame.  Both sync pulses are active low.
 *
 * pixel_x / pixel_y count the whole raster, blanking included; the picture is where
 * pixel_x < 640 and pixel_y < 480.  Putting the visible part first means the picture's
 * coordinates are the counters themselves, with nothing to subtract.
 *
 * 'frame' counts pictures and wraps at 32,768 (about nine minutes).  The prisms use its low 11
 * bits: their motion repeats every 2,048 frames (34 seconds).  The star field uses all 15,
 * because it drifts so slowly that it takes this long to come back to where it started.
 *
 * Reset parks the scan at the start of the blanking before the first picture, with 'started'
 * low until that picture begins.  The rest of the design uses those 160 pixels to get ready
 * (the sky prepares its first columns) and 'started' to hold the sequencer still until then.
 *
 * 'freeze' is looked at once per frame, on the last pixel of line 523, and the answer held in
 * 'advance' for the frame counter here and the sequencer's step, so both always agree.
 */
`default_nettype none

module fp_video (
    input  wire        clk,
    input  wire        rst_n,               // active low, synchronous
    input  wire        freeze,              // hold the animation still (the scan carries on)
    output reg  [9:0]  pixel_x,             // 0..799
    output reg  [9:0]  pixel_y,             // 0..524
    output reg  [14:0] frame,               // which picture this is, 0..32767
    output reg         started,             // the first picture has begun
    output reg         advance,             // the animation moves on at the end of this frame
    output wire        hsync,               // active low
    output wire        vsync                // active low
);
    // ==============================================================================================
    // The raster
    // ==============================================================================================

    // Across a line: the picture, then the front porch, the sync pulse and the back porch.
    localparam [9:0] VISIBLE_X = 10'd640;           // pixels of picture
    localparam [9:0] FRONT_X   = 10'd16;            // pixels from the picture to the sync pulse
    localparam [9:0] SYNC_X    = 10'd96;            // pixels of sync pulse
    localparam [9:0] LAST_X    = 10'd799;           // the last pixel of a line

    // Down a frame: the same four parts, in lines.
    localparam [9:0] VISIBLE_Y = 10'd480;           // lines of picture
    localparam [9:0] FRONT_Y   = 10'd10;            // lines from the picture to the sync pulse
    localparam [9:0] SYNC_Y    = 10'd2;             // lines of sync pulse
    localparam [9:0] LAST_Y    = 10'd524;           // the last line of a frame

    wire end_of_line  = pixel_x == LAST_X;
    wire end_of_frame = end_of_line && pixel_y == LAST_Y;

    always @(posedge clk) begin
        if (!rst_n) begin
            // Parked on line 524, the last one, at pixel 640: the right edge of where a picture
            // would be.  From here 160 pixels of blanking lead into the first picture.
            pixel_x <= VISIBLE_X;
            pixel_y <= LAST_Y;
            frame   <= 15'd0;
            started <= 1'b0;
            advance <= 1'b1;
        end else begin
            // The scan: along the line, and at its end down to the next, or back to the top.
            pixel_x <= end_of_line ? 10'd0 : pixel_x + 10'd1;
            if (end_of_line)
                pixel_y <= (pixel_y == LAST_Y) ? 10'd0 : pixel_y + 10'd1;

            // The freeze button, sampled as line 523 ends: one line before the frame does.  The
            // answer then holds through all of line 524, where the sequencer takes its step (on
            // the next-to-last pixel) and the frame counter counts (on the last).
            if (end_of_line && pixel_y == LAST_Y - 10'd1)
                advance <= !freeze;

            // A picture ends and the next begins.  The first time is the end of the blanking
            // that reset parked the scan in, not of a picture: it only sets 'started', and the
            // first picture is frame 0.
            if (end_of_frame) begin
                started <= 1'b1;
                if (started && advance)
                    frame <= frame + 15'd1;
            end
        end
    end

    // ==============================================================================================
    // The sync pulses
    // ==============================================================================================
    //
    // Low for pixels 656..751 of every line and for lines 490 and 491 of every frame.

    assign hsync = !(pixel_x >= VISIBLE_X + FRONT_X && pixel_x < VISIBLE_X + FRONT_X + SYNC_X);
    assign vsync = !(pixel_y >= VISIBLE_Y + FRONT_Y && pixel_y < VISIBLE_Y + FRONT_Y + SYNC_Y);

endmodule

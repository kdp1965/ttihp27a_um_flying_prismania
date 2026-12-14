/*
 * Video timing: 640 x 480 at 60 Hz from a 25.175 MHz pixel clock (25.2 MHz works too).
 *
 *              visible   front porch   sync   back porch   total
 *   across       640         16         96        48        800 pixels
 *   down         480         10          2        33        525 lines
 *
 * Both sync pulses are active low.  pixel_x / pixel_y count the whole raster; the picture is
 * where pixel_x < 640 and pixel_y < 480.  frame counts pictures and wraps at 2048 (34 seconds),
 * which is the period of the birds' motion.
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
    input  wire        rst_n,
    input  wire        freeze,              // hold the animation still (the scan carries on)
    output reg  [9:0]  pixel_x,             // 0..799
    output reg  [9:0]  pixel_y,             // 0..524
    output reg  [10:0] frame,
    output reg         started,             // the first picture has begun
    output reg         advance,             // the animation moves on at the end of this frame
    output wire        hsync,               // active low
    output wire        vsync                // active low
);
    localparam [9:0] VISIBLE_X = 10'd640, FRONT_X = 10'd16, SYNC_X = 10'd96, LAST_X = 10'd799;
    localparam [9:0] VISIBLE_Y = 10'd480, FRONT_Y = 10'd10, SYNC_Y = 10'd2,  LAST_Y = 10'd524;

    wire end_of_line  = pixel_x == LAST_X;
    wire end_of_frame = end_of_line && pixel_y == LAST_Y;

    always @(posedge clk) begin
        if (!rst_n) begin
            pixel_x <= VISIBLE_X;
            pixel_y <= LAST_Y;
            frame   <= 11'd0;
            started <= 1'b0;
            advance <= 1'b1;
        end else begin
            pixel_x <= end_of_line ? 10'd0 : pixel_x + 10'd1;
            if (end_of_line)
                pixel_y <= (pixel_y == LAST_Y) ? 10'd0 : pixel_y + 10'd1;
            if (end_of_line && pixel_y == LAST_Y - 10'd1)
                advance <= !freeze;
            if (end_of_frame) begin
                started <= 1'b1;
                if (started && advance)
                    frame <= frame + 11'd1;
            end
        end
    end

    assign hsync = !(pixel_x >= VISIBLE_X + FRONT_X && pixel_x < VISIBLE_X + FRONT_X + SYNC_X);
    assign vsync = !(pixel_y >= VISIBLE_Y + FRONT_Y && pixel_y < VISIBLE_Y + FRONT_Y + SYNC_Y);

endmodule

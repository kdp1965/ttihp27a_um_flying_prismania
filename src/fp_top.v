/*
 * Flying Prisms, the whole design: video timing, the event sequencer, and the picture.
 *
 *   clk    25.175 MHz (or 25.2 MHz) pixel clock
 *   rst_n  active low, synchronous
 *   freeze, burst_request   the two buttons, already synchronized to clk
 *
 *   hsync, vsync   active low
 *   rgb            {red[1:0], green[1:0], blue[1:0]}, black outside the picture
 *
 * The three outputs are registered together, so they are glitch free and in step with each
 * other.  They leave three pixel clocks after the raster position they belong to: two for
 * the picture's pipeline and one for the output register.
 */
`default_nettype none

module fp_top (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       freeze,               // hold the animation still
    input  wire       burst_request,        // make the next hit a starburst
    output reg        hsync,
    output reg        vsync,
    output reg  [5:0] rgb
);
    wire [9:0]  pixel_x, pixel_y;
    wire [10:0] frame;
    wire        started, advance, hsync_now, vsync_now;
    fp_video video (.clk(clk), .rst_n(rst_n), .freeze(freeze), .pixel_x(pixel_x), .pixel_y(pixel_y), .frame(frame),
                    .started(started), .advance(advance), .hsync(hsync_now), .vsync(vsync_now));

    // The sequencer stays in reset through the blanking before the first picture, so that the
    // first picture shows its reset state.
    wire [5:0] rgb_now;
    fp_core core (.clk(clk), .rst_n(rst_n && started), .advance(advance), .burst_request(burst_request), .pixel_x(pixel_x), .pixel_y(pixel_y), .frame(frame),
                  .rgb(rgb_now));

    // The picture takes two clocks to come out of the core; the sync signals wait for it.
    reg [1:0] hsync_wait, vsync_wait;
    always @(posedge clk) begin
        if (!rst_n) begin
            hsync_wait <= 2'b11;
            vsync_wait <= 2'b11;
            hsync <= 1'b1;
            vsync <= 1'b1;
            rgb   <= 6'd0;
        end else begin
            hsync_wait <= {hsync_wait[0], hsync_now};
            vsync_wait <= {vsync_wait[0], vsync_now};
            hsync <= hsync_wait[1];
            vsync <= vsync_wait[1];
            rgb   <= rgb_now;
        end
    end

endmodule

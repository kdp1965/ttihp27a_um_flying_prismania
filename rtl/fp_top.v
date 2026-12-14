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
 * The three outputs are registered together, so they leave one pixel clock after the raster
 * position they belong to, glitch free and in step with each other.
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

    always @(posedge clk) begin
        if (!rst_n) begin
            hsync <= 1'b1;
            vsync <= 1'b1;
            rgb   <= 6'd0;
        end else begin
            hsync <= hsync_now;
            vsync <= vsync_now;
            rgb   <= rgb_now;
        end
    end

endmodule

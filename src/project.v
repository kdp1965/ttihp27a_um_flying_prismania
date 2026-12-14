/*
 * Flying Prisms (fancy): the Tiny Tapeout wrapper.
 *
 *   ui_in[0]   freeze: hold the animation still (the picture stays on screen)
 *   ui_in[1]   starburst: make the next hit a flash toward the viewer (hold it for every hit)
 *
 *   uo_out     the Tiny VGA Pmod:  [0] R1  [1] G1  [2] B1  [3] vsync  [4] R0  [5] G0  [6] B0  [7] hsync
 *
 * 640 x 480 at 60 Hz from a 25.175 MHz clock.  The bidirectional pins are not used.
 */
`default_nettype none

module tt_um_pettit_flying_prisms_fancy (
    input  wire [7:0] ui_in,    // dedicated inputs
    output wire [7:0] uo_out,   // dedicated outputs
    input  wire [7:0] uio_in,   // bidirectional pins: input path
    output wire [7:0] uio_out,  // bidirectional pins: output path
    output wire [7:0] uio_oe,   // bidirectional pins: output enable (1 = output)
    input  wire       ena,      // high while the design is selected
    input  wire       clk,
    input  wire       rst_n     // active low
);
    // The buttons come from outside the clock: two flops each before anything looks at them.
    reg [1:0] freeze_sync, starburst_sync;
    always @(posedge clk) begin
        if (!rst_n) begin
            freeze_sync    <= 2'b00;
            starburst_sync <= 2'b00;
        end else begin
            freeze_sync    <= {freeze_sync[0],    ui_in[0]};
            starburst_sync <= {starburst_sync[0], ui_in[1]};
        end
    end

    wire       hsync, vsync;
    wire [5:0] rgb;                         // {red[1:0], green[1:0], blue[1:0]}
    fp_top top (.clk(clk), .rst_n(rst_n), .freeze(freeze_sync[1]), .burst_request(starburst_sync[1]),
                .hsync(hsync), .vsync(vsync), .rgb(rgb));

    assign uo_out  = {hsync, rgb[0], rgb[2], rgb[4], vsync, rgb[1], rgb[3], rgb[5]};
    assign uio_out = 8'd0;
    assign uio_oe  = 8'd0;

    wire _unused = &{ena, uio_in, ui_in[7:2], 1'b0};

endmodule

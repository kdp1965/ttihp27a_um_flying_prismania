/*
 * The player's memory: one 512 x 32 SRAM macro (16 kbit), and for now only a stub around it.
 *
 * THIS IS A FIT TRIAL.  Its purpose is to find out whether the macro, with every pin in use,
 * places and routes beside the rest of the design.  What it does is the simplest thing that
 * uses all of the macro:
 *
 *   load   while high, a nibble is taken from the four flash data pins on every clock; eight
 *          nibbles make a word, and the words fill the memory from address 0 upward.
 *   show   while high, the memory is drawn as a 64 x 64 picture of 4-bit texels, each texel four
 *          pixels square, repeated across the screen.
 *
 * A word holds eight texels, the first in its top four bits.  Texel (x, y) is in word
 * {y, x[5:3]}, at place x[2:0] in it.
 *
 * Timing: the memory's data comes out one clock after its address goes in.  The address is made
 * from the raster position, the texel is picked from the word a clock later, and one more
 * register brings it in step with the picture's pins, which are three clocks behind the raster.
 */
`default_nettype none

module fp_player_ram (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       load,                 // take nibbles into the memory
    input  wire [3:0] nibble_in,            // {SD3, SD2, SD1, SD0} of the flash
    input  wire       show,                 // draw the memory
    input  wire [9:0] raster_x,             // 0..799, the picture is 0..639
    input  wire [9:0] raster_y,             // 0..524, the picture is 0..479
    output reg        texel_valid,          // three clocks behind the raster: a texel is here
    output reg  [3:0] texel
);
    // ==============================================================================================
    // Loading
    // ==============================================================================================

    reg  [27:0] gathered;                   // the seven nibbles of the word so far
    reg  [2:0]  nibble_count;               // which nibble of the word is arriving
    reg  [8:0]  load_address;               // where the word will go
    wire        word_ready = load && nibble_count == 3'd7;

    always @(posedge clk) begin
        if (!rst_n || !load) begin
            gathered     <= 28'd0;
            nibble_count <= 3'd0;
            load_address <= 9'd0;
        end else begin
            gathered     <= {gathered[23:0], nibble_in};
            nibble_count <= nibble_count + 3'd1;
            if (word_ready)
                load_address <= load_address + 9'd1;
        end
    end

    // ==============================================================================================
    // The memory
    // ==============================================================================================

    wire [5:0]  texel_x      = raster_x[7:2];           // four pixels to a texel
    wire [5:0]  texel_y      = raster_y[7:2];
    wire [8:0]  read_address = {texel_y, texel_x[5:3]};
    wire [31:0] word;

    RM_IHPSG13_1P_512x32_c2_bm_bist sram (
        .A_CLK       (clk),
        .A_MEN       (1'b1),
        .A_WEN       (word_ready),
        .A_REN       (!load),
        .A_ADDR      (load ? load_address : read_address),
        .A_DIN       ({gathered, nibble_in}),
        .A_DLY       (1'b1),
        .A_DOUT      (word),
        .A_BM        (32'hFFFFFFFF),
        .A_BIST_CLK  (1'b0),
        .A_BIST_EN   (1'b0),
        .A_BIST_MEN  (1'b0),
        .A_BIST_WEN  (1'b0),
        .A_BIST_REN  (1'b0),
        .A_BIST_ADDR (9'd0),
        .A_BIST_DIN  (32'd0),
        .A_BIST_BM   (32'd0)
    );

    // ==============================================================================================
    // Drawing
    // ==============================================================================================

    // What the address stage knew, one clock later, when the word arrives.
    reg  [2:0]  place;                      // which of the word's eight texels
    reg         drawn;                      // show is on and the position is in the picture

    // The word shifted so that the wanted texel is in its top four bits.
    wire [31:0] shifted = word << {place, 2'b00};

    reg  [3:0]  texel_early;
    reg         valid_early;

    always @(posedge clk) begin
        place       <= texel_x[2:0];
        drawn       <= show && !load && raster_x < 10'd640 && raster_y < 10'd480;
        texel_early <= shifted[31:28];
        valid_early <= drawn;
        texel       <= texel_early;
        texel_valid <= valid_early;
    end

endmodule

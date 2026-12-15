/*
 * The player: programs that draw from the flash and the 16 kbit memory.
 *
 * A program is chosen with three pins.  Program 0 is the chip's own show and needs nothing; the
 * others each own one megabyte of the flash, at {program, 20 zero bits}, laid out the same way:
 *
 *   +000000h   2 KB   what the memory holds while the program runs (512 words of 32 bits,
 *                     each sent most significant nibble first)
 *   +000800h   ...    the program's stream
 *
 * When a flash of ours is there (fp_flash.v's 'present') and a program other than 0 is chosen,
 * the player copies those 2 KB into the memory, which takes 4,096 pixel clocks, and starts the
 * program.  Until then, and for good if there is no flash, the chip's own show goes on.
 *
 * Program 1, a picture:
 *   memory   words 0..15: the picture's 16 colors, {red[5:0], green[5:0], blue[5:0]} in the low
 *            18 bits
 *   stream   480 rows of 640 pixels, a nibble each: which of the 16 colors
 *   The picture takes the place of the sky and the stars; the prisms and the light are drawn
 *   over it as ever, and the dither turns its 18-bit colors into the pins' six bits.
 *
 * Program 2, a directed show: program 1's picture, and a script.
 *   memory   as program 1
 *   stream   as program 1
 *   +040000h the script: eight bytes for every frame, 4,096 frames (68 seconds), which then repeat.
 *            The block of frame f is read in the blanking after f's last line:
 *              nibbles 0..3   the number the sequencer uses in place of its random one when it
 *                             steps to frame f + 1 (see fp_sequencer.v)
 *              nibble  4      flags: bit 0 the light is centered where the block says, bit 1 the
 *                             prisms are left out of the picture
 *              nibbles 5..9   the center: x in ten bits, y in nine, and a spare bit
 *            The flags and the center of block f hold through frame f + 1.
 *
 * Clocks.  The player's own registers run on the picture's clock.  The memory runs on the fast
 * clock, so it can be used twice in every pixel: once on the clock edge the picture does not
 * get (slot A) and once on the edge it does (slot B).  Slot A is given what the player's
 * registers hold; slot B can also be given what the flash reader shows, which changes at slot
 * A's edge.
 *
 * Taking a nibble from the flash reader: on a pixel clock edge where it shows a valid nibble and
 * the player wants one, the player uses that nibble and holds 'take' through the next pixel,
 * which makes the reader show the following one.
 */
`default_nettype none

module fp_player (
    input  wire        clk,                 // the picture's clock
    input  wire        fast_clk,            // the chip's clock
    input  wire        phase,               // 1: the next fast clock edge is one the picture gets too
    input  wire        reset_n,
    input  wire [2:0]  program_select,      // 0: the chip's own show
    input  wire [9:0]  raster_x,            // 0..799, the picture is 0..639
    input  wire [9:0]  raster_y,            // 0..524, the picture is 0..479
    input  wire [14:0] frame_number,        // which picture this is

    // ---- the flash reader
    input  wire        flash_present,
    input  wire        flash_valid,
    input  wire [3:0]  flash_nibble,
    output reg         flash_start,
    output reg  [23:0] flash_address,
    output reg         flash_take,

    // ---- to the picture
    output wire        backdrop_on,         // the player supplies what is behind everything
    output reg  [17:0] backdrop,            // its color, two clocks after the raster position it belongs to
    output wire        planes_off,          // the script leaves the prisms out
    output wire        script_on,           // the script directs the sequencer
    output wire [15:0] script_random,
    output wire        script_center_on,
    output wire [9:0]  script_center_x,
    output wire [8:0]  script_center_y
);
    localparam [1:0] WAITING = 2'd0;        // no flash yet, or program 0
    localparam [1:0] ASKING  = 2'd1;        // the read of the memory's contents has been asked for
    localparam [1:0] LOADING = 2'd2;        // copying the 2 KB into the memory
    localparam [1:0] SHOWING = 2'd3;        // the program runs

    reg  [1:0]  state;
    reg         streaming;                  // a frame's stream has been asked for since the program began
    wire [23:0] program_base = {1'b0, program_select, 20'd0};

    // ==============================================================================================
    // Loading
    // ==============================================================================================
    //
    // Eight nibbles make a word.  The word is written in the memory's slot A of the pixel after
    // its last nibble arrived, from registers that hold still for that pixel.

    reg  [27:0] gathered;                   // the first seven nibbles of the word
    reg  [11:0] nibbles_loaded;             // 0..4095
    reg         write_now;                  // a word is waiting to be written this pixel
    reg  [8:0]  write_address;
    reg  [31:0] write_word;

    // ==============================================================================================
    // Program 1: the picture's stream
    // ==============================================================================================
    //
    // One read of the flash serves a whole frame: it is begun in the blanking before the first
    // line, and the reader's queue holds the stream still between lines.  The nibble of pixel x
    // is used on the clock edge that ends the pixel clock in which the raster is at x: there the
    // memory looks its color up (slot B), a clock later the color is in 'backdrop', and that is
    // the clock in which the picture wants it.

    wire        in_picture   = raster_x < 10'd640 && raster_y < 10'd480;
    wire        frame_begins = raster_y == 10'd524 && raster_x == 10'd0;

    // ==============================================================================================
    // Program 2: the script
    // ==============================================================================================
    //
    // Between the last line of a frame and the read of the next frame's picture, the same flash
    // reader fetches the frame's script block: ten nibbles, shifted into one register.

    wire        scripted      = program_select == 3'd2;
    wire        script_begins = raster_y == 10'd480 && raster_x == 10'd0;
    reg  [39:0] script_block;               // {number[15:0], flags[3:0], center_x[9:0], center_y[8:0], spare}
    reg  [3:0]  script_left;                // nibbles of the block still to come

    assign script_on        = state == SHOWING && scripted;
    assign script_random    = script_block[39:24];
    assign script_center_on = script_on && script_block[20];
    assign planes_off       = script_on && streaming && script_block[21];
    assign script_center_x  = script_block[19:10];
    assign script_center_y  = script_block[9:1];

    // The player wants a nibble on this clock edge, and there is one.
    wire        wanted  = (state == LOADING) || (state == SHOWING && (in_picture || script_left != 4'd0));
    wire        use_now = wanted && flash_valid;

    // The picture replaces the sky from the first frame whose stream was asked for at its start.
    assign backdrop_on = state == SHOWING && streaming;

    // ==============================================================================================
    // The memory
    // ==============================================================================================

    wire [31:0] memory_out;

    // Slot A (phase low): the word waiting to be written.  Slot B (phase high): the color of the
    // nibble being used.
    wire        slot_a_write = !phase && write_now;
    wire        slot_b_read  =  phase && state == SHOWING && use_now;

    RM_IHPSG13_1P_512x32_c2_bm_bist sram (
        .A_CLK       (fast_clk),
        .A_MEN       (slot_a_write || slot_b_read),
        .A_WEN       (slot_a_write),
        .A_REN       (slot_b_read),
        .A_ADDR      (phase ? {5'd0, flash_nibble} : write_address),
        .A_DIN       (write_word),
        .A_DLY       (1'b1),
        .A_DOUT      (memory_out),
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

    always @(posedge clk) begin
        if (!reset_n) begin
            state          <= WAITING;
            streaming      <= 1'b0;
            flash_start    <= 1'b0;
            flash_address  <= 24'd0;
            flash_take     <= 1'b0;
            gathered       <= 28'd0;
            nibbles_loaded <= 12'd0;
            write_now      <= 1'b0;
            write_address  <= 9'd0;
            write_word     <= 32'd0;
            backdrop       <= 18'd0;
            script_block   <= 40'd0;
            script_left    <= 4'd0;
        end else begin
            flash_start <= 1'b0;
            flash_take  <= use_now;
            write_now   <= 1'b0;
            backdrop    <= memory_out[17:0];

            case (state)
                // A flash has answered and a program is chosen: ask for its memory contents.
                WAITING: begin
                    if (flash_present && program_select != 3'd0) begin
                        state          <= ASKING;
                        flash_start    <= 1'b1;
                        flash_address  <= program_base;
                        nibbles_loaded <= 12'd0;
                    end
                end

                // The reader drops what it was showing when it sees the request, half a pixel
                // from now: one clock of patience so the old stream is not mistaken for the new.
                ASKING:
                    state <= LOADING;

                LOADING: begin
                    if (use_now) begin
                        gathered       <= {gathered[23:0], flash_nibble};
                        nibbles_loaded <= nibbles_loaded + 12'd1;
                        if (nibbles_loaded[2:0] == 3'd7) begin
                            write_now     <= 1'b1;
                            write_address <= nibbles_loaded[11:3];
                            write_word    <= {gathered, flash_nibble};
                        end
                        if (nibbles_loaded == 12'd4095)
                            state <= SHOWING;
                    end
                end

                // The program runs.  Each frame's stream is asked for in the blanking before it,
                // and before that, for a directed show, the script block of the frame just drawn.
                default: begin
                    if (scripted && script_begins) begin
                        flash_start   <= 1'b1;
                        flash_address <= program_base + 24'h040000 + {9'd0, frame_number[11:0], 3'b000};
                        script_left   <= 4'd10;
                    end
                    if (script_left != 4'd0 && use_now) begin
                        script_block <= {script_block[35:0], flash_nibble};
                        script_left  <= script_left - 4'd1;
                    end
                    if (frame_begins) begin
                        streaming     <= 1'b1;
                        flash_start   <= 1'b1;
                        flash_address <= program_base + 24'h000800;
                    end
                end
            endcase
        end
    end

endmodule

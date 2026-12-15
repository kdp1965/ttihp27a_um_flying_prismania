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
 *              nibbles 10..12 the tunnel's turn, an angle in 4096ths of a turn (program 3)
 *            The flags, the center and the turn of block f hold through frame f + 1.
 *
 * Program 3, a flight down a tunnel: a script as in program 2, and no stream.
 *   memory   words 0..15: 16 colors.  Words 256..511: the tunnel's wall, 32 rows along by 64
 *            texels around, a nibble each, eight to a word, the first in the top nibble.
 *   The light engine works out, for every pixel, its angle around the light's center and the
 *   logarithm of its distance from it.  Around a tunnel's axis those are the wall's two
 *   coordinates: the angle is the way around, and each octave nearer the middle of the screen is
 *   the same stretch of wall further off.  So the angle, turned by what the script says, and the
 *   log-distance, with the frame number added to make the flight, address the wall; the texel addresses its
 *   color; and the color is dimmed one brightness level for every half octave of distance
 *   inside a radius of 256.  Two uses of the memory in one pixel: its two slots.
 *   The two lookups take two clocks more than the light engine did, so the tunnel at a pixel is
 *   the one worked out for the raster position two clocks before (two pixels to the left).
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
    input  wire [11:0] polar_theta,         // the light engine's angle for the raster position two clocks back, 4096 per turn
    input  wire [10:0] polar_log,           // 128 * log2 of its distance from the light's center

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
`include "fp_levels.vh"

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
    // reader fetches the frame's script block: thirteen nibbles, shifted into one register.

    wire        tunnel        = program_select == 3'd3;
    wire        pictured      = program_select == 3'd1 || program_select == 3'd2;
    wire        scripted      = program_select == 3'd2 || tunnel;
    wire        script_begins = raster_y == 10'd480 && raster_x == 10'd0;
    reg  [51:0] script_block;               // {number[15:0], flags[3:0], center_x[9:0], center_y[8:0], spare, turn[11:0]}
    reg  [3:0]  script_left;                // nibbles of the block still to come

    assign script_on        = state == SHOWING && scripted;
    assign script_random    = script_block[51:36];
    assign script_center_on = script_on && script_block[32];
    assign planes_off       = script_on && streaming && script_block[33];
    assign script_center_x  = script_block[31:22];
    assign script_center_y  = script_block[21:13];
    wire [11:0] script_turn = script_block[11:0];

    // The player wants a nibble on this clock edge, and there is one.
    wire        wanted  = (state == LOADING) || (state == SHOWING && ((pictured && in_picture) || script_left != 4'd0));
    wire        use_now = wanted && flash_valid;

    // The player's backdrop replaces the sky from the first whole frame after the program began.
    assign backdrop_on = state == SHOWING && streaming;

    // ==============================================================================================
    // Program 3: the tunnel's wall
    // ==============================================================================================

    // The wall is turned by the script's angle, and slides two log units a frame (an octave,
    // which is sixteen texels, in 64 frames).  Both wrap.
    wire [11:0] turned       = polar_theta + script_turn;
    wire [10:0] flown        = polar_log - {frame_number[9:0], 1'b0};
    wire [5:0]  around       = turned[10:5];            // 64 texels in half a turn: the wall goes around twice
    wire [4:0]  along        = flown[7:3];              // 8 log units a texel: 32 rows in two octaves
    wire [8:0]  wall_address = {1'b1, along, around[5:3]};

    // How far off, as a brightness level: a radius of 256 (log 1024) and beyond is full
    // brightness; each 64 log units (half an octave) nearer the middle is a level dimmer.
    wire [10:0] inward       = 11'd1024 - polar_log;
    wire [3:0]  level_now    = polar_log[10]      ? 4'd0
                             : (inward[10] ? 4'd15 : inward[9:6]);
    reg  [3:0]  wall_level;                             // the level of the texel whose color is being looked up


    // ==============================================================================================
    // The memory
    // ==============================================================================================

    wire [31:0] memory_out;

    // Slot A (phase low): the word waiting to be written, or, for the tunnel, the word of the
    // wall this pixel falls in.  Slot B (phase high): a color, of the nibble from the flash or
    // of the tunnel's texel, which is picked out of slot A's word by its place in it.
    wire        slot_a_write = !phase && write_now;
    wire        slot_a_wall  = !phase && state == SHOWING && tunnel;
    wire        slot_b_read  =  phase && state == SHOWING && (tunnel || use_now);
    wire [31:0] wall_shifted = memory_out << {around[2:0], 2'b00};
    wire [3:0]  wall_texel   = wall_shifted[31:28];
    wire [8:0]  slot_a_address = write_now ? write_address : wall_address;
    wire [8:0]  slot_b_address = {5'd0, tunnel ? wall_texel : flash_nibble};

    RM_IHPSG13_1P_512x32_c2_bm_bist sram (
        .A_CLK       (fast_clk),
        .A_MEN       (slot_a_write || slot_a_wall || slot_b_read),
        .A_WEN       (slot_a_write),
        .A_REN       (slot_a_wall || slot_b_read),
        .A_ADDR      (phase ? slot_b_address : slot_a_address),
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

    // Slot B's answer, a color, is on the memory's output only until slot A is used again half a
    // pixel later (the tunnel uses slot A in every pixel).  So it is caught on that edge, by a
    // register on the fast clock, and the picture's side takes it from there.
    reg  [17:0] color_held;

    always @(posedge fast_clk) begin
        if (!phase)
            color_held <= memory_out[17:0];
    end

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
            wall_level     <= 4'd0;
            script_block   <= 52'd0;
            script_left    <= 4'd0;
        end else begin
            flash_start <= 1'b0;
            flash_take  <= use_now;
            write_now   <= 1'b0;
            wall_level  <= level_now;
            backdrop    <= tunnel ? at_level(color_held, wall_level) : color_held;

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
                        script_left   <= 4'd13;
                    end
                    if (script_left != 4'd0 && use_now) begin
                        script_block <= {script_block[47:0], flash_nibble};
                        script_left  <= script_left - 4'd1;
                    end
                    if (frame_begins) begin
                        streaming <= 1'b1;
                        if (pictured) begin
                            flash_start   <= 1'b1;
                            flash_address <= program_base + 24'h000800;
                        end
                    end
                end
            endcase
        end
    end

endmodule

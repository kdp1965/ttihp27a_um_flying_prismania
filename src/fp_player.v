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
 * Program 2, a directed show: pictures, sets of colors, and a script.
 *   memory   up to 32 sets of 16 colors, set s in words 16 s .. 16 s + 15
 *   stream   up to four pictures like program 1's, at +000800h, +040800h, +080800h and +0C0800h
 *   +030000h the script: eight bytes for every frame, 4,096 frames (68 seconds), which then repeat.
 *            The block of frame f is read in the blanking after f's last line:
 *              nibbles 0..3   the number the sequencer uses in place of its random one when it
 *                             steps to frame f + 1 (see fp_sequencer.v)
 *              nibble  4      flags: bit 0 the light is centered where the block says, bit 1 the
 *                             prisms are left out of the picture, bit 2 the events' light is
 *                             left out (they run unseen; shooting stars still show), bit 3
 *                             the shooting stars fly at half their speed
 *              nibbles 5..9   the center: x in ten bits, y in nine, and the tilt (the view from
 *                             a slant: see fp_impact.v)
 *              nibbles 10..12 program 2: the set of colors in the top five bits, the picture in the
 *                             next two.  Program 3: the tunnel's turn, in 4096ths of a turn.
 *              nibbles 13..15 program 3: a pair of bolts fired down the tunnel.  Bit 11: they are
 *                             there.  Bits 10..4: how far they have got, the log-distance of
 *                             their heads from the axis in sixteenths.  Bits 3..0: how far to
 *                             either side of straight down they are, in steps of 64 angle units.
 *            The flags, the center and the last field of block f hold through frame f + 1, so
 *            frame f + 1 shows the picture and the colors block f names.  A change of picture is
 *            a change of scene; stepping through sets of the same colors made dimmer is a fade.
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
 *   A bolt is a narrow range of angle and a stretch of log-distance behind its head: it gets
 *   shorter and thinner on the screen as it recedes with no arithmetic for it, and the script
 *   moves it by giving its place frame by frame.  Bolts are drawn at full brightness, over the wall.
 *   The two lookups take two clocks more than the light engine did, so the tunnel at a pixel is
 *   the one worked out for the raster position two clocks before (two pixels to the left).
 *
 * Programs 5 and 6, sprites as the birds' bodies: a script as in program 2, and, if the script
 * asks for one, a picture behind the birds.  (Two programs of the one kind, each with its own
 * megabyte: its own four bodies, its own script and its own pictures.)
 *   memory   all of it four bodies, each 32 texels square, four bits a texel (0: nothing here;
 *            1 to 15: a color fixed in fp_frame.v, the PICO-8 palette with 5 made black), eight
 *            to a word, the first in the top nibble: word {body, row, the column's top two bits}.
 *   The near and the middle plane paint their wings and leave the pyramid out, and a body is
 *   laid over the wings where the pyramid was (fp_frame.v says how a pixel finds its texel),
 *   each bird in the body its number's low two bits name; the far plane is left out.  The
 *   lookups take a pixel clock more than the prisms' painting does, so a sprite stands one pixel
 *   to the right of where its plane has it.
 *   The script is there to leave the events' light out and to send shooting stars: the
 *   sequencer aims its light at prisms, and here some of those are not in the picture.
 *   stream   up to four pictures, where program 2 has its own (+000800h, +040800h, +080800h and
 *            +0C0800h): 480 rows of 640 pixels, a nibble each.  The memory's two reads a pixel
 *            are one for each plane, so there is none left to look a picture's colors up: a
 *            picture here is in the bodies' fifteen fixed colors, its nibble a color's number,
 *            and 0 is again "nothing here": the chip's own sky and stars show through.  No
 *            fades, then (those are sets of colors in the memory).
 *   script   nibbles 10..12: bit 4, a picture is behind the birds in the frame that follows;
 *            bits 6..5, which one (the bits program 2 names its picture with).  With bit 4
 *            clear no stream is read and the sky is the chip's own.
 *
 * Program 4, the same flight with a finer wall in fewer colors: all as program 3, but
 *   memory   words 0..3: four colors.  Words 256..511: the wall, 64 rows along by 64 texels
 *            around, two bits each, sixteen to a word, the first in the top two bits.
 *   A texel is half the size both ways: 64 around is a quarter turn (the wall goes around four
 *   times) and 64 rows are two octaves, as program 3's 32 are.  So a picture 64 texels square
 *   takes the place on the screen that one of 32 texels square takes in program 3, at twice the
 *   detail: the same 256 words, spent on detail in place of colors.
 *
 * Program 7, a galaxy: the tunnel's lookup with a wall that winds.  Its megabyte holds four of
 * them, each in a quarter of it: memory at +000000h, +040000h, +080000h and +0C0000h, and each
 * one's script 030000h after its memory.  'galaxy_select' says which one plays.  All as program
 * 3 or, if the script sets bit 11 of its last twelve, as program 4, but
 *   memory   words 0..255: 16 zones of 16 colors, one zone for each half octave of distance
 *            (with program 4's wall a zone's four colors are the first four of its words).
 *   script   the last eleven bits say where the wall has slid to: it does not slide with the
 *            frame number.  No bolts.
 *   The colors say how bright each zone is, and the chip dims the outer half of each by one
 *   level; from a radius of 256 there is nothing.  Where a pixel of it comes out faint, the
 *   chip's own sky shows (but not within a radius of 16 of the middle).  See "The galaxy" below.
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

module fp_player #(
    parameter [23:0] FLASH_BASE = 24'h000000        // where in the flash the image begins (a multiple of 8 MB)
) (
    input  wire        clk,                 // the picture's clock
    input  wire        fast_clk,            // the chip's clock
    input  wire        phase,               // 1: the next fast clock edge is one the picture gets too
    input  wire        reset_n,
    input  wire [2:0]  program_select,      // 0: the chip's own show
    input  wire [1:0]  galaxy_select,       // program 7: which of its megabyte's four galaxies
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
                                            // (with sprites_on: a color's number in the low four bits)
    output reg         backdrop_open,       // the galaxy: where this pixel of the backdrop is faint, the sky shows
    output wire        tilt,                // the script tilts the view: twice the vertical distance into the polar converter
    output wire        planes_off,          // the script leaves the prisms out
    output wire        light_off,           // the script leaves the events' light out
    output wire        script_on,           // the script directs the sequencer
    output wire [15:0] script_random,
    output wire        script_center_on,
    output wire [9:0]  script_center_x,
    output wire [8:0]  script_center_y,
    output wire        star_half,           // the script slows the shooting stars to half speed

    // ---- sprites (programs 5 and 6)
    input  wire        near_sprite_there,   // the near plane has a texel for the pixel of a clock ago ...
    input  wire [8:0]  near_sprite_word,    // ... in this word of the memory ...
    input  wire [2:0]  near_sprite_place,   // ... this far into it
    input  wire        middle_sprite_there, // and the middle plane
    input  wire [8:0]  middle_sprite_word,
    input  wire [2:0]  middle_sprite_place,
    output wire        sprites_on,          // the picture shows sprites in place of the prisms
    output reg  [3:0]  near_sprite_texel,   // the near plane's texel, a pixel after the one it belongs to
    output reg  [3:0]  middle_sprite_texel  // the middle plane's, the same
);
`include "fp_levels.vh"

    localparam [1:0] WAITING = 2'd0;        // no flash yet, or program 0
    localparam [1:0] ASKING  = 2'd1;        // the read of the memory's contents has been asked for
    localparam [1:0] LOADING = 2'd2;        // copying the 2 KB into the memory
    localparam [1:0] SHOWING = 2'd3;        // the program runs

    reg  [1:0]  state;
    reg         streaming;                  // a frame's stream has been asked for since the program began
    // Where the program's memory contents are in the flash, and 030000h before its script: the
    // start of its megabyte, or for program 7 of the quarter of it that holds the chosen galaxy.
    wire [1:0]  quarter      = (program_select == 3'd7) ? galaxy_select : 2'd0;
    wire [23:0] program_base = FLASH_BASE | {1'b0, program_select, quarter, 18'd0};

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
    // reader fetches the frame's script block: sixteen nibbles, shifted into one register.

    wire        fine_program   = program_select == 3'd4;       // the tunnel with the 64 x 64 wall in four colors
    wire        galaxy         = program_select == 3'd7;       // the tunnel's lookup as a galaxy (see "The galaxy" below)
    wire        tunnel         = program_select == 3'd3 || fine_program || galaxy;
    wire        sprites        = program_select == 3'd5 || program_select == 3'd6;     // bodies between the prisms' wings
    wire        directed       = program_select == 3'd2;       // pictures, sets of colors, a script
    wire        scripted       = directed || tunnel || sprites;
    wire        script_begins  = raster_y == 10'd480 && raster_x == 10'd0;
    reg  [63:0] script_block;               // {number[15:0], flags[3:0], center_x[9:0], center_y[8:0], spare, turn[11:0], bolts[11:0]}
    reg  [4:0]  script_left;                // nibbles of the block still to come

    assign script_on           = state == SHOWING && scripted;
    assign script_random       = script_block[63:48];
    assign script_center_on    = script_on && script_block[44];
    assign planes_off          = script_on && streaming && script_block[45];
    assign light_off           = script_on && streaming && script_block[46];
    assign star_half           = script_on && script_block[47];
    assign tilt                = script_on && streaming && script_block[24];
    assign script_center_x     = script_block[43:34];
    assign script_center_y     = script_block[33:25];
    wire [11:0] script_turn    = script_block[23:12];             // programs 3 and 4
    wire [4:0]  scene_colors   = script_block[23:19];             // program 2: which set of 16 colors ...
    wire [1:0]  scene_picture  = script_block[18:17];             // ... and which picture (programs 5 and 6 too)
    wire        sprite_picture = sprites && script_block[16];     // programs 5 and 6: a picture is behind the birds
    wire        pictured       = program_select == 3'd1 || directed || sprite_picture;     // a stream is read as the frame is drawn
    // Bit 11 of the row.  For the tunnels (programs 3 and 4): a pair of bolts is in flight.  The
    // galaxy has no bolts, and its script uses the bit to choose the wall's format: clear, the
    // 16-color wall of program 3; set, the finer wall in four colors of program 4.
    wire        bolts_on       = script_block[11] && !galaxy;
    wire        tunnel_fine    = fine_program || (galaxy && script_block[11]);
    wire [10:0] bolts_head     = {script_block[10:4], 4'b0};      // ... their heads' log-distance from the axis ...
    wire [11:0] bolts_aside    = {2'b0, script_block[3:0], 6'b0}; // ... and their angle to either side of straight down

    // The player wants a nibble on this clock edge, and there is one.
    wire        wanted  = (state == LOADING) || (state == SHOWING && ((pictured && in_picture) || script_left != 5'd0));
    wire        use_now = wanted && flash_valid;

    // The player's backdrop replaces the sky from the first whole frame after the program began.
    // Under sprites only if the script has put a picture behind the birds; and then 'backdrop'
    // is not a color but the picture's nibble, a color's number, in its low four bits: the
    // memory has no read left to look a color up, so the picture's side turns the number into
    // one of the bodies' fixed colors itself (fp_frame.v), or lets its sky show for a 0.
    assign backdrop_on = state == SHOWING && streaming && (!sprites || sprite_picture);
    assign sprites_on  = state == SHOWING && streaming && sprites;

    // A sprite program's picture: the nibble of the pixel the raster was at a clock ago.  It is
    // a clock from here to 'backdrop', as the memory's answer is for the other programs, so the
    // picture's pixels stand where program 1's do.  Outside the picture, or with no nibble
    // there, it is 0: the sky.
    reg  [3:0]  picture_nibble;

    // ==============================================================================================
    // Programs 3 and 4: the tunnel's wall
    // ==============================================================================================

    // The wall is turned by the script's angle, and slides two log units a frame (an octave,
    // which is sixteen texels, in 64 frames).  Both wrap.
    //
    //                 a texel is                     the wall is                  a word holds
    //   program 3     32 angle units, 8 log units    64 around by 32 rows along   8 texels of 4 bits
    //   program 4     16 angle units, 4 log units    64 around by 64 rows along   16 texels of 2 bits
    //
    // Either way the wall's 256 words are two octaves along (flown[7:0]) and a word is 256 angle
    // units around (turned[7:0] is the place in the word).  So the two layouts share all of the
    // word's address but one bit: program 3 has eight words to a row (turned[10:8]) and program 4
    // four (turned[9:8]), with the row's extra bit, flown[2], in the place of turned[10].
    //
    // The galaxy (program 7) is the same lookup.  Its wall does not slide with the frame number:
    // the script says where it has slid to (the row's last eleven bits, where a tunnel's script
    // has its bolts; bit 11, a tunnel's "bolts are there", chooses the galaxy's wall format).
    wire [11:0] turned       = polar_theta + script_turn;
    wire [10:0] slid         = galaxy ? script_block[10:0] : {frame_number[9:0], 1'b0};
    wire [10:0] flown        = polar_log - slid;
    wire [8:0]  wall_address = {1'b1, flown[7:3], tunnel_fine ? flown[2] : turned[10], turned[9:8]};

    // How far off, as a brightness level: a radius of 256 (log 1024) and beyond is full
    // brightness; each 64 log units (half an octave) nearer the middle is a level dimmer.
    //
    // The galaxy has 16 colors for every half octave of distance (zone z, log distances 64 z to
    // 64 z + 63, in words 16 z to 16 z + 15: see slot B's address), and they say how bright each
    // zone is.  Here the outer half of every zone is dimmed one level, so the steps are a quarter
    // octave apart; and from a radius of 256 there is nothing (level 15 is black).
    //
    // A galaxy's pixel that comes out faint is not drawn: the sky and the stars show there
    // (fp_frame.v does that, where 'backdrop_open' is set).  Not within a radius of 16, log
    // distance 512, of the middle: the black hole there is black.
    wire [10:0] inward       = 11'd1024 - polar_log;
    wire [3:0]  level_now    = galaxy             ? (polar_log[10] ? 4'd15 : {3'b000, polar_log[5]})
                             : polar_log[10]      ? 4'd0
                             : (inward[10] ? 4'd15 : inward[9:6]);
    wire [3:0]  galaxy_zone  = galaxy ? polar_log[9:6] : 4'd0;
    wire        open_now     = galaxy && polar_log[10:9] != 2'b00;
    reg  [3:0]  wall_level;                             // the level of the texel whose color is being looked up
    reg         wall_open;                              // held with wall_level, for the same pixel

    // The bolts.  One flies down the tunnel to the right of straight down (angle 1024) and one,
    // its mirror image, to the left.  A pixel is on a bolt if its angle is within a little of the
    // bolt's and its log-distance is in the stretch behind the bolt's head: within 14 angle units
    // for the white core, within 40 for the colored edge, and for 160 log units (an octave and a
    // quarter) of length.  The angle differences wrap, and their size is what counts.
    localparam [11:0] BOLT_LENGTH     = 12'd160;
    localparam [11:0] BOLT_CORE       = 12'd14;
    localparam [11:0] BOLT_EDGE       = 12'd40;
    localparam [17:0] BOLT_EDGE_COLOR = 18'h3f587;      // #ff5a1e
    localparam [17:0] BOLT_CORE_COLOR = 18'h3ffff;

    wire [11:0] from_right   = polar_theta - (12'd1024 - bolts_aside);
    wire [11:0] from_left    = polar_theta - (12'd1024 + bolts_aside);
    wire [11:0] off_right    = from_right[11] ? -from_right : from_right;
    wire [11:0] off_left     = from_left[11]  ? -from_left  : from_left;
    wire        along_bolt   = bolts_on
                            && {1'b0, polar_log} >= {1'b0, bolts_head}
                            && {1'b0, polar_log} <  {1'b0, bolts_head} + BOLT_LENGTH;
    wire        core_now     = along_bolt && (off_right < BOLT_CORE || off_left < BOLT_CORE);
    wire        edge_now     = along_bolt && (off_right < BOLT_EDGE || off_left < BOLT_EDGE);
    reg         bolt_core;                              // held with wall_level, for the same pixel
    reg         bolt_edge;


    // ==============================================================================================
    // The memory
    // ==============================================================================================

    wire [31:0] memory_out;

    // Slot A (phase low): the word waiting to be written, or, for the tunnel, the word of the
    // wall this pixel falls in.  Slot B (phase high): a color, of the nibble from the flash or
    // of the tunnel's texel, which is picked out of slot A's word by its place in it.
    //
    // Under sprites both slots read the sheet, and both planes' texels reach the picture one
    // pixel late.  For a pixel P whose place the planes hold during one pixel clock:
    //
    //   slot B of that clock   reads the word the middle plane's pixel falls in, straight from
    //                          the plane (which has had the whole clock to work it out);
    //   at that clock's end    the near plane's word, its place in the word and whether it is
    //                          wanted are held over, and so are the middle plane's place and want;
    //   slot A of the next     reads the near plane's word from those registers;
    //   half way through it    the middle plane's texel is caught off the memory's output (fast clock);
    //   at its end             the near plane's texel is taken off the memory's output, and the
    //                          middle plane's from where it was caught.
    //
    // (The near plane's word could go to slot A straight from the plane, half a clock after the
    // plane has it, and be a pixel earlier.  That put a half-clock path across the block from
    // the planes to the memory, and the block with it in would not route: harden runs p11 to p14.)
    wire        slot_a_write = !phase && write_now;
    wire        slot_a_wall  = !phase && state == SHOWING && (tunnel || sprites);
    wire        slot_b_read  =  phase && state == SHOWING && (tunnel || sprites || use_now);
    // The texel's place in the word: program 3's eight are four bits apart (turned[7:5] counts
    // them), program 4's sixteen two bits apart (turned[7:4]).  The first is at the top.
    // (A body's texels are laid out as program 3's wall is, eight to a word, and are picked
    // out by the same shift.)
    reg  [8:0]  near_word_held;             // the near plane's word, for slot A of the next pixel ...
    reg  [2:0]  near_place_held;            // ... its place in that word ...
    reg         near_there_held;            // ... and whether a texel is wanted from it
                                            // (these three have no reset value: nothing looks at them
                                            // until a program is running, many pixels after reset)
    reg  [2:0]  middle_place_held;          // the middle plane's place in its word, for the word read in slot B ...
    reg         middle_there_held;          // ... and whether a texel is wanted from it
    reg  [3:0]  middle_caught;              // that texel, caught half way through the next pixel (fast clock)
    wire [2:0]  sprite_place = phase ? near_place_held : middle_place_held;
    wire [4:0]  wall_place   = sprites ? {sprite_place, 2'b00}
                                       : {turned[7:5], tunnel_fine & turned[4], 1'b0};
    wire [31:0] wall_shifted = memory_out << wall_place;
    wire [3:0]  wall_texel   = tunnel_fine ? {2'b00, wall_shifted[31:30]} : wall_shifted[31:28];
    wire [3:0]  sprite_texel = wall_shifted[31:28];
    wire [8:0]  slot_a_address = write_now ? write_address
                               : sprites   ? near_word_held
                               :             wall_address;
    wire [8:0]  slot_b_address = sprites ? middle_sprite_word
                               : tunnel  ? {1'b0, galaxy_zone, wall_texel}
                               :           {scene_colors, flash_nibble};

    RM_IHPSG13_1P_512x32_c2_bm_bist sram (
        .A_CLK       ( fast_clk                                   ),
        .A_MEN       ( slot_a_write || slot_a_wall || slot_b_read ),
        .A_WEN       ( slot_a_write                               ),
        .A_REN       ( slot_a_wall || slot_b_read                 ),
        .A_ADDR      ( phase ? slot_b_address : slot_a_address    ),
        .A_DIN       ( write_word                                 ),
        .A_DLY       ( 1'b1                                       ),
        .A_DOUT      ( memory_out                                 ),
        .A_BM        ( 32'hFFFFFFFF                               ),
        .A_BIST_CLK  ( 1'b0                                       ),
        .A_BIST_EN   ( 1'b0                                       ),
        .A_BIST_MEN  ( 1'b0                                       ),
        .A_BIST_WEN  ( 1'b0                                       ),
        .A_BIST_REN  ( 1'b0                                       ),
        .A_BIST_ADDR ( 9'd0                                       ),
        .A_BIST_DIN  ( 32'd0                                      ),
        .A_BIST_BM   ( 32'd0                                      )
    );

    // Slot B's answer, a color, is on the memory's output only until slot A is used again half a
    // pixel later (the tunnel uses slot A in every pixel).  So it is caught on that edge, by a
    // register on the fast clock, and the picture's side takes it from there.
    reg  [17:0] color_held;

    always @(posedge fast_clk) begin
        if (!phase) begin
            color_held    <= memory_out[17:0];
            middle_caught <= middle_there_held ? sprite_texel : 4'd0;
        end
    end

    always @(posedge clk) begin
        if (!reset_n) begin
            state               <= WAITING;
            streaming           <= 1'b0;
            flash_start         <= 1'b0;
            flash_address       <= 24'd0;
            flash_take          <= 1'b0;
            gathered            <= 28'd0;
            nibbles_loaded      <= 12'd0;
            write_now           <= 1'b0;
            write_address       <= 9'd0;
            write_word          <= 32'd0;
            backdrop            <= 18'd0;
            backdrop_open       <= 1'b0;
            wall_level          <= 4'd0;
            wall_open           <= 1'b0;
            script_block        <= 64'd0;
            script_left         <= 5'd0;
            bolt_core           <= 1'b0;
            bolt_edge           <= 1'b0;
            near_sprite_texel   <= 4'd0;
            middle_sprite_texel <= 4'd0;
            middle_place_held   <= 3'd0;
            middle_there_held   <= 1'b0;
            picture_nibble      <= 4'd0;
        end else begin
            // Sprites: the near plane's texel is in slot A's word, which is on the memory's
            // output now (read from the registers below, as they stood); the middle plane's was
            // caught half a pixel ago, from the word read in slot B of the pixel before.
            near_sprite_texel   <= near_there_held ? sprite_texel : 4'd0;
            middle_sprite_texel <= middle_caught;
            near_word_held      <= near_sprite_word;
            near_place_held     <= near_sprite_place;
            near_there_held     <= near_sprite_there;
            middle_place_held   <= middle_sprite_place;
            middle_there_held   <= middle_sprite_there;

            flash_start <= 1'b0;
            flash_take  <= use_now;
            write_now   <= 1'b0;
            wall_level  <= level_now;
            wall_open   <= open_now;
            backdrop_open <= wall_open;
            bolt_core   <= core_now;
            bolt_edge   <= edge_now;
            picture_nibble <= (sprite_picture && in_picture && use_now) ? flash_nibble : 4'd0;
            backdrop    <= sprites   ? {14'd0, picture_nibble}
                         : !tunnel   ? color_held
                         : bolt_core ? BOLT_CORE_COLOR
                         : bolt_edge ? BOLT_EDGE_COLOR
                         :             at_level(color_held, wall_level);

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
                        flash_address <= program_base + 24'h030000 + {9'd0, frame_number[11:0], 3'b000};
                        script_left   <= 5'd16;
                    end
                    if (script_left != 5'd0 && use_now) begin
                        script_block <= {script_block[59:0], flash_nibble};
                        script_left  <= script_left - 5'd1;
                    end
                    if (frame_begins) begin
                        streaming <= 1'b1;
                        if (pictured) begin
                            flash_start   <= 1'b1;
                            flash_address <= FLASH_BASE | {1'b0, program_select, scene_picture, 18'h00800};
                        end
                    end
                end
            endcase
        end
    end

endmodule

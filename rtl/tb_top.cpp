// Top-level bench: run fp_top from reset, knowing only its pins.
//   - checks both sync signals against the 640 x 480 at 60 Hz timing on every clock;
//   - checks that the outputs are black outside the picture;
//   - dumps the RGB222 pixels of the requested frames (ascending), one byte per pixel (00rrggbb).
//   tb_top OUT.raw [freeze=A:B] [burst=A:B] FRAME [FRAME ...]
//     freeze=A:B / burst=A:B hold that button down during raster frames A..B-1.  Frame -1 is
//     the reset and the blanking before the first picture: burst=-1:B holds it down from reset.
// After reset the raster starts in the blanking before the first picture, on line 524.  The
// bench does not count clocks from reset to find it: it waits for that line's sync pulse, which
// begins at pixel 656.
// The wrapper tells its clock's rate from the pins it reads at reset (src/project.v), and the
// bench gives it the clock those pins ask for: one clock a pixel for program 0 alone, two for
// any other program and for cycling.
#include <cstdio>
#include <cstdlib>
// Built with -DTT_TOP it drives the Tiny Tapeout wrapper instead, through ui_in and uo_out.
// Built with -DPLAYER_TB as well, the wrapper has a model of the flash on its pins (fp_player_tb.v):
// FP_PROGRAM chooses the program (ui_in[4:2]), FP_CYCLE=1 sets ui_in[5], FP_FLASH names the flash's contents (a hex file),
// FP_DELAY the fast clocks its answers are late by.  FP_GALAXY (0..3) chooses program 7's galaxy
// (ui_in[7:6]).  Without PLAYER_TB there is no flash, and the chip's own show plays whatever is asked.
#ifdef TT_TOP
#include "verilated.h"
#ifdef PLAYER_TB
#include "Vfp_player_tb.h"
typedef Vfp_player_tb Top;
#else
#include "Vtt_um_flying_prismania.h"
typedef Vtt_um_flying_prismania Top;
#endif
static int double_rate = 0, program_select = 0, cycle = 0, galaxy = 0;
static void buttons(Top* t, bool freeze, bool burst) {
    t->ui_in = (freeze ? 1 : 0) | (burst ? 2 : 0) | (program_select << 2) | (cycle ? 0x20 : 0) | (galaxy << 6);
    t->ena = 1;
    t->uio_in = 0;
}
static int hsync_pin(Top* t) { return (t->uo_out >> 7) & 1; }
static int vsync_pin(Top* t) { return (t->uo_out >> 3) & 1; }
static int rgb_pins(Top* t) {       // Tiny VGA Pmod order back to 00rrggbb
    int o = t->uo_out;
    return ((o & 1) << 5) | (((o >> 4) & 1) << 4) | (((o >> 1) & 1) << 3) | (((o >> 5) & 1) << 2) | (((o >> 2) & 1) << 1) | ((o >> 6) & 1);
}
#else
#include "Vfp_top.h"
typedef Vfp_top Top;
static int double_rate = 0;
static void buttons(Top* t, bool freeze, bool burst) { t->freeze = freeze; t->burst_request = burst; }
static int hsync_pin(Top* t) { return t->hsync; }
static int vsync_pin(Top* t) { return t->vsync; }
static int rgb_pins(Top* t) { return t->rgb; }
#endif

// One pixel's worth of clocks.
static void step(Top* top) {
    for (int i = 0; i <= double_rate; i++) { top->clk = 0; top->eval(); top->clk = 1; top->eval(); }
}

int main(int argc, char** argv) {
#ifdef TT_TOP
    program_select = getenv("FP_PROGRAM") ? atoi(getenv("FP_PROGRAM")) & 7 : 0;
    cycle = getenv("FP_CYCLE") && atoi(getenv("FP_CYCLE"));        // ui_in[5]: play each program in turn
    galaxy = getenv("FP_GALAXY") ? atoi(getenv("FP_GALAXY")) & 3 : 0;      // ui_in[7:6]: which galaxy
    double_rate = program_select != 0 || cycle;                    // the clock the chip takes those pins to mean
    static char flash_arg[600];
    snprintf(flash_arg, sizeof flash_arg, "+flash=%s", getenv("FP_FLASH") ? getenv("FP_FLASH") : "");
    const char* args[] = {argv[0], flash_arg};
    Verilated::commandArgs(2, args);
#endif
    Top* top = new Top;
#ifdef PLAYER_TB
    top->delay = getenv("FP_DELAY") ? atoi(getenv("FP_DELAY")) & 3 : 0;
#endif
    FILE* out = fopen(argv[1], "wb");
    int freeze_from = -1, freeze_to = -1, burst_from = -1, burst_to = -1, first = 2;
    while (first < argc && (argv[first][0] == 'f' || argv[first][0] == 'b')) {
        if (argv[first][0] == 'f') sscanf(argv[first], "freeze=%d:%d", &freeze_from, &freeze_to);
        else sscanf(argv[first], "burst=%d:%d", &burst_from, &burst_to);
        first++;
    }
    buttons(top, -1 >= freeze_from && -1 < freeze_to, -1 >= burst_from && -1 < burst_to);
    top->rst_n = 0;
    for (int i = 0; i < 8; i++) step(top);
    top->rst_n = 1;
    // Find the raster: line 524's sync pulse starts at pixel 656.
    int waited = 0;
    while (hsync_pin(top) && waited++ < 2000) step(top);
    if (hsync_pin(top)) { printf("no sync pulse after reset\n"); return 1; }
    int want = first, last = atoi(argv[argc - 1]);
    long sync_errors = 0, blank_errors = 0, clocks = 0;
    int x = 657, y = 524, n = -1;                       // the raster position the pins will show after the next step
    while (n <= last) {
        buttons(top, n >= freeze_from && n < freeze_to, n >= burst_from && n < burst_to);
        step(top);                                                // the pins now show (x, y)
        clocks++;
        bool hsync = !(x >= 656 && x < 752), vsync = !(y >= 490 && y < 492);
        if (hsync_pin(top) != hsync || vsync_pin(top) != vsync) sync_errors++;
        bool visible = x < 640 && y < 480;
        if (!visible && rgb_pins(top) != 0) blank_errors++;
        if (visible && n >= 0 && want < argc && n == atoi(argv[want])) fputc(rgb_pins(top), out);
        if (++x == 800) { x = 0; if (++y == 525) { y = 0; if (n >= 0 && want < argc && n == atoi(argv[want])) want++; n++; } }
    }
    fclose(out);
    printf("%ld clocks: %ld sync errors, %ld non-black pixels outside the picture\n", clocks, sync_errors, blank_errors);
    return (sync_errors || blank_errors) ? 1 : 0;
}

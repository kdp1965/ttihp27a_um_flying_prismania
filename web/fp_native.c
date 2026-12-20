/*
 * The web model on this machine, for the check against the Python model and for timing.
 *
 *   fp_native [OPTION ...] OUT.raw FRAME [FRAME ...]
 *       Run from reset and write the pins' picture of the frames asked for (ascending), a byte
 *       a pixel, 00rrggbb: the same file rtl/tb_top.cpp writes from the RTL.  Frames are counted
 *       as the raster shows them (a frozen frame is still a frame).
 *
 *   fp_native [OPTION ...] time FRAMES
 *       Render that many frames from reset and say how long a frame takes: all of them, and
 *       the slowest.
 *
 *   fp_native [OPTION ...] hash FRAMES
 *       Render that many frames from reset and print one checksum of all their pictures (FNV-1a,
 *       32 bits), to hold against the same from the WebAssembly build (time_wasm.mjs).
 *
 * Options, which are the chip's pins and its Pmod:
 *
 *   flash=IMAGE     the QSPI Pmod's flash holds this image (model/flash_image.py writes one), and
 *                   the clock is the fast one (ui_in[7] high), as the flash needs
 *   program=N       ui_in[4:2]: the program, 0..7
 *   galaxy=N        {ui_in[6], ui_in[1]}: which of program 7's four galaxies
 *   cycle=1         ui_in[5]: play each program for 2,048 frames, then the next
 *   cycle_frames=N  ... for N frames (a power of two), as the RTL's bench is built with CYCLE_BITS = 3
 *   freeze=A:B      ui_in[0] is high during frames A..B-1
 *   burst=A:B       ui_in[1] is high during frames A..B-1 (as well as when the galaxy's number has it high)
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "fp_model.h"

static double seconds(void)
{
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return now.tv_sec + now.tv_nsec * 1e-9;
}

static int freeze_from = -1, freeze_to = -1, burst_from = -1, burst_to = -1;
static int switches;                    // the pins that are set once and left: program, cycle, galaxy, clock

// ui_in during raster frame n.
static int pins(int n)
{
    return switches | ((n >= freeze_from && n < freeze_to) ? FP_UI_FREEZE : 0)
                    | ((n >= burst_from && n < burst_to) ? FP_UI_STARBURST : 0);
}

int main(int argc, char **argv)
{
    fp_init();

    // The options.
    int first = 1;
    for (; first < argc && strchr(argv[first], '='); first++) {
        const char *value = strchr(argv[first], '=') + 1;
        if (strncmp(argv[first], "flash=", 6) == 0) {
            FILE *image = fopen(value, "rb");
            if (!image) {
                perror(value);
                return 1;
            }
            size_t size = fread(fp_flash(), 1, fp_flash_size(), image);
            fclose(image);
            if (size == 0) {
                fprintf(stderr, "%s is empty\n", value);
                return 1;
            }
            switches |= FP_UI_FAST_CLOCK;
        } else if (strncmp(argv[first], "program=", 8) == 0) {
            switches |= (atoi(value) & 7) << 2;
        } else if (strncmp(argv[first], "galaxy=", 7) == 0) {
            switches |= ((atoi(value) & 2) ? FP_UI_GALAXY : 0) | ((atoi(value) & 1) ? FP_UI_STARBURST : 0);
        } else if (strncmp(argv[first], "cycle=", 6) == 0) {
            switches |= atoi(value) ? FP_UI_CYCLE : 0;
        } else if (strncmp(argv[first], "cycle_frames=", 13) == 0) {
            fp_set_cycle_frames(atoi(value));
        } else if (strncmp(argv[first], "freeze=", 7) == 0) {
            sscanf(value, "%d:%d", &freeze_from, &freeze_to);
        } else if (strncmp(argv[first], "burst=", 6) == 0) {
            sscanf(value, "%d:%d", &burst_from, &burst_to);
        } else {
            fprintf(stderr, "what is %s?\n", argv[first]);
            return 2;
        }
    }
    if (argc - first < 2) {
        fprintf(stderr, "usage: fp_native [flash=IMAGE] [program=N] [galaxy=N] [cycle=1] [freeze=A:B] [burst=A:B] OUT.raw FRAME ...\n"
                        "   or: fp_native [OPTION ...] time FRAMES   or: fp_native [OPTION ...] hash FRAMES\n");
        return 2;
    }
    const char *what = argv[first];
    fp_reset(switches);

    if (strcmp(what, "time") == 0) {
        int frames = atoi(argv[first + 1]);
        double slowest = 0, total = 0;
        int slowest_frame = 0, slowest_age = 0;
        for (int n = 0; n < frames; n++) {
            double start = seconds();
            fp_render();
            fp_rgba();
            double took = seconds() - start;
            total += took;
            if (took > slowest) {
                slowest       = took;
                slowest_frame = n;
                slowest_age   = fp_light_age();
            }
            fp_step(pins(n));
        }
        printf("%d frames: %.3f ms a frame on average (%.0f frames a second), the slowest %.3f ms (frame %d, light age %d)\n",
               frames, 1e3 * total / frames, frames / total, 1e3 * slowest, slowest_frame, slowest_age);
        return 0;
    }

    if (strcmp(what, "hash") == 0) {
        int frames = atoi(argv[first + 1]);
        uint32_t hash = 2166136261u;
        for (int n = 0; n < frames; n++) {
            fp_render();
            const uint8_t *picture = fp_picture();
            for (int index = 0; index < FP_WIDTH * FP_HEIGHT; index++)
                hash = (hash ^ picture[index]) * 16777619u;
            fp_step(pins(n));
        }
        printf("%d frames: checksum %08x\n", frames, hash);
        return 0;
    }

    FILE *out = fopen(what, "wb");
    if (!out) {
        perror(what);
        return 1;
    }
    int want = first + 1, last = atoi(argv[argc - 1]);
    for (int n = 0; n <= last; n++) {
        if (want < argc && n == atoi(argv[want])) {
            fp_render();
            fwrite(fp_picture(), 1, FP_WIDTH * FP_HEIGHT, out);
            want++;
        }
        fp_step(pins(n));
    }
    fclose(out);
    return 0;
}

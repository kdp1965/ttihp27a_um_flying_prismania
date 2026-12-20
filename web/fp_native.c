/*
 * The web model on this machine, for the check against the Python model and for timing.
 *
 *   fp_native OUT.raw [freeze=A:B] [burst=A:B] FRAME [FRAME ...]
 *       Run from reset and write the pins' picture of the frames asked for (ascending), a byte
 *       a pixel, 00rrggbb: the same file rtl/tb_top.cpp writes from the RTL.  freeze=A:B and
 *       burst=A:B hold that button down during frames A..B-1.  Frames are counted as the raster
 *       shows them (a frozen frame is still a frame).
 *
 *   fp_native time FRAMES
 *       Render that many frames from reset and say how long a frame takes: all of them, and
 *       the slowest.
 *
 *   fp_native hash FRAMES
 *       Render that many frames from reset and print one checksum of all their pictures (FNV-1a,
 *       32 bits), to hold against the same from the WebAssembly build (time_wasm.mjs).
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

int main(int argc, char **argv)
{
    if (argc < 3) {
        fprintf(stderr, "usage: fp_native OUT.raw [freeze=A:B] [burst=A:B] FRAME ...   or   fp_native time|hash FRAMES\n");
        return 2;
    }
    fp_init();

    if (strcmp(argv[1], "time") == 0) {
        int frames = atoi(argv[2]);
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
            fp_step(0);
        }
        printf("%d frames: %.3f ms a frame on average (%.0f frames a second), the slowest %.3f ms (frame %d, light age %d)\n",
               frames, 1e3 * total / frames, frames / total, 1e3 * slowest, slowest_frame, slowest_age);
        return 0;
    }

    if (strcmp(argv[1], "hash") == 0) {
        int frames = atoi(argv[2]);
        uint32_t hash = 2166136261u;
        for (int n = 0; n < frames; n++) {
            fp_render();
            const uint8_t *picture = fp_picture();
            for (int index = 0; index < FP_WIDTH * FP_HEIGHT; index++)
                hash = (hash ^ picture[index]) * 16777619u;
            fp_step(0);
        }
        printf("%d frames: checksum %08x\n", frames, hash);
        return 0;
    }

    FILE *out = fopen(argv[1], "wb");
    if (!out) {
        perror(argv[1]);
        return 1;
    }
    int freeze_from = -1, freeze_to = -1, burst_from = -1, burst_to = -1, first = 2;
    while (first < argc && (argv[first][0] == 'f' || argv[first][0] == 'b')) {
        if (argv[first][0] == 'f')
            sscanf(argv[first], "freeze=%d:%d", &freeze_from, &freeze_to);
        else
            sscanf(argv[first], "burst=%d:%d", &burst_from, &burst_to);
        first++;
    }
    int want = first, last = atoi(argv[argc - 1]);
    for (int n = 0; n <= last; n++) {
        int ui_in = ((n >= freeze_from && n < freeze_to) ? FP_UI_FREEZE : 0)
                  | ((n >= burst_from && n < burst_to) ? FP_UI_STARBURST : 0);
        if (want < argc && n == atoi(argv[want])) {
            fp_render();
            fwrite(fp_picture(), 1, FP_WIDTH * FP_HEIGHT, out);
            want++;
        }
        fp_step(ui_in);
    }
    fclose(out);
    return 0;
}

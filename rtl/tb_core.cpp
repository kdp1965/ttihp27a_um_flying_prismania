// Integration bench: run fp_core (sequencer + picture) from reset and dump the RGB222 pixels
// of the requested frames (ascending), one byte per visible pixel (00rrggbb).
//   tb_core OUT.raw FRAME [FRAME ...]
#include <cstdio>
#include <cstdlib>
#include "Vfp_core.h"

int main(int argc, char** argv) {
    Vfp_core* top = new Vfp_core;
    FILE* out = fopen(argv[1], "wb");
    top->advance = 1; top->burst_request = 0;
    top->rst_n = 0; top->pixel_x = 0; top->pixel_y = 0; top->frame = 0;
    top->clk = 0; top->eval(); top->clk = 1; top->eval();
    top->rst_n = 1;
    // The line before the first frame: the sky prepares its first columns in its blanking.
    for (int x = 640; x < 800; x++) { top->pixel_x = x; top->pixel_y = 524; top->clk = 0; top->eval(); top->clk = 1; top->eval(); }
    // (That passed the sequencer's tick once; start again so frame 0 shows the reset state.)
    top->rst_n = 0; top->pixel_x = 0; top->pixel_y = 0; top->clk = 0; top->eval(); top->clk = 1; top->eval(); top->rst_n = 1;
    int want = 2, last = atoi(argv[argc - 1]);
    for (int n = 0; n <= last; n++) {
        bool dump = n == atoi(argv[want]);
        top->frame = n & 2047;
        for (int y = 0; y < 525; y++) for (int x = 0; x < 800; x++) {
            top->pixel_x = x; top->pixel_y = y;
            top->clk = 0; top->eval();
            if (dump && x < 640 && y < 480) fputc(top->rgb, out);
            top->clk = 1; top->eval();
        }
        if (dump) want++;
    }
    fclose(out);
    return 0;
}

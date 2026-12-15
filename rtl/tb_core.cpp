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
    // The picture comes out two clocks after its raster position goes in.
    int want = 2, last = atoi(argv[argc - 1]);
    int was_x[2] = {799, 799}, was_y[2] = {524, 524}, was_n[2] = {-1, -1};
    for (int n = 0; n <= last + 1; n++) {
        top->frame = n & 32767;
        for (int y = 0; y < 525; y++) for (int x = 0; x < 800; x++) {
            if (n == last + 1 && (y > 0 || x > 1)) break;      // just long enough for the last pixels to come out
            top->pixel_x = x; top->pixel_y = y;
            top->clk = 0; top->eval();
            if (want < argc && was_n[1] == atoi(argv[want]) && was_x[1] < 640 && was_y[1] < 480) fputc(top->rgb, out);
            if (want < argc && was_n[1] == atoi(argv[want]) && was_x[1] == 639 && was_y[1] == 479) want++;
            was_x[1] = was_x[0]; was_y[1] = was_y[0]; was_n[1] = was_n[0];
            was_x[0] = x; was_y[0] = y; was_n[0] = n;
            top->clk = 1; top->eval();
        }
    }
    fclose(out);
    return 0;
}

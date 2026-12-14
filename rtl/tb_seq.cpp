// Sequencer bench: run fp_sequencer alone from reset for N frames, scanning the full raster,
// and print its outputs once per frame.
//   tb_seq N [A:B ...] > outputs.txt      A:B: hold the starburst button down during frames A..B-1
#include <cstdlib>
#include <cstdio>
#include "Vfp_sequencer.h"
#include "tb_seq_outputs.h"

int main(int argc, char** argv) {
    int frames = atoi(argv[1]);
    Vfp_sequencer* top = new Vfp_sequencer;
    top->advance = 1; top->burst_request = 0;
    top->rst_n = 0; top->pixel_x = 0; top->pixel_y = 0; top->frame = 0;
    top->clk = 0; top->eval(); top->clk = 1; top->eval();
    top->rst_n = 1;
    for (int n = 0; n < frames; n++) {
        top->frame = n & 2047;
        top->burst_request = 0;
        for (int a = 2; a < argc; a++) { int from, to; sscanf(argv[a], "%d:%d", &from, &to); if (n >= from && n < to) top->burst_request = 1; }
        for (int y = 0; y < 525; y++) for (int x = 0; x < 800; x++) {
            top->pixel_x = x; top->pixel_y = y;
            top->clk = 0; top->eval();
            if (x == 0 && y == 0) print_outputs(stdout, top);
            top->clk = 1; top->eval();
        }
    }
    return 0;
}

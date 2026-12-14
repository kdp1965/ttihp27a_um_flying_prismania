// Sequencer bench: run fp_sequencer alone from reset for N frames, scanning the full raster,
// and print its outputs once per frame.  The running sums it reads while aiming a shooting
// star are supplied here as fp_frame would compute them: x cos + y sin, x sin - y cos.
//   tb_seq N [A:B ...] > outputs.txt      A:B: hold the starburst button down during frames A..B-1
#include <cstdlib>
#include <cstdio>
#include "Vfp_sequencer.h"
#include "tb_seq_outputs.h"

static long as_signed(long v, int bits) { return (v & (1L << (bits - 1))) ? v - (1L << bits) : v; }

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
            long c = as_signed(top->streak_cos, 10), s = as_signed(top->streak_sin, 10);
            top->along_sum  = (x * c + y * s + as_signed(top->streak_along, 22)) & 0x3FFFFF;
            top->across_sum = (x * s - y * c + as_signed(top->streak_across, 22)) & 0x3FFFFF;
            top->eval();
            top->clk = 1; top->eval();
        }
    }
    return 0;
}

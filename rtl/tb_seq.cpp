// Sequencer bench: run fp_sequencer alone from reset for N frames, scanning the full raster,
// and print its outputs once per frame.
//   tb_seq N CENTERS [A:B ...] > outputs.txt
//     CENTERS  where each of the 18 prisms is in every frame (little-endian 16-bit x, y), so the
//              bench can play the picture's part and flag the center of the watched prism
//     A:B      hold the starburst button down during frames A..B-1
#include <cstdlib>
#include <cstdio>
#include <vector>
#include "Vfp_sequencer.h"
#include "tb_seq_outputs.h"

int main(int argc, char** argv) {
    int frames = atoi(argv[1]);
    std::vector<unsigned short> centers(frames * 36);
    FILE* f = fopen(argv[2], "rb");
    if (!f || fread(centers.data(), 2, centers.size(), f) != centers.size()) { fprintf(stderr, "cannot read %s\n", argv[2]); return 2; }
    fclose(f);
    Vfp_sequencer* top = new Vfp_sequencer;
    top->advance = 1; top->burst_request = 0; top->watch_here = 0;
    top->rst_n = 0; top->pixel_x = 0; top->pixel_y = 0;
    top->clk = 0; top->eval(); top->clk = 1; top->eval();
    top->rst_n = 1;
    for (int n = 0; n < frames; n++) {
        top->burst_request = 0;
        for (int a = 3; a < argc; a++) { int from, to; sscanf(argv[a], "%d:%d", &from, &to); if (n >= from && n < to) top->burst_request = 1; }
        for (int y = 0; y < 525; y++) for (int x = 0; x < 800; x++) {
            top->pixel_x = x; top->pixel_y = y;
            top->clk = 0; top->eval();
            if (x == 0 && y == 0) print_outputs(stdout, top);
            top->watch_here = x == centers[n * 36 + top->watch * 2] && y == centers[n * 36 + top->watch * 2 + 1];
            top->eval();
            top->clk = 1; top->eval();
        }
    }
    return 0;
}

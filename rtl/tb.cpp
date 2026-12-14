// Picture bench: for each setup file, scan one full 800 x 525 raster, one pixel per clock, and
// dump the outputs of the visible pixels.
//   tb OUT.raw SETUP.txt [SETUP.txt ...]      setup file: one "name value" per line
// Per pixel, 25 bytes: for planes 1..3 {opaque, paint r g b, light r g b}, the light engine's
// r g b, then the final RGB222 byte (00rrggbb).
// The picture's outputs belong to the raster position of LATENCY clocks earlier.
#include <cstdio>
#include <fstream>
#include <vector>
#include "Vfp_tb.h"
#include "tb_setup.h"

static const int LATENCY = 2;

static void put18(unsigned char* p, unsigned v) { p[0] = (v >> 12) & 63; p[1] = (v >> 6) & 63; p[2] = v & 63; }

int main(int argc, char** argv) {
    Vfp_tb* top = new Vfp_tb;
    FILE* out = fopen(argv[1], "wb");
    FILE* seen = fopen("build/seen.txt", "w");     // per setup: how often and where the watched prism's center was flagged
    std::vector<unsigned char> picture(480 * 640 * 25);
    for (int a = 2; a < argc; a++) {
        std::map<std::string, long> s;
        std::ifstream in(argv[a]);
        std::string name; long value;
        while (in >> name >> value) s[name] = value;
        apply_setup(top, s);
        // The raster positions to clock through: the horizontal blanking of the line before
        // (the sky prepares its first two columns there), one whole raster, and a few more
        // for the last pixels to come out of the pipeline.
        std::vector<std::pair<int, int> > scan;
        for (int x = 640 - LATENCY; x < 800; x++) scan.push_back(std::make_pair(x, 524));
        for (int y = 0; y < 525; y++) for (int x = 0; x < 800; x++) scan.push_back(std::make_pair(x, y));
        for (int x = 0; x < LATENCY; x++) scan.push_back(std::make_pair(x, 0));
        int flags = 0, flag_x = -1, flag_y = -1;
        size_t whole = 160 + LATENCY;               // where the whole raster starts in 'scan'
        for (size_t t = 0; t < scan.size(); t++) {
            top->pixel_x = scan[t].first; top->pixel_y = scan[t].second;
            top->clk = 0; top->eval();
            if (top->watch_here && t >= whole && t < whole + 800 * 525) { flags++; flag_x = scan[t].first; flag_y = scan[t].second; }
            if (t >= whole + LATENCY) {
                int x = scan[t - LATENCY].first, y = scan[t - LATENCY].second;      // the pixel now coming out
                if (x < 640 && y < 480) {
                    unsigned char* p = &picture[(y * 640 + x) * 25];
                    for (int k = 0; k < 3; k++) {
                        p[k * 7] = (top->plane_opaque >> k) & 1;
                        put18(p + k * 7 + 1, (unsigned)((top->plane_paint >> (18 * k)) & 0x3FFFF));
                        put18(p + k * 7 + 4, (unsigned)((top->plane_light >> (18 * k)) & 0x3FFFF));
                    }
                    put18(p + 21, top->impact_light);
                    p[24] = top->rgb;
                }
            }
            top->clk = 1; top->eval();
        }
        fwrite(picture.data(), 1, picture.size(), out);
        fprintf(seen, "%d %d %d\n", flags, flag_x, flag_y);
    }
    fclose(seen);
    fclose(out);
    return 0;
}

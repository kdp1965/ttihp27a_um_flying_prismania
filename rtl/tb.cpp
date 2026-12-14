// Bench driver: for each setup file, scan one full 800 x 525 raster, one pixel per clock, and
// dump the outputs of the visible pixels.
//   tb OUT.raw SETUP.txt [SETUP.txt ...]      setup file: one "name value" per line
// Per pixel, 25 bytes: for planes 1..3 {opaque, paint r g b, light r g b}, the light engine's
// r g b, then the final RGB222 byte (00rrggbb).
#include <cstdio>
#include <fstream>
#include "Vfp_tb.h"
#include "tb_setup.h"

static void put18(FILE* f, unsigned v) { fputc((v >> 12) & 63, f); fputc((v >> 6) & 63, f); fputc(v & 63, f); }

static void tick(Vfp_tb* top) { top->clk = 0; top->eval(); top->clk = 1; top->eval(); }

int main(int argc, char** argv) {
    Vfp_tb* top = new Vfp_tb;
    FILE* out = fopen(argv[1], "wb");
    FILE* seen = fopen("build/seen.txt", "w");     // per setup: how often and where the watched prism's center was flagged
    for (int a = 2; a < argc; a++) {
        std::map<std::string, long> s;
        std::ifstream in(argv[a]);
        std::string name; long value;
        while (in >> name >> value) s[name] = value;
        apply_setup(top, s);
        // The horizontal blanking of the line before: the sky prepares its first two columns
        // there, and its last pixel loads the shooting star's running sums.
        for (int x = 640; x < 800; x++) { top->pixel_x = x; top->pixel_y = 524; tick(top); }
        int flags = 0, flag_x = -1, flag_y = -1;
        for (int y = 0; y < 525; y++) for (int x = 0; x < 800; x++) {
            top->pixel_x = x; top->pixel_y = y;
            top->clk = 0; top->eval();
            if (top->watch_here) { flags++; flag_x = x; flag_y = y; }
            if (x < 640 && y < 480) {
                for (int p = 0; p < 3; p++) {
                    fputc((top->plane_opaque >> p) & 1, out);
                    put18(out, (unsigned)((top->plane_paint >> (18 * p)) & 0x3FFFF));
                    put18(out, (unsigned)((top->plane_light >> (18 * p)) & 0x3FFFF));
                }
                put18(out, top->impact_light);
                fputc(top->rgb, out);
            }
            top->clk = 1; top->eval();
        }
        fprintf(seen, "%d %d %d\n", flags, flag_x, flag_y);
    }
    fclose(seen);
    fclose(out);
    return 0;
}

// The flash reader against the flash model, with this bench as the picture.
//
// For each delay on the way back from the flash (0, 1, 2 fast clocks): the reader must find the
// flash, and then every nibble of many reads must be the image's: reads begun at random
// addresses, taken at random paces with pauses, and cut short by the next read.  With a delay
// of 3 clocks, or an erased flash, it must report no flash.
//
// The picture's side of the bargain: it changes 'start', 'address' and 'take' just after a
// pixel edge and looks at 'present', 'valid' and 'nibble' at a pixel edge.
#include <cstdio>
#include <cstdlib>
#include <vector>
#include "Vfp_flash_tb.h"
#include "verilated.h"

static Vfp_flash_tb* top;
static const unsigned char MAGIC[8] = {0x5A, 0xA5, 0x3C, 0xC3, 0x0F, 0xF0, 0x69, 0x96};

// One fast clock.  Returns true if it was a pixel edge.
static bool fast_clock() {
    bool pixel_edge = top->phase_out;
    top->clk = 0; top->eval();
    top->clk = 1; top->eval();
    return pixel_edge;
}

// Run to the next pixel edge and through it; what the picture saw at that edge is left in seen_*.
static int seen_present, seen_valid, seen_nibble;
static void pixel_clock() {
    for (;;) {
        seen_present = top->present; seen_valid = top->valid; seen_nibble = top->nibble;
        if (fast_clock()) return;
    }
}

static void reset() {
    top->reset_n = 0; top->start = 0; top->take = 0; top->address = 0;
    for (int i = 0; i < 8; i++) fast_clock();
    top->reset_n = 1;
}

int main(int argc, char** argv) {
    // The image: MAGIC, then bytes from a little generator.
    std::vector<unsigned char> image(1 << 16);
    unsigned seed = 12345;
    for (size_t i = 0; i < image.size(); i++) { seed = seed * 1103515245u + 12345u; image[i] = i < 8 ? MAGIC[i] : (seed >> 16) & 0xFF; }
    FILE* f = fopen("build/flash_test.hex", "w");
    for (size_t i = 0; i < image.size(); i++) fprintf(f, "%02x\n", image[i]);
    fclose(f);
    const char* args[] = {argv[0], "+flash=build/flash_test.hex"};
    Verilated::commandArgs(2, args);
    top = new Vfp_flash_tb;

    long bad = 0, reads = 0, nibbles = 0;
    for (int delay = 0; delay < 3; delay++) {
        top->delay = delay; top->blank = 0;
        reset();
        int waited = 0;
        do pixel_clock(); while (!seen_present && ++waited < 2000);
        printf("delay %d: flash %s after %d pixel clocks\n", delay, seen_present ? "found" : "NOT FOUND", waited);
        if (!seen_present) { bad++; continue; }
        long wrong = 0;
        for (int trial = 0; trial < 400; trial++) {
            unsigned where = rand() % 60000;
            int count = 1 + rand() % 400, pace = rand() % 4;         // pace 0: take every nibble at once
            top->start = 1; top->address = where; top->take = 0;
            pixel_clock();
            top->start = 0;
            long index = 0; int since_start = 0;
            while (index < count) {
                pixel_clock();
                if (++since_start > 100000) { wrong++; break; }
                top->take = 0;
                if (!seen_valid) continue;
                // The stream's current nibble is showing.  Take it or let it wait.
                if (pace == 0 || rand() % (pace + 1) == 0) {
                    int want = (index & 1) ? image[where + index / 2] & 15 : image[where + index / 2] >> 4;
                    if (seen_nibble != want) { if (wrong < 3) printf("   read at %u, nibble %ld: got %x, want %x\n", where, index, seen_nibble, want); wrong++; }
                    index++; nibbles++;
                    top->take = 1;
                }
            }
            reads++;
            pixel_clock();
            top->take = 0;
        }
        printf("delay %d: %ld wrong nibbles\n", delay, wrong);
        bad += wrong;
    }
    // No flash: an answer that comes too late for any latency, and an erased flash.
    for (int which = 0; which < 2; which++) {
        top->delay = which ? 0 : 3; top->blank = which;
        reset();
        int found = 0;
        for (int i = 0; i < 3000; i++) { pixel_clock(); found |= seen_present; }
        printf("%s: %s\n", which ? "erased flash" : "delay 3", found ? "FOUND (wrong)" : "no flash reported");
        bad += found;
    }
    printf("%ld reads, %ld nibbles checked\n", reads, nibbles);
    printf("%s\n", bad == 0 ? "PASS: the reader delivers the flash's nibbles at every latency" : "FAIL");
    return bad != 0;
}

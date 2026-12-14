// What a good board reports: runs the chip and its frame checker (fancy_board.v) from reset
// and prints the checker's values at the end of every frame, in the format of frame_uart.v.
//   tb_board FRAMES > build/expected_frames.txt
#include <cstdio>
#include <cstdlib>
#include "Vfancy_board.h"

int main(int argc, char** argv) {
    int frames = argc > 1 ? atoi(argv[1]) : 600;
    Vfancy_board* board = new Vfancy_board;
    board->ui_in = 0;
    board->rst_n = 0;
    for (int i = 0; i < 64; i++) { board->clk = 0; board->eval(); board->clk = 1; board->eval(); }
    board->rst_n = 1;
    int printed = 0;
    while (printed < frames) {
        board->clk = 0; board->eval();
        board->clk = 1; board->eval();
        if (board->frame_done) {
            printf("%04x %04x %03x %03x %03x 00\n", board->frame_number, board->signature, board->lines,
                   board->shortest_line, board->longest_line);
            printed++;
        }
    }
    return 0;
}

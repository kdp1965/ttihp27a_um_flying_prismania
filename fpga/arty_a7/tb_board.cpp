// What a good board reports: runs the chip and its frame checker, with a model of the flash on the
// Pmod's pins (prismania_board_sim.v), from reset in fast-clock mode, and prints the checker's values
// at the end of every frame in the format of frame_uart.v.
//   tb_board FRAMES PROGRAM FLASH.hex [GALAXY] > build/expected_p<PROGRAM>.txt
// GALAXY (0..3) is which of program 7's galaxies: its two bits are held on ui_in[6] and ui_in[1].
#include <cstdio>
#include <cstdlib>
#include "Vprismania_board_sim.h"
#include "verilated.h"

int main(int argc, char** argv) {
    int frames = argc > 1 ? atoi(argv[1]) : 600;
    int program = argc > 2 ? atoi(argv[2]) & 7 : 0;
    static char flash_arg[600];
    snprintf(flash_arg, sizeof flash_arg, "+flash=%s", argc > 3 ? argv[3] : "");
    const char* args[] = {argv[0], flash_arg};
    Verilated::commandArgs(2, args);
    Vprismania_board_sim* board = new Vprismania_board_sim;
    int galaxy = argc > 4 ? atoi(argv[4]) & 3 : 0;
    board->ui_in = 0x80 | (program << 2) | ((galaxy & 1) << 1) | ((galaxy & 2) << 5);   // the fast clock, the program, the galaxy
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

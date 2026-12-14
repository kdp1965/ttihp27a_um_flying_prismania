// Bench for frame_uart.v: hands it two frames' values, reads the serial line back the way a
// receiver does (sampling each bit at its middle) and prints the text.
#include <cstdio>
#include <string>
#include "Vframe_uart.h"

static const int CLOCKS_PER_BIT = 219;
static Vframe_uart* uart;
static void tick() { uart->clk = 0; uart->eval(); uart->clk = 1; uart->eval(); }

int main() {
    uart = new Vframe_uart;
    uart->rst_n = 0; uart->frame_done = 0;
    for (int i = 0; i < 8; i++) tick();
    uart->rst_n = 1;
    std::string text;
    for (int frame = 0; frame < 2; frame++) {
        uart->frame_number = frame ? 0xFEDC : 0x0012; uart->signature = frame ? 0xBA98 : 0x3456;
        uart->lines = frame ? 0x765 : 0x20D;           uart->shortest_line = frame ? 0x432 : 0x320;
        uart->longest_line = frame ? 0x10F : 0x321;    uart->inputs = frame ? 0xA5 : 0x3C;
        uart->frame_done = 1; tick(); uart->frame_done = 0;
        for (int waited = 0; waited < 30 * 10 * CLOCKS_PER_BIT; waited++) {
            tick();
            if (!uart->serial) {                                        // a start bit: read the character
                for (int i = 0; i < CLOCKS_PER_BIT / 2; i++) tick();
                int value = 0;
                for (int bit = 0; bit < 8; bit++) {
                    for (int i = 0; i < CLOCKS_PER_BIT; i++) tick();
                    value |= uart->serial << bit;
                }
                for (int i = 0; i < CLOCKS_PER_BIT; i++) tick();
                if (!uart->serial) text += "<no stop bit>";
                text += (char)value;
            }
        }
    }
    printf("%s", text.c_str());
    bool good = text == "0012 3456 20d 320 321 3c\r\nfedc ba98 765 432 10f a5\r\n";
    printf("%s\n", good ? "PASS: the serial text is right" : "FAIL");
    return good ? 0 : 1;
}

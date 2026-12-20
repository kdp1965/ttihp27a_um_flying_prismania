/*
 * Flying Prismania, the web model: what the chip's pins show, worked out without the chip.
 *
 * model/prismania.py is the picture as arithmetic: every pixel from (x, y, frame), a setup
 * that changes once a frame, and nothing else.  The RTL is checked against it pixel for pixel.
 * fp_model.c is that same arithmetic in C, written to be quick: it works a pixel out only where
 * a layer can put something on it, and looks up what the chip has to compute (the polar
 * converter's answer, the hashes).  web/check_web.py holds it to the Python model on every pixel.
 *
 * One frame, as a page or a bench uses it:
 *
 *     fp_init();                       once
 *     fp_reset(ui_in);                 the chip's reset, with the pins as they are then
 *     for every frame:
 *         fp_render();                 the picture of the frame the chip is on
 *         ... fp_picture() or fp_rgba() ...
 *         fp_step(ui_in);              the end of the frame: the buttons, the sequencer's step
 */
#ifndef FP_MODEL_H
#define FP_MODEL_H

#include <stdint.h>

#define FP_WIDTH  640
#define FP_HEIGHT 480

// The pins of ui_in that the chip's own show uses.
#define FP_UI_FREEZE    0x01            // ui_in[0]: hold the animation still
#define FP_UI_STARBURST 0x02            // ui_in[1]: make the next hit a starburst

void            fp_init(void);          // build the lookup tables (once)
void            fp_reset(int ui_in);    // reset the chip
void            fp_render(void);        // work out the picture of the frame the chip is on
void            fp_step(int ui_in);     // end the frame: sample the buttons, step the sequencer and the frame counter
const uint8_t  *fp_picture(void);       // the rendered picture: a byte a pixel, 00rrggbb, as the pins have it
const uint32_t *fp_rgba(void);          // the same as canvas pixels (red in the low byte), made when asked for
const uint32_t *fp_frame(int ui_in);    // fp_render, fp_rgba and fp_step in one call: a page's whole frame
int             fp_frame_number(void);  // the chip's frame counter, 0..32767
int             fp_light_age(void);     // frames since the last hit (255: nothing is lit), for a bench's report

#endif

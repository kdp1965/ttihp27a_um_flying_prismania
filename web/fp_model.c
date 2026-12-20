/*
 * Flying Prismania, the web model: what the chip's pins show, worked out without the chip.
 *
 * This is model/prismania.py in C.  Every expression below is the Python model's (and so the
 * RTL's), with the same names where it has one, on the same integers: the tables come out of
 * the Python model itself (gen_tables.py writes fp_tables.h).  What is different is only how
 * much of it is done for a pixel:
 *
 *   the sky          never changes, so it is worked out once (sky_init)
 *   the stars        a star is one pixel, five, or at most one 16-pixel cell; each cell of the
 *                    lattice that is on the screen is visited, not each pixel
 *   the prisms       a plane's pixels are worked out only inside its birds' boxes
 *   the light        the polar converter's answer depends only on where a pixel is from the
 *                    light's center, so every answer it can give is in a table (polar_init);
 *                    a hash that the chip takes of an angle bin is taken once per bin and
 *                    frame, not once per pixel; and a part of the light that cannot reach a
 *                    pixel this frame (it is off, or too far) is not looked at there
 *   shooting stars   only the stretch of the path where the star is
 *
 * None of that changes a pixel: web/check_web.py compares whole frames with the Python model.
 *
 * The player's programs (1 to 7) are here too, read from the flash's image as src/fp_player.v
 * reads the flash: the memory's 2 KB, a script's row for every frame, pictures.  See "The
 * player" below.
 *
 * In C, >> of a negative int is an arithmetic shift on every compiler this is built with (clang,
 * Emscripten), which is what the model's >> is.  Python's % is modulo() here, and a left shift
 * of what may be negative is written as a multiplication.
 */
#include <string.h>
#include "fp_model.h"
#include "fp_tables.h"

// ==================================================================================================
// Small arithmetic
// ==================================================================================================

static const uint8_t WHITE[3] = {63, 63, 63};

static inline int minimum(int a, int b)
{
    return a < b ? a : b;
}

static inline int maximum(int a, int b)
{
    return a > b ? a : b;
}

static inline int clip(int value, int low, int high)
{
    return value < low ? low : value > high ? high : value;
}

static inline int magnitude(int value)
{
    return value < 0 ? -value : value;
}

// Python's %: the result has the sign of the divisor.
static inline int modulo(int value, int divisor)
{
    int rest = value % divisor;
    return rest < 0 ? rest + divisor : rest;
}

// One mixing round on 16 bits (hash_round in the model).
static inline int rotate16(int x, int n)
{
    return ((x << n) | (x >> (16 - n))) & 0xFFFF;
}

// The 16-bit mixing hash without adders: three AND-XOR rounds.
static int hash16(int value, int salt)
{
    int x = ((value ^ (value << 8)) & 0xFFFF) ^ salt;
    x = x ^ (rotate16(x, 1) & rotate16(x, 8))  ^ rotate16(x, 2);
    x = x ^ (rotate16(x, 3) & rotate16(x, 5))  ^ rotate16(x, 7);
    x = x ^ (rotate16(x, 6) & rotate16(x, 11)) ^ rotate16(x, 13);
    return x;
}

// A triangle wave, 256 steps per cycle, -64..64.
static int triangle(int phase)
{
    phase &= 255;
    int size = (phase & 64) ? 64 - (phase & 63) : (phase & 63);
    return (phase & 128) ? -size : size;
}

// A short triangular bump around 'center' of an 8-bit phase.
static int pulse(int phase, int center, int width)
{
    int distance = magnitude(((phase - center + 128) & 255) - 128);
    return maximum(width - distance, 0);
}

// A small four-point glint: horizontal arm 'arm', vertical arm a little longer.
static inline int plus(int du, int dv, int arm)
{
    return (dv == 0 && magnitude(du) <= arm) || (du == 0 && magnitude(dv) <= arm + (arm >> 2) + 1);
}

// Signed difference of two 12-bit angles, -2048..2047.
static inline int angle_diff(int theta, int reference)
{
    return ((theta - reference + 2048) & 4095) - 2048;
}

// ==================================================================================================
// Tables made once
// ==================================================================================================

// A 6-bit channel value dimmed to a brightness level (at_level in the model): LEVELED[level][value].
static uint8_t  LEVELED[16][64];

// 32 log2(value) for 0..2048 and 128 log2(radius) for every radius the converter can give.
static int16_t  LOG32[2049];
static int16_t  LOG128[1024];

// The polar converter's answer for every place a raster position can be from the light's center:
// polar[tilt][dy + 511][dx] for dx >= 0, radius in the low half, angle in the high half.  A
// position to the left of the center has the answer of the one opposite it, half a turn on
// (polar_of).  The center is ten bits across and nine down, and the raster goes to 799 across,
// so dx is within +-1023 and dy within +-511.  With the script's tilt the converter is given
// twice the vertical distance: that is the second table.
//
// The chip's converter keeps ten bits of the radius (src/fp_polar.v), so a radius of 1,024 or
// more wraps, and it does here.  No radius is that large with the center on the screen and no
// tilt; a tilted view has them when its center is far from the middle (docs/info.md says where
// to keep it).  There the Python model, which does not wrap, is not the chip's picture.
enum { POLAR_DY = 511, POLAR_DX = 1024 };
static uint32_t polar[2][2 * POLAR_DY + 1][POLAR_DX];

// box_reach[R]: how far, across or down, a pixel whose radius is below R can be from a center
// that is on the screen (not tilted).  radius_limit[L]: one more than the largest radius whose
// 128 log2 is below L.
static int16_t  box_reach[1025];
static int16_t  radius_limit[1536];

// The output: the dither's answer for a 6-bit channel in each cell of the 4 x 4 pattern, and
// the canvas color of each of the 64 colors the pins can show.
static uint8_t  DITHER[16][64];
static uint32_t CANVAS[64];

// A star's hash, for each cell of the 64 x 64 lattice.
static uint16_t star_hash[64 * 64];

// The sky's color at every pixel.
static uint8_t  sky_color[H * W * 3];

// The picture being made: six bits a channel, then what the pins show, then canvas pixels.
static uint8_t  color[H * W * 3];
static uint8_t  picture[H * W];
static uint32_t canvas[H * W];

// (dx, dy) -> (radius in pixels, angle in 4096ths of a turn): cordic() in the model.
static void cordic(int dx, int dy, int *radius, int *angle)
{
    int flip = dx < 0;
    int x    = (flip ? -dx : dx) * 4;
    int y    = (flip ? -dy : dy) * 4;
    int z    = flip ? 8192 : 0;
    for (int i = 0; i < CORDIC_STEPS; i++) {
        int up     = y > 0;
        int x_next = i < CORDIC_X_STEPS ? (up ? x + (y >> i) : x - (y >> i)) : x;
        y = up ? y - (x >> i) : y + (x >> i);
        z = up ? z + ATAN[i] : z - ATAN[i];
        x = x_next;
    }
    *radius = (x >> 3) + (x >> 5) - (x >> 8);
    *angle  = (z >> 2) & 4095;
}

// The converter's answer from the table ('tilt': the script's tilt, twice the vertical distance).
static inline void polar_of(int tilt, int dx, int dy, int *radius, int *angle)
{
    if (dx >= 0) {
        uint32_t entry = polar[tilt][dy + POLAR_DY][dx];
        *radius = entry & 0xFFFF;
        *angle  = entry >> 16;
    } else {
        // cordic() turns such a pixel half a turn first: the same steps, 8192 more in z.
        uint32_t entry = polar[tilt][-dy + POLAR_DY][-dx];
        *radius = entry & 0xFFFF;
        *angle  = ((entry >> 16) + 2048) & 4095;
    }
}

// The position of a value's leading one.
static int leading_one(int value)
{
    int position = 0;
    while (value >> (position + 1))
        position++;
    return position;
}

static void tables_init(void)
{
    // at_level: optionally three quarters, then a right shift; nothing from level 12.
    for (int level = 0; level < 16; level++)
        for (int value = 0; value < 64; value++) {
            int three_quarters = (level & 1) ? value - (value >> 2) : value;
            LEVELED[level][value] = level >= 12 ? 0 : three_quarters >> (level >> 1);
        }

    // log32 and log128: the leading one's position and a table of the bits after it.
    for (int value = 0; value <= 2048; value++) {
        int v    = maximum(value, 1);
        int msb  = leading_one(v);
        int mant = (msb >= 5 ? v >> (msb - 5) : v << (5 - msb)) & 31;
        LOG32[value] = 32 * msb + MANT[mant];
    }
    for (int value = 0; value < 1024; value++) {
        int v    = maximum(value, 1);
        int msb  = leading_one(v);
        int mant = (msb >= 7 ? v >> (msb - 7) : v << (7 - msb)) & 127;
        LOG128[value] = 128 * msb + MANT_FINE[mant];
    }

    // The output dither: three constant thresholds per cell of the pattern.
    for (int cell = 0; cell < 16; cell++)
        for (int value = 0; value < 64; value++) {
            int bias = BAYER[cell >> 2][cell & 3] * 312 - 2340;
            DITHER[cell][value] = clip((value * 405 + bias + 4250) / 8500, 0, 3);
        }
    for (int pins = 0; pins < 64; pins++) {
        uint32_t red = ((pins >> 4) & 3) * 85, green = ((pins >> 2) & 3) * 85, blue = (pins & 3) * 85;
        CANVAS[pins] = 0xFF000000u | (blue << 16) | (green << 8) | red;
    }
}

static void polar_init(void)
{
    // The largest distance, across or down, at which each radius is found from a center on the screen.
    static int16_t farthest[1024];
    memset(farthest, 0, sizeof farthest);
    for (int tilt = 0; tilt < 2; tilt++)
        for (int dy = -POLAR_DY; dy <= POLAR_DY; dy++)
            for (int dx = 0; dx < POLAR_DX; dx++) {
                int radius, angle;
                cordic(dx, tilt ? 2 * dy : dy, &radius, &angle);
                radius &= 1023;                     // the chip keeps ten bits of it
                polar[tilt][dy + POLAR_DY][dx] = (uint32_t)radius | ((uint32_t)angle << 16);
                int reach = maximum(dx, magnitude(dy));
                if (!tilt && dx < W && magnitude(dy) < H && reach > farthest[radius])
                    farthest[radius] = reach;
            }
    box_reach[0] = 0;
    for (int radius = 0; radius < 1024; radius++)
        box_reach[radius + 1] = maximum(box_reach[radius], farthest[radius]);

    // One more than the largest radius whose log is below each value.
    static int16_t last_with[1536];
    memset(last_with, 0, sizeof last_with);
    for (int radius = 0; radius < 1024; radius++)
        last_with[LOG128[radius]] = radius + 1;
    radius_limit[0] = 0;
    for (int log = 0; log < 1535; log++)
        radius_limit[log + 1] = maximum(radius_limit[log], last_with[log]);
}

// ==================================================================================================
// Sky and stars
// ==================================================================================================

// sky(): a bilinear blend of the four surrounding entries of a 41 x 31 grid.  Green is half of red.
static void sky_init(void)
{
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            int cx = x >> 4, cy = y >> 4, fx = x & 15, fy = y & 15;
            int blend[2];
            for (int channel = 0; channel < 2; channel++) {
                int top    = SKY_ROM[cy][cx][channel] * (16 - fx)     + SKY_ROM[cy][cx + 1][channel] * fx;
                int bottom = SKY_ROM[cy + 1][cx][channel] * (16 - fx) + SKY_ROM[cy + 1][cx + 1][channel] * fx;
                blend[channel] = (top * (16 - fy) + bottom * fy) >> 7;
            }
            uint8_t *pixel = sky_color + (y * W + x) * 3;
            pixel[0] = blend[0];
            pixel[1] = blend[0] >> 1;
            pixel[2] = blend[1];
        }
    for (int cell = 0; cell < 64 * 64; cell++)
        star_hash[cell] = hash16(cell, 0x3A71);
}

// Add a light to a pixel of the picture, saturating at 63.
static inline void add_light(uint8_t *pixel, int red, int green, int blue)
{
    pixel[0] = minimum(pixel[0] + red, 63);
    pixel[1] = minimum(pixel[1] + green, 63);
    pixel[2] = minimum(pixel[2] + blue, 63);
}

// stars(): one lattice of 16-pixel cells drifting slowly left and down.  A hash of the cell
// decides whether it holds a faint star, a brighter one with a small halo, or a rare glinting one.
// A cell's star lights only pixels of its own cell, so the cells on the screen are gone through
// and, in each, the pixels its star can light.
static void stars_add(int frame)
{
    int drift_x = frame >> 4, drift_y = frame >> 5;
    int first_column = (drift_x & 1023) >> 4;                 // the lattice cell at the picture's left edge
    int first_row    = ((0 - drift_y) & 1023) >> 4;           // ... and at its top
    for (int row = 0; row < 31; row++)
        for (int column = 0; column < 41; column++) {
            int cell_x = (first_column + column) & 63, cell_y = (first_row + row) & 63;
            int h      = star_hash[(cell_x << 6) | cell_y];
            int kind   = h >> 8;
            if (kind >= 160)
                continue;                                     // an empty cell
            int faint = kind < 150, haloed = kind >= 150 && kind < 158, glinting = kind >= 158;
            // The brighter kinds stay four pixels inside their cell so their halo and arms fit in it.
            int star_x  = faint ? (h & 15) : 4 + (h & 7);
            int star_y  = faint ? ((h >> 4) & 15) : 4 + ((h >> 3) & 7);
            int twinkle = (((frame >> 3) + (h & 63)) >> 4) & 3;
            const uint8_t *tint = STAR_TINT[(h >> 6) & 3];
            // The pixels of the cell that this star can light.
            int reach      = faint ? 0 : haloed ? 1 : 15;
            int from_x     = maximum(star_x - reach, 0), to_x = minimum(star_x + reach, 15);
            int from_y     = maximum(star_y - reach, 0), to_y = minimum(star_y + reach, 15);
            for (int in_y = from_y; in_y <= to_y; in_y++) {
                int y = ((cell_y << 4) + in_y + drift_y) & 1023;
                if (y >= H)
                    continue;
                for (int in_x = from_x; in_x <= to_x; in_x++) {
                    int x = ((cell_x << 4) + in_x - drift_x) & 1023;
                    if (x >= W)
                        continue;
                    int dx = in_x - star_x, dy = in_y - star_y;
                    int ax = magnitude(dx), ay = magnitude(dy);
                    int center = dx == 0 && dy == 0;
                    int cross  = (dy == 0 && ax <= STAR_ARM[twinkle]) || (dx == 0 && ay <= STAR_ARM[twinkle] + 1);
                    int level  = (faint && center) ? STAR_DIM[twinkle]
                               : (haloed && center) ? STAR_BRIGHT[twinkle]
                               : (glinting && cross) ? 0 : OFF;
                    int halo   = (haloed && ax + ay == 1) || (glinting && !cross && ax + ay <= 4);
                    int red    = LEVELED[level][tint[0]] + (halo ? STAR_HALO[0] : 0);
                    int green  = LEVELED[level][tint[1]] + (halo ? STAR_HALO[1] : 0);
                    int blue   = LEVELED[level][tint[2]] + (halo ? STAR_HALO[2] : 0);
                    add_light(color + (y * W + x) * 3, red, green, blue);
                }
            }
        }
}

// ==================================================================================================
// The birds
// ==================================================================================================

// Where the scroll of a plane has got to: scroll() in the model.
static inline int scroll_x(int speed, int frame)
{
    return modulo((5 * speed * frame) >> 4, W);
}

static inline int scroll_y(int speed, int frame)
{
    return modulo((15 * speed * frame) >> 6, H);
}

// Sway offsets and animation phases of a bird: bird_motion() in the model.
typedef struct { int flap, spin, sway_x, sway_y; } Motion;

static Motion bird_motion(const Bird *bird, int frame, const Plane *plane)
{
    Motion motion;
    motion.flap   = (4 * frame + (((bird->beat - 1) * frame) >> 1) + bird->phase) & 255;
    motion.spin   = ((frame >> 1) + ((bird->turn * frame) >> 3) + bird->spin) & 255;
    motion.sway_x = triangle((frame >> 1) + bird->phase) >> plane->sway_x;
    motion.sway_y = (triangle(motion.flap - 37) >> plane->sway_flap)
                  + (triangle(frame - (frame >> 3) + bird->spin) >> plane->sway_y);
    return motion;
}

// Screen position of a bird's center this frame: bird_center() in the model.
static void bird_center(int index, int frame, int *x, int *y)
{
    const Bird *bird   = &BIRDS[index];
    const Plane *plane = &PLANES[bird->speed];
    Motion motion      = bird_motion(bird, frame, plane);
    *x = modulo(bird->x0 - scroll_x(bird->speed, frame) + motion.sway_x, W);
    *y = modulo(bird->y0 + scroll_y(bird->speed, frame) + motion.sway_y, H);
}

// A wing's color at a place in bird space, or 0 where there is no wing: mirrored about the
// bird's center line.  'pose' is which of five pictures of the whole wing (far and middle
// planes); 'angle' is how far the near plane's one flat picture is turned about the shoulder.
static inline const uint8_t *wing_paint(const Plane *plane, int u, int v, int pose, int angle)
{
    if (plane->wing_turns) {
        // One flat picture, turned about the shoulder: rotate the pixel back into the picture.
        int from_shoulder_x = magnitude(u) - SHOULDER_X, from_shoulder_y = v - SHOULDER_Y;
        int along = (WING_COS[angle] * from_shoulder_x + WING_SIN[angle] * from_shoulder_y) >> 5;
        int down  = (WING_COS[angle] * from_shoulder_y - WING_SIN[angle] * from_shoulder_x) >> 5;
        int tx = along - FLAT_X0, ty = down - FLAT_Y0;
        if (tx >= 0 && tx < 80 && ty >= 0 && ty < 50 && WING_FLAT[ty][tx])
            return WING_FLAT_PALETTE[WING_FLAT[ty][tx]];
        return 0;
    }
    // Five pictures of the whole wing, played forward and back.
    int tx = (magnitude(u) - WING_X0) >> plane->wing_shift, ty = (v - WING_Y0) >> plane->wing_shift;
    if (plane->wing_shift == 2) {
        if (tx >= 0 && tx < 20 && ty >= 0 && ty < 26 && WINGS_FAR[pose][ty][tx])
            return WING_PALETTE[WINGS_FAR[pose][ty][tx]];
    } else {
        if (tx >= 0 && tx < 40 && ty >= 0 && ty < 52 && WINGS[pose][ty][tx])
            return WING_PALETTE[WINGS[pose][ty][tx]];
    }
    return 0;
}

// One depth plane laid over the picture so far: bird_plane() and composite() in the model.
// No two boxes of a plane overlap (the model's separate_boxes sees to it, and gen_tables.py's
// numbers are after that), so each bird's box is gone through on its own.
static void plane_add(int speed, int frame)
{
    const Plane *plane = &PLANES[speed];
    int shift_x = scroll_x(speed, frame), shift_y = scroll_y(speed, frame);
    int scale   = 1 << plane->inverse_shift;
    int reach   = plane->edge_reach;

    for (int index = 0; index < BIRD_COUNT; index++) {
        const Bird *bird = &BIRDS[index];
        if (bird->speed != speed)
            continue;
        Motion motion = bird_motion(bird, frame, plane);
        // The body rocks a few degrees with the spin: a small-angle rotation done as two shears.
        int tilt = TILT[((motion.spin + 16) >> 4) & 15];
        // The wings: which picture (far and middle planes), or which angle (the near plane).
        int pose  = FORWARD_AND_BACK[((motion.flap + 16) >> 5) & 7];
        int angle = ((motion.flap + 8) >> 4) & 15;
        // The pyramid: two faces bounded by four edges whose slopes come from the spin table.
        const int8_t *crystal = CRYSTAL[motion.spin >> 3];
        int lx = crystal[0], ly = crystal[1], mx = crystal[2], my = crystal[3];
        int s_tl = crystal[6], s_tf = crystal[7], s_tr = crystal[8], s_bl = crystal[9], s_br = crystal[10];
        int wide = crystal[11];
        // The sparkle on the tip flares now and then.
        int tip_arm = 2 + (pulse(3 * frame + bird->phase, 64, 24) >> 2);

        for (int ddy = -bird->top; ddy <= bird->bottom; ddy++) {
            int y        = modulo(bird->y0 + ddy + shift_y, H);
            int dy       = ddy - motion.sway_y;
            int fine_v   = (dy * bird->inverse * scale) >> 3;        // divided by the bird's size, three fraction bits
            int sheared  = (tilt * fine_v) >> 4;
            uint8_t *row = color + y * W * 3;
            int x        = modulo(bird->x0 - bird->left - shift_x, W);
            for (int ddx = -bird->left; ddx <= bird->right; ddx++, x = (x + 1 == W) ? 0 : x + 1) {
                int dx     = ddx - motion.sway_x;
                int fine_u = (dx * bird->inverse * scale) >> 3;
                int u      = (fine_u + sheared + 4) >> 3;                       // bird space, about +-120
                int v      = (fine_v - ((tilt * fine_u) >> 4) + 4) >> 3;

                // The wings.
                const uint8_t *paint = wing_paint(plane, u, v, pose, angle);

                // The pyramid, with dark ink two pixels around it.
                int below_tip = v - TIP_Y;
                int rows_down = clip(below_tip, 0, 127);
                int x_tl = (s_tl * rows_down) >> 6, x_tf = (s_tf * rows_down) >> 6, x_tr = (s_tr * rows_down) >> 6;
                int left_of_front = u < mx;
                int along_bottom  = clip(left_of_front ? u - lx : u - mx, 0, 127);
                int y_bottom      = (left_of_front ? ly : my) + (((left_of_front ? s_bl : s_br) * along_bottom) >> 6);
                if (below_tip >= -2 && u >= x_tl - 2 && u <= x_tr + 2 && v <= y_bottom + 2) {
                    paint = INK;
                    if (below_tip >= 0 && u >= x_tl && u <= x_tr && v <= y_bottom) {
                        int on_left_side = u < x_tf;
                        int rim          = v > y_bottom - 4;                    // bright lower rim
                        if (magnitude(u - x_tl) <= reach || magnitude(u - x_tf) <= reach
                         || magnitude(u - x_tr) <= reach || magnitude(v - y_bottom) <= reach) {
                            // Bright edge lines over the faces.
                            paint = on_left_side ? EDGE_CYAN : EDGE_PINK;
                        } else if (on_left_side) {
                            int from_left = clip(u - lx, 0, 127);
                            paint = LEFT_GRADIENT[minimum(wide == 1 ? (from_left * 3) >> 4 : from_left >> 2, 7)];
                            if (rim)
                                paint = LEFT_RIM;
                            if (u - x_tl <= 4 && v < -12)
                                paint = LEFT_EDGE;
                            // Light inside: the white ray in from the left.
                            int ray_y = -2 + ((clip(-u, 0, 127) * 5) >> 4);
                            if (u <= 0 && magnitude(v - ray_y) <= 1)
                                paint = (v == ray_y) ? WHITE : RAY_INSIDE;
                        } else {
                            paint = RIGHT_GRADIENT[clip((u - mx + v + 14) >> 3, 0, 7)];
                            if (rim)
                                paint = RIGHT_RIM;
                            if (x_tr - u <= 4 && v < -6)
                                paint = RIGHT_EDGE;
                            // ... and the spectrum out to the right.
                            int rise = (v + 2) * 16, band = -1;
                            for (int slope = -3; slope < 6; slope++)
                                band += rise >= slope * u;
                            if (u > 0 && band >= 0 && band <= 7)
                                paint = SPECTRUM[band];
                        }
                    }
                }

                // Lay it over the picture so far; the far plane is three-quarters opaque.
                uint8_t *pixel = row + x * 3;
                if (paint) {
                    if (speed == 1) {
                        pixel[0] = (pixel[0] >> 2) + paint[0] - (paint[0] >> 2);
                        pixel[1] = (pixel[1] >> 2) + paint[1] - (paint[1] >> 2);
                        pixel[2] = (pixel[2] >> 2) + paint[2] - (paint[2] >> 2);
                    } else {
                        pixel[0] = paint[0];
                        pixel[1] = paint[1];
                        pixel[2] = paint[2];
                    }
                }
                // Two glints, additive and white: on the tip, and where the ray meets the spectrum.
                if (plus(u, v - TIP_Y, tip_arm) || plus(u, v + 2, 2))
                    pixel[0] = pixel[1] = pixel[2] = 63;
            }
        }
    }
}

// ==================================================================================================
// The sequencer
// ==================================================================================================

// The state machine's registers: Sequencer.s in the model.
enum { CHOOSE_A, CHOOSE_B, CHOOSE_C, SEARCH, RUN };

typedef struct {
    int lfsr, phase, first, burst_pending, age, period, candidate, target;
    int seed, burst, angle, bend_sign, bend, speed, ray_length, spread, reach;
    int head, travel, center_x, center_y;
    int star_gap, star_a_age, star_a_path, star_b_age, star_b_path, star_turn, star_half;
} Sequencer;

// What the picture is given for a frame: sequencer_outputs() in the model.
typedef struct {
    int center_x, center_y, seed, frame, age;
    int ray_angle, ray_head, ray_length, ray_level;
    int fan_angle, fan_mirror, fan_half, fan_inverse, fan_log_length, fan_level;
    int glow0_log, glow0_level, glow1_log, glow1_level, white_glow_log, white_glow_level;
    int flare_a, flare_tall, flare_b, flare_level;
    int spark_on, spark_travel;
    int burst_level, burst_white_level, burst_glow_level;
    int spoke_turn, spoke_log_grow;
    int flare2_a, flare2_tall, flare2_b;
    int ring_log, particles_on;
    int star_a_age, star_a_path, star_b_age, star_b_path, star_half_step;
} Setup;

static Sequencer sequencer;
static Setup     setup;
static int       frame_number;              // the chip's frame counter, 0..32767

static void sequencer_reset(void)
{
    memset(&sequencer, 0, sizeof sequencer);
    sequencer.lfsr       = LFSR_RESET;
    sequencer.phase      = CHOOSE_A;
    sequencer.first      = 1;
    sequencer.age        = 255;
    sequencer.bend       = 192;
    sequencer.star_a_age = STAR_IDLE;
    sequencer.star_b_age = STAR_IDLE;
}

// Sixteen steps of a 16-bit shift register (taps 16, 14, 13, 11): sixteen fresh bits a frame.
static int lfsr_frame(int value)
{
    for (int step = 0; step < 16; step++) {
        int bit = (value ^ (value >> 2) ^ (value >> 3) ^ (value >> 5)) & 1;
        value = (value >> 1) | (bit << 15);
    }
    return value;
}

// How far the sparks' common distance scale advances in the frame at 'age': fast, then slowing.
static inline int spark_step(int age)
{
    return maximum(1, 8 - (age >> 4) - (age >> 5));
}

// The prism the sequencer is following.
static inline int watched(const Sequencer *s)
{
    return s->phase == SEARCH ? s->candidate : s->target;
}

static void sequencer_outputs(const Sequencer *s, int frame, Setup *o)
{
    int age   = s->age;
    int hit   = age >= 0, table = clip(age, 0, 127);
    int burst = hit && s->burst == 1;
    int out   = (s->angle << 4) + (s->bend_sign ? -s->bend : s->bend);
    int step  = minimum(table >> 2, 3);
    int burst_level = burst ? T_BURST_LEVEL[table] : OFF;

    o->center_x          = s->center_x;
    o->center_y          = s->center_y;
    o->seed              = s->seed;
    o->frame             = frame;
    o->age               = clip(age, 0, 255);
    o->ray_angle         = ((s->angle << 4) + 2048) & 4095;
    o->ray_head          = hit ? 0 : s->head;
    o->ray_length        = hit ? 320 : 160 + 32 * s->ray_length;
    o->ray_level         = hit ? T_RAY_LEVEL[table] : 0;
    o->fan_angle         = out & 4095;
    o->fan_mirror        = ((out >> 11) ^ (out >> 10)) & 1;
    o->fan_half          = FAN_HALF[s->spread][step];
    o->fan_inverse       = FAN_INVERSE[s->spread][step];
    o->fan_log_length    = minimum(T_FAN_LOG[table], FAN_REACH[s->reach]);
    o->fan_level         = hit ? T_FAN_LEVEL[table] : OFF;
    o->glow0_log         = GLOW0_LOG;
    o->glow0_level       = hit ? T_GLOW0_LEVEL[table] : OFF;
    o->glow1_log         = GLOW1_LOG;
    o->glow1_level       = hit ? T_GLOW1_LEVEL[table] : OFF;
    o->white_glow_log    = WHITE_GLOW_LOG[s->target];
    o->white_glow_level  = hit ? T_WHITE_LEVEL[table] : OFF;
    o->flare_a           = hit ? T_FLARE_A[table] : 0;
    o->flare_tall        = hit ? T_FLARE_TALL[table] : 0;
    o->flare_b           = hit ? T_FLARE_B[table] : 0;
    o->flare_level       = hit ? T_FLARE_LEVEL[table] : OFF;
    o->spark_on          = hit;
    o->spark_travel      = s->travel;
    o->burst_level       = burst_level;
    o->burst_white_level = minimum(burst_level + 1, OFF);
    o->burst_glow_level  = minimum(burst_level + 1, OFF);
    o->spoke_turn        = (((table * 21) >> 3) + s->seed) & 4095;
    o->spoke_log_grow    = T_SPOKE_GROW[table];
    o->flare2_a          = burst ? T_FLARE2_A[table] : 0;
    o->flare2_tall       = burst ? T_FLARE2_TALL[table] : 0;
    o->flare2_b          = burst ? T_FLARE2_B[table] : 0;
    o->ring_log          = burst ? T_RING_LOG[table] : 2047;
    o->particles_on      = burst;
    o->star_a_age        = s->star_a_age;
    o->star_a_path       = s->star_a_path;
    o->star_b_age        = s->star_b_age;
    o->star_b_path       = s->star_b_path;
    o->star_half_step    = s->star_half & s->star_turn;
}

// One shooting star's slot at the end of a frame.
static void star_slot_step(int *age, int *path, int flying, int takes, int moves, int new_path)
{
    if (takes) {
        *age  = 0;
        *path = new_path;
    } else if (flying && moves) {
        int last = ((*path >> 8) & 1) ? 25 : 34;            // a fast one has left the screen sooner
        *age = (*age == last) ? STAR_IDLE : *age + 1;
    }
}

// What a player's script gives the sequencer for one step: the number that takes the place of
// its random one, a center for the light if the row's flag 0 is set, and half-speed flight
// for the shooting stars (flag 3).
typedef struct { int number, center_on, center_x, center_y, half; } Direction;

// Advance from the frame just shown ('frame', 0..2047) to the next: Sequencer.tick() in the
// model.  'request': the starburst button was down during that frame.  'script': a player
// program directs the show (0: the sequencer throws its own dice).
static void sequencer_tick(Sequencer *s, int frame, int request, const Direction *script)
{
    // Where the watched prism was in the frame just shown: the light is centered there,
    // unless the script says where.
    int seen_x, seen_y;
    bird_center(watched(s), frame, &seen_x, &seen_y);
    s->center_x = (script && script->center_on) ? script->center_x : seen_x;
    s->center_y = (script && script->center_on) ? script->center_y : seen_y;
    int pending = s->burst_pending | request;
    s->burst_pending = pending;
    int r = s->lfsr = script ? script->number : lfsr_frame(s->lfsr);
    int age_now = s->age;
    s->age = minimum(age_now + 1, 255);
    if (age_now < 0)
        s->head -= 16 + s->speed;
    else
        s->travel = minimum(s->travel + spark_step(minimum(age_now, 127)), 2047);

    if (s->phase == CHOOSE_A) {
        s->seed          = r;
        s->burst         = ((r & 7) == 0 && !s->first) || pending;
        s->burst_pending = request;
        s->phase         = CHOOSE_B;
    } else if (s->phase == CHOOSE_B) {
        s->angle     = r & 255;
        s->bend_sign = (r >> 8) & 1;
        s->bend      = 192 + ((r >> 9) & 63) * 5;           // 0.29 .. 0.78 rad between ray and spray
        s->phase     = CHOOSE_C;
    } else if (s->phase == CHOOSE_C) {
        s->speed      = r & 7;
        s->ray_length = (r >> 3) & 3;
        s->reach      = (r >> 8) & 3;
        int spread    = (r >> 5) & 7;
        s->spread     = spread >= 6 ? spread - 4 : spread;
        int six       = (r >> 10) & 63;
        s->period     = 104 + six - (six >> 2) + (s->burst ? 32 : 0);
        int candidate = ((r >> 10) ^ r) & 31;
        s->candidate  = candidate >= 18 ? candidate - 14 : candidate;
        s->phase      = SEARCH;
    } else if (s->phase == SEARCH) {
        // A prism is acceptable if its center is at least 64 pixels inside every edge.
        if (seen_x >= 64 && seen_x < 576 && seen_y >= 64 && seen_y < 416) {
            s->target = s->candidate;
            s->age    = -APPROACH;
            s->travel = 0;
            s->first  = 0;
            s->head   = APPROACH * (16 + s->speed);
            s->phase  = RUN;
        } else {
            s->candidate = s->candidate == 17 ? 0 : s->candidate + 1;
        }
    } else if (age_now == s->period) {
        // The event's turn is over.  Its age jumps to "long ago" so that nothing of it is
        // still drawn while the next event's choices replace its own.
        s->phase = CHOOSE_A;
        s->age   = 255;
    }

    // Shooting stars: two can fly at once.  On about one frame in 64 a new one is proposed,
    // and takes a free slot if there is one (eight frames must pass between launches).
    int a_flying = s->star_a_age != STAR_IDLE, b_flying = s->star_b_age != STAR_IDLE;
    int path = r & 511;
    if ((a_flying && path == s->star_a_path) || (b_flying && path == s->star_b_path))
        path ^= 0x080;                                      // never two on the same line: send it the other way
    int launch = s->star_gap == 0 && (r >> 10) == 0 && !(a_flying && b_flying);
    // Half-speed flight: a star ages only on every other frame, and in the frames between is
    // drawn half a step further on.  'star_turn' flips every frame.
    int half   = script && script->half;
    int moves  = !half || s->star_turn;
    s->star_gap = launch ? 8 : maximum(s->star_gap - 1, 0);
    star_slot_step(&s->star_a_age, &s->star_a_path, a_flying, launch && !a_flying, moves, path);
    star_slot_step(&s->star_b_age, &s->star_b_path, b_flying, launch && a_flying, moves, path);
    s->star_half  = half;
    s->star_turn ^= 1;
}

// ==================================================================================================
// The light of an event
// ==================================================================================================

// Log of the distance from a radial axis, given the angle offset from it.
static inline int log_across_axis(int log_r, int from_axis)
{
    return from_axis == 0 ? -64 : log_r + LOG32[magnitude(from_axis)] - LOG_UNITS_PER_PIXEL;
}

static inline int glow_level(int log_r, int log_radius, int level)
{
    int d = log_radius - log_r;
    return d <= 0 ? OFF : minimum(GLOW_LEVEL[clip(d >> 2, 0, 47)] + level, OFF);
}

// What the hash of an angle bin decides, worked out once a frame for every bin.
typedef struct { int16_t tail, end; uint8_t allowed; }                                   FanBin;
typedef struct { int16_t travel, inner; uint8_t alive, fade; }                           SparkBin;
typedef struct { int16_t length; uint8_t half, alpha, white; }                           SpokeBin;
typedef struct { int16_t base, tail, log_width; uint8_t alive, fade, tint; }             ParticleBin;

static FanBin      fan_bins[64];
static SparkBin    spark_bins[128];
static SpokeBin    spoke_bins[SPOKE_SETS][64];
static ParticleBin particle_bins[PARTICLE_SETS][256];

// All light centered on the struck prism: impact_pixels() in the model, added to the picture.
// With 'tilt' (a player's script asks for it) the polar converter is given twice the vertical
// distance, so everything that goes by radius and angle is half as tall as it is wide; the
// flares, which go by dx and dy themselves, are not.
static void impact_add(const Setup *s, int tilt)
{
    // ---- which parts can light anything in this frame, and how far from the center
    int ray_on         = s->ray_level < 12;
    int fan_on         = s->fan_level < 12;
    int glow0_on       = s->glow0_level < 12;
    int glow1_on       = s->glow1_level < 12;
    int burst_glow_on  = s->burst_glow_level < 12;
    int white_glow_on  = s->white_glow_level < 12;
    int burst_white_on = s->burst_white_level < 12;
    int flare1_on      = s->flare_level < 12 && (s->flare_a > 0 || s->flare_tall > 0 || s->flare_b > 0);
    int flare2_on      = s->burst_level < 12 && (s->flare2_a > 0 || s->flare2_tall > 0 || s->flare2_b > 0);
    int sparks_on      = s->spark_on;
    int spokes_on      = s->burst_level < 12;
    int ring_level     = minimum(s->burst_level + 3, OFF);
    int rings_on       = ring_level < 12;
    int particles_on   = s->particles_on;
    if (!(ray_on || fan_on || glow0_on || glow1_on || burst_glow_on || white_glow_on || burst_white_on
       || flare1_on || flare2_on || sparks_on || spokes_on || rings_on || particles_on))
        return;

    // The radius below which each part stays (one more than the last radius it can light).
    int radius = 0;
    if (ray_on)
        radius = maximum(radius, s->ray_head + s->ray_length);
    if (fan_on)
        radius = maximum(radius, radius_limit[clip(4 * s->fan_log_length, 0, 1535)]);
    if (glow0_on)
        radius = maximum(radius, radius_limit[clip(4 * s->glow0_log, 0, 1535)]);
    if (glow1_on)
        radius = maximum(radius, radius_limit[clip(4 * s->glow1_log, 0, 1535)]);
    if (burst_glow_on)
        radius = maximum(radius, radius_limit[clip(4 * BURST_GLOW_LOG, 0, 1535)]);
    if (white_glow_on)
        radius = maximum(radius, radius_limit[clip(4 * s->white_glow_log, 0, 1535)]);
    if (burst_white_on)
        radius = maximum(radius, radius_limit[clip(4 * BURST_WHITE_LOG, 0, 1535)]);
    if (sparks_on)
        radius = maximum(radius, (s->spark_travel >> 2) + (s->spark_travel >> 3) + 1);
    if (spokes_on)
        radius = maximum(radius, radius_limit[clip(4 * s->spoke_log_grow, 0, 1535)]);
    if (rings_on)
        radius = maximum(radius, radius_limit[clip(s->ring_log + 64, 0, 1535)]);
    if (particles_on)
        radius = 1024;                                      // a particle can be anywhere
    int reach_x = box_reach[clip(radius, 0, 1024)], reach_y = reach_x;
    // The flares go by dx and dy themselves.
    if (flare1_on) {
        int size = maximum(maximum(s->flare_a, s->flare_tall), s->flare_b);
        reach_x = maximum(reach_x, size);
        reach_y = maximum(reach_y, size);
    }
    if (flare2_on) {
        int size = maximum(maximum(s->flare2_a, s->flare2_tall), s->flare2_b);
        reach_x = maximum(reach_x, size);
        reach_y = maximum(reach_y, size);
    }
    int from_x = maximum(s->center_x - reach_x, 0), to_x = minimum(s->center_x + reach_x, W - 1);
    int from_y = maximum(s->center_y - reach_y, 0), to_y = minimum(s->center_y + reach_y, H - 1);
    // box_reach is for a center on the screen and no tilt.  Otherwise: every pixel.
    if (tilt || s->center_x >= W || s->center_y >= H) {
        from_x = 0;
        to_x   = W - 1;
        from_y = 0;
        to_y   = H - 1;
    }

    // ---- what the hashes decide, for every bin
    int seed = s->seed, age = s->age;
    if (fan_on)
        for (int position = 0; position < 64; position++) {
            int h     = hash16(position, seed);
            int blink = ((h >> 13) & 1) && ((s->frame >> 2) & 1);
            fan_bins[position].tail    = (h & 31) * 3;
            fan_bins[position].end     = (h & 31) * 3 + 12 + ((h >> 5) & 63);
            fan_bins[position].allowed = ((h >> 11) & 3) != 0 && !blink;
        }
    if (sparks_on) {
        int alive_count = 0;
        for (int bin = 0; bin < 128; bin++) {
            int h      = hash16(bin, seed ^ 0x0051);
            int life   = h & 3;                                                 // 32, 43, 64 or 85 frames
            int frac   = life == 0 ? age * 4 : life == 1 ? age * 3 : life == 2 ? age * 2 : age + (age >> 1);
            int speed  = (h >> 6) & 3;
            int reach  = s->spark_travel;
            int travel = speed == 0 ? reach >> 3 : speed == 1 ? (reach >> 3) + (reach >> 4)
                       : speed == 2 ? reach >> 2 : (reach >> 2) + (reach >> 3);
            spark_bins[bin].alive  = frac < 128 && ((h >> 9) & 1) == 1;
            spark_bins[bin].travel = travel;
            spark_bins[bin].inner  = travel - 4 - speed;
            spark_bins[bin].fade   = (frac >> 4) & 7;
            alive_count += spark_bins[bin].alive;
        }
        sparks_on = alive_count > 0;
    }
    if (spokes_on)
        for (int which = 0; which < SPOKE_SETS; which++)
            for (int bin = 0; bin < 64; bin++) {
                int h = hash16(bin, seed ^ (0x1234 + 77 * which));
                spoke_bins[which][bin].length = s->spoke_log_grow + (((h >> 3) & 31) * 2) - 62;   // length factor 0.26..1.0
                spoke_bins[which][bin].half   = SPOKE_HALF[h & 7];
                spoke_bins[which][bin].alpha  = SPOKE_ALPHA_LEVEL[(h >> 8) & 7];
                spoke_bins[which][bin].white  = ((h >> 11) & 3) == 0;
            }
    if (particles_on)
        for (int which = 0; which < PARTICLE_SETS; which++)
            for (int bin = 0; bin < 256; bin++) {
                int h     = hash16(bin, seed ^ (0x0777 + 911 * which));
                int h2    = ((h << 5) | (h >> 11)) & 0xFFFF;                    // the same bits in another order
                int since = age - PARTICLE_DELAY[h & 15];                       // starts 0..28 frames late
                int life  = (h >> 4) & 3;                                       // 64, 43, 85 or 102 frames
                int frac  = life == 0 ? since : life == 1 ? since + (since >> 1)
                          : life == 2 ? since - (since >> 2) : (since >> 1) + (since >> 3);
                int f     = frac & 63;
                ParticleBin *particle = &particle_bins[which][bin];
                particle->alive     = since > 0 && frac < 64;
                particle->base      = 107 + ((h >> 7) & 127) + ODDS[f];         // base 10..138 px, times frac/(1-frac)
                particle->tail      = 3 + (h2 & 15) + (f >= 32 ? (h2 >> 1) & 7 : 0);
                particle->log_width = PARTICLE_WIDTH[(h2 >> 4) & 7] + (f >> 1) + 8;
                particle->fade      = PARTICLE_FADE[minimum(f, 63 - f)];
                particle->tint      = (bin + (h2 >> 8)) & 7;
            }

    // ---- the pixels
    int ray_length = s->ray_length;
    int quarter_1  = ray_length >> 2, quarter_2 = ray_length >> 1, quarter_3 = (ray_length >> 1) + (ray_length >> 2);
    int flares_on  = flare1_on || flare2_on;
    int glows_on   = glow0_on || glow1_on || burst_glow_on || white_glow_on || burst_white_on;

    for (int y = from_y; y <= to_y; y++) {
        int dy = y - s->center_y;
        uint8_t *pixel = color + (y * W + from_x) * 3;
        for (int x = from_x; x <= to_x; x++, pixel += 3) {
            int dx = x - s->center_x;
            int r, theta;
            polar_of(tilt, dx, dy, &r, &theta);
            int log_fine = LOG128[r], log_r = log_fine >> 2;
            int red = 0, green = 0, blue = 0;
            int white = OFF;                                // all white light: the brightest source wins

            // The incoming ray: before the hit a tapered streak running in, afterwards a fading line.
            if (ray_on) {
                int off   = angle_diff(theta, s->ray_angle);
                int along = r - s->ray_head;
                if (along >= 0 && along < ray_length && magnitude(off) < 1024) {
                    int log_perp = r == 0 ? -64 : log_across_axis(log_r, off);
                    if (log_perp < 80) {
                        int taper = RAY_TAPER[(along >= quarter_1) + (along >= quarter_2) + (along >= quarter_3)];
                        int mid   = log_perp < 26 - taper;
                        if (log_perp < -8 - taper)
                            white = minimum(white, s->ray_level);
                        int level = mid ? minimum(s->ray_level + 1, OFF)
                                        : minimum(RAY_HALO_LEVEL[clip((84 - log_perp) >> 3, 0, 5)] + s->ray_level, OFF);
                        const uint8_t *tint = mid ? RAY_MID : RAY_HALO;
                        red   += LEVELED[level][tint[0]];
                        green += LEVELED[level][tint[1]];
                        blue  += LEVELED[level][tint[2]];
                    }
                }
            }

            // The spray: eight spectral bands in a wedge, with brighter hashed streaks along it.
            if (fan_on && log_r < s->fan_log_length) {
                int phi = angle_diff(theta, s->fan_angle);
                if (s->fan_mirror)
                    phi = -phi;
                if (magnitude(phi) < s->fan_half) {
                    int position  = ((((phi + s->fan_half) & 511) * s->fan_inverse) >> 9) & 63;     // 0..63 across the wedge
                    int back      = s->fan_log_length - log_r;
                    const FanBin *streak = &fan_bins[position];
                    int streak_on = streak->allowed && back >= streak->tail && back < streak->end;
                    int level     = minimum(FAN_LEVEL[clip(back >> 1, 0, 31)] + s->fan_level + (streak_on ? 0 : 1), OFF);
                    const uint8_t *tint = SPECTRUM[position >> 3];
                    red   += LEVELED[level][tint[0]];
                    green += LEVELED[level][tint[1]];
                    blue  += LEVELED[level][tint[2]];
                }
            }

            // Glows.
            if (glows_on) {
                if (glow0_on) {
                    int level = glow_level(log_r, s->glow0_log, s->glow0_level);
                    red   += LEVELED[level][IMPACT_GLOW_TINTS[0][0]];
                    green += LEVELED[level][IMPACT_GLOW_TINTS[0][1]];
                    blue  += LEVELED[level][IMPACT_GLOW_TINTS[0][2]];
                }
                if (glow1_on) {
                    int level = glow_level(log_r, s->glow1_log, s->glow1_level);
                    red   += LEVELED[level][IMPACT_GLOW_TINTS[1][0]];
                    green += LEVELED[level][IMPACT_GLOW_TINTS[1][1]];
                    blue  += LEVELED[level][IMPACT_GLOW_TINTS[1][2]];
                }
                if (burst_glow_on) {
                    // One glow: pale blue in its inner half, pink outside.
                    int level = glow_level(log_r, BURST_GLOW_LOG, s->burst_glow_level);
                    const uint8_t *tint = (BURST_GLOW_LOG - log_r > 32) ? BURST_GLOW_INNER : BURST_GLOW_OUTER;
                    red   += LEVELED[level][tint[0]];
                    green += LEVELED[level][tint[1]];
                    blue  += LEVELED[level][tint[2]];
                }
                if (white_glow_on)
                    white = minimum(white, glow_level(log_r, s->white_glow_log, s->white_glow_level));
                if (burst_white_on)
                    white = minimum(white, glow_level(log_r, BURST_WHITE_LOG, s->burst_white_level));
            }

            // The four-point flares.
            if (flares_on) {
                int ax = magnitude(dx), ay = magnitude(dy);
                int px = magnitude(dx + dy), py = magnitude(dx - dy);
                int wide = ax + ay * 7, tall = ay + ax * 9;
                int slash = px + py * 7, backslash = py + px * 7;
                if (flare1_on && (wide < s->flare_a || tall < s->flare_tall || slash < s->flare_b || backslash < s->flare_b))
                    white = minimum(white, s->flare_level);
                if (flare2_on && (wide < s->flare2_a || tall < s->flare2_tall || slash < s->flare2_b || backslash < s->flare2_b))
                    white = minimum(white, s->burst_level);
            }

            // Sparks: one hashed spark per angle bin, flying outward and slowing.
            if (sparks_on) {
                int bin = theta >> 5;                                           // 128 bins
                const SparkBin *spark = &spark_bins[bin];
                if (spark->alive && r <= spark->travel && r > spark->inner) {
                    int log_across = log_across_axis(log_r, (theta & 31) - 16);
                    if (log_across < 24) {
                        const uint8_t *tint = SPECTRUM[bin & 7];
                        red   += LEVELED[spark->fade][tint[0]];
                        green += LEVELED[spark->fade][tint[1]];
                        blue  += LEVELED[spark->fade][tint[2]];
                        if (r > spark->travel - 2 && log_across < 0)
                            white = minimum(white, spark->fade);
                    }
                }
            }

            // The starburst: sets of 64 spokes (interleaved when there are two), turning slowly.
            if (spokes_on) {
                int turned = (theta - s->spoke_turn) & 4095;
                for (int which = 0; which < SPOKE_SETS; which++) {
                    int t    = (turned + which * 32) & 4095;
                    int bin  = t >> 6;
                    const SpokeBin *spoke = &spoke_bins[which][bin];
                    int off  = magnitude((t & 63) - 32);                        // angle units from the spoke's axis
                    int back = spoke->length - log_r;
                    if (off < spoke->half && back > 0) {
                        int fall  = SPOKE_FALL_LEVEL[clip(back >> 1, 0, 15)];   // fades toward the tip
                        int level = minimum(fall + spoke->alpha + s->burst_level, OFF);
                        const uint8_t *tint = SPECTRUM[(bin >> 1) & 7];
                        red   += LEVELED[level][tint[0]];
                        green += LEVELED[level][tint[1]];
                        blue  += LEVELED[level][tint[2]];
                        if (off < 2 && spoke->white)
                            white = minimum(white, minimum(fall + s->burst_level, OFF));
                    }
                }
            }

            // Eight expanding rings, spaced by a fixed ratio of radius: in logs, eight units apart.
            if (rings_on) {
                int beyond = log_fine - s->ring_log;                            // 1/128 octave past the innermost ring
                if (beyond >= 0 && beyond < 64 && (beyond & 7) < 2) {
                    const uint8_t *tint = SPECTRUM[(beyond >> 3) & 7];
                    red   += LEVELED[ring_level][tint[0]];
                    green += LEVELED[ring_level][tint[1]];
                    blue  += LEVELED[ring_level][tint[2]];
                }
            }

            // Particles: one per angle bin and set; perspective motion done in the log domain.
            if (particles_on) {
                for (int which = 0; which < PARTICLE_SETS; which++) {
                    int t   = (theta + which * 8 + (seed >> 3)) & 4095;
                    int bin = t >> 4;                                           // 256 bins
                    const ParticleBin *particle = &particle_bins[which][bin];
                    if (!particle->alive)
                        continue;
                    int back = particle->base - log_r;
                    if (back >= 0 && back < particle->tail) {
                        int log_across = log_across_axis(log_r, (t & 15) - 8);
                        if (log_across < particle->log_width) {
                            const uint8_t *tint = SPECTRUM[particle->tint];
                            red   += LEVELED[particle->fade][tint[0]];
                            green += LEVELED[particle->fade][tint[1]];
                            blue  += LEVELED[particle->fade][tint[2]];
                            if (back < (particle->tail >> 1) && log_across < particle->log_width - 48)
                                white = minimum(white, particle->fade);
                        }
                    }
                }
            }

            int white_light = LEVELED[white][63];
            red   += white_light;
            green += white_light;
            blue  += white_light;
            if (red | green | blue)
                add_light(pixel, red, green, blue);
        }
    }
}

// ==================================================================================================
// Shooting stars
// ==================================================================================================

// One shooting star's light: star_pixels() in the model, added to the picture.  Only the
// stretch of its path where it is: 191 pixels behind the head to 13 ahead, 14 to either side.
static void shooting_star_add(int age, int path, int half_step)
{
    if (age == STAR_IDLE)
        return;
    int fast = (path >> 8) & 1, leftward = (path >> 7) & 1, upward = (path >> 6) & 1;
    int slope = 1 + (path & 3);
    int entry = (36 + 8 * ((path >> 2) & 15)) * 8;
    int head  = (age + 1) * (fast ? 32 : 24) + (half_step ? (fast ? 16 : 12) : 0);
    int from_forward = maximum(head - (STAR_LENGTH - 1), 0), to_forward = minimum(head + 13, W - 1);

    for (int forward = from_forward; forward <= to_forward; forward++) {
        int x      = leftward ? 639 - forward : forward;
        int line   = entry + forward * slope;                       // the path's height here, in eighths of a pixel
        int along  = forward - head;                                // positive ahead of the head
        int behind = -along;
        int quarter = (behind >= STAR_LENGTH / 4) + (behind >= STAR_LENGTH / 2) + (behind >= 3 * STAR_LENGTH / 4);
        int tail   = behind >= 0 && behind < STAR_LENGTH;
        // The rows within 14 pixels of the path (across below 56 quarter pixels).
        int from_downward = maximum((line - 111 + 7) >> 3, 0), to_downward = minimum((line + 111) >> 3, H - 1);
        for (int downward = from_downward; downward <= to_downward; downward++) {
            int y      = upward ? 479 - downward : downward;
            int across = magnitude(line - downward * 8) >> 1;       // quarter pixels to either side of the path
            int core   = tail && across <= STREAK_CORE[quarter];
            int mid    = tail && across <= STREAK_MID[quarter];
            int glow   = behind > -8 && behind < 90 && across < 24;
            // The head: a small diamond of glow and a four-point glint lying along the path.
            int nearness = clip(14 - magnitude(along) - (across >> 2), 0, 15);
            int glint    = (magnitude(along) <= 4 && across < 4) || (along == 0 && across < 24);
            int white    = (core || glint) ? 63 : 0;
            int level    = mid ? 2 : glow ? STREAK_GLOW_LEVEL[clip(across >> 2, 0, 7)] : OFF;
            const uint8_t *tint = mid ? STREAK_MID_TINT : STREAK_GLOW_TINT;
            int head_level = STREAK_HEAD_LEVEL[nearness];
            int red   = white + LEVELED[level][tint[0]] + LEVELED[head_level][STREAK_HEAD_TINT[0]];
            int green = white + LEVELED[level][tint[1]] + LEVELED[head_level][STREAK_HEAD_TINT[1]];
            int blue  = white + LEVELED[level][tint[2]] + LEVELED[head_level][STREAK_HEAD_TINT[2]];
            if (red | green | blue)
                add_light(color + (y * W + x) * 3, red, green, blue);
        }
    }
}

// ==================================================================================================
// The player: programs from the flash
// ==================================================================================================
//
// What src/fp_player.v does, a frame at a time.  A program other than 0 has a megabyte of the
// flash (docs/info.md, "The flash"):
//
//   +000000h   2 KB            what the memory holds while the program runs: 512 words
//   +000800h   153,600 bytes   the stream: a picture, a nibble a pixel (programs 1, 2, 5 and 6)
//   +030000h   32 KB           the script: eight bytes, one row, for each of 4,096 frames
//   +040800h, +080800h, +0C0800h   the second, third and fourth pictures
//
// How a program starts, counted in frames from reset.  Frame 0 is the chip's own show: the
// flash is given 2.6 ms, the memory is loaded, and only a whole frame is a program's.  In the
// blanking after frame 0 the script's row 0 is read, and the sequencer's first step takes its
// number.  From frame 1 the program draws, and frame f + 1 shows what row f names.

enum {
    FLASH_SIZE     = 0x800000,          // the image fills an 8 MB flash
    STREAM_AT      = 0x000800,          // a program's first picture, in its megabyte
    SCRIPT_AT      = 0x030000,          // its script
    SCRIPT_FRAMES  = 4096,              // rows in a script; then it begins again
    PICTURE_BYTES  = W * H / 2
};

// How long a program plays when the chip cycles through them: 2 ** CYCLE_BITS frames in
// src/project.v, 2,048 on the chip.  (A bench can set it lower, as the RTL's bench does, to see
// a change of program without waiting for it.)
static int cycle_frames = 2048;

static const uint8_t MAGIC[8] = {0x5A, 0xA5, 0x3C, 0xC3, 0x0F, 0xF0, 0x69, 0x96};

static uint8_t  flash[FLASH_SIZE];      // the Pmod's flash: a page or a bench puts an image here
static uint32_t memory[512];            // the chip's 512 x 32 memory

// A row of the script (script_bytes() in model/flash_image.py).
typedef struct {
    int number;                         // what the sequencer uses in place of its random number
    int flags;                          // bit 0 the light's center is the row's, bit 1 the prisms are left out,
                                        // bit 2 the events' light is left out, bit 3 the stars fly at half speed
    int center_x, center_y;
    int tilt;                           // the view from a slant
    int field;                          // twelve bits: a set of colors and a picture, or the tunnel's turn
    int bolts;                          // twelve bits: a tunnel's bolts, or a galaxy's wall format and slide
} Row;

static int program_number;              // the program: ui_in[4:2] at reset, counted on when the chip cycles
static int cycling;                     // ui_in[5] at reset: play each program in turn
static int galaxy_number;               // ui_in[7:6] at reset: which of program 7's four galaxies
static int flash_present;               // a flash of ours answers: MAGIC is there, and the chip reads it (not for program 0 alone)
static int playing;                     // the program's memory is loaded (the player's SHOWING)
static int streaming;                   // ... and a frame has begun since then: the program draws
static Row row;                         // the row read in the last blanking
static int before_center_x;             // where the light was centered in the frame before this one
static int before_center_y;

static inline int is_galaxy(void)
{
    return program_number == 7;
}

static inline int is_tunnel(void)
{
    return program_number == 3 || program_number == 4 || program_number == 7;
}

static inline int is_sprites(void)
{
    return program_number == 5 || program_number == 6;
}

static inline int is_scripted(void)
{
    return program_number == 2 || is_tunnel() || is_sprites();
}

// Where the program's memory contents are in the flash, and 030000h before its script: the
// start of its megabyte, or for program 7 of the quarter of it that holds the chosen galaxy.
static inline int program_base(void)
{
    return (program_number << 20) | (is_galaxy() ? galaxy_number << 18 : 0);
}

// The script's row of a frame.
static void row_read(int frame)
{
    const uint8_t *bytes = flash + program_base() + SCRIPT_AT + 8 * (frame & (SCRIPT_FRAMES - 1));
    int center = ((bytes[2] & 15) << 16) | (bytes[3] << 8) | bytes[4];      // x in ten bits, y in nine, the tilt
    row.number   = (bytes[0] << 8) | bytes[1];
    row.flags    = bytes[2] >> 4;
    row.center_x = center >> 10;
    row.center_y = (center >> 1) & 511;
    row.tilt     = center & 1;
    row.field    = (bytes[5] << 4) | (bytes[6] >> 4);
    row.bolts    = ((bytes[6] & 15) << 8) | bytes[7];
}

// A program starts: from the reset pin, or when the chip cycles on to the next one.
static void program_start(void)
{
    sequencer_reset();
    frame_number    = 0;
    playing         = 0;
    streaming       = 0;
    before_center_x = 0;
    before_center_y = 0;
    memset(&row, 0, sizeof row);
    if (flash_present && program_number != 0) {
        // The megabyte's first 2 KB into the memory, each word most significant byte first.
        const uint8_t *bytes = flash + program_base();
        for (int word = 0; word < 512; word++, bytes += 4)
            memory[word] = ((uint32_t)bytes[0] << 24) | ((uint32_t)bytes[1] << 16) | ((uint32_t)bytes[2] << 8) | bytes[3];
        playing = 1;
    }
}

// A color in the memory: 18 bits in the low end of a word.
static inline void color_of_word(uint32_t word, uint8_t *out)
{
    out[0] = (word >> 12) & 63;
    out[1] = (word >> 6) & 63;
    out[2] = word & 63;
}

// The chip's own sky and stars.
static void own_sky(void)
{
    memcpy(color, sky_color, sizeof color);
    stars_add(frame_number);
}

// ---- pictures

// One of the program's pictures as the whole backdrop, in a set of 16 colors from the memory
// (programs 1 and 2).
static void picture_backdrop(int which, int set)
{
    const uint8_t *stream = flash + (program_number << 20) + (which << 18) + STREAM_AT;
    uint8_t palette[16][3];
    for (int n = 0; n < 16; n++)
        color_of_word(memory[((set & 31) << 4) | n], palette[n]);
    uint8_t *pixel = color;
    for (int index = 0; index < PICTURE_BYTES; index++, pixel += 6) {
        // Two pixels to a byte, the first in the high nibble.
        const uint8_t *first = palette[stream[index] >> 4], *second = palette[stream[index] & 15];
        pixel[0] = first[0];
        pixel[1] = first[1];
        pixel[2] = first[2];
        pixel[3] = second[0];
        pixel[4] = second[1];
        pixel[5] = second[2];
    }
}

// One of a sprite program's pictures behind its birds: a nibble is the number of one of the
// bodies' fixed colors, and 0 lets what is there already (the sky and the stars) show.
static void picture_over_sky(int which)
{
    const uint8_t *stream = flash + (program_number << 20) + (which << 18) + STREAM_AT;
    uint8_t *pixel = color;
    for (int index = 0; index < PICTURE_BYTES; index++, pixel += 6) {
        int first = stream[index] >> 4, second = stream[index] & 15;
        if (first) {
            pixel[0] = SPRITE_PALETTE[first][0];
            pixel[1] = SPRITE_PALETTE[first][1];
            pixel[2] = SPRITE_PALETTE[first][2];
        }
        if (second) {
            pixel[3] = SPRITE_PALETTE[second][0];
            pixel[4] = SPRITE_PALETTE[second][1];
            pixel[5] = SPRITE_PALETTE[second][2];
        }
    }
}

// ---- the tunnel and the galaxy

// tunnel_backdrop() in the model: programs 3 and 4, and with 'galaxy' program 7.  The light
// engine's angle and log distance are the wall's two coordinates; the script turns the wall
// ('turn') and, for a galaxy, says where it has slid to.  The lookups take two clocks more than
// the light engine, so the tunnel at a pixel is the one worked out for the raster position two
// clocks before: two pixels to the left, or for a line's first two pixels the last two
// positions of the line above (line 524, of which the light engine sees nine bits, before line
// 0).  The very first pixel is worked out before the sequencer has stepped: its center is the
// frame before's.
//
// A galaxy is drawn over the chip's own sky, which is in the picture already: where one of its
// pixels comes out faint, the sky shows (but not within a radius of 16 of the middle).
static void tunnel_add(const Setup *s, int galaxy, int fine, int tilt)
{
    int turn  = row.field, bolt = row.bolts;
    int slide = galaxy ? (bolt & 2047) : ((frame_number << 1) & 2047);

    // What a texel looks like at each distance.  A tunnel: its color, one brightness level
    // dimmer for every half octave inside a radius of 256.  A galaxy: each half octave is a
    // zone with 16 colors of its own, the outer half of it one level dimmer; 'faint' says
    // where red, green and blue are all under BACKDROP_FAINT.
    static uint8_t shade[32][16][3];
    static uint8_t faint[32][16];
    for (int step = 0; step < 32; step++)
        for (int texel = 0; texel < 16; texel++) {
            uint8_t full[3];
            int level;
            if (galaxy) {
                color_of_word(memory[((step >> 1) << 4) | texel], full);    // step: {zone, which half of it}
                level = step & 1;
            } else {
                color_of_word(memory[texel], full);                         // step: the level, 0..15
                level = step & 15;
            }
            for (int channel = 0; channel < 3; channel++)
                shade[step][texel][channel] = LEVELED[level][full[channel]];
            faint[step][texel] = maximum(maximum(shade[step][texel][0], shade[step][texel][1]), shade[step][texel][2]) < BACKDROP_FAINT;
        }

    // The bolts: a pair, mirror images either side of straight down (angle 1024).
    int bolts_on = (bolt >> 11) && !galaxy;
    int head     = ((bolt >> 4) & 127) << 4, aside = (bolt & 15) << 6;

    uint8_t *pixel = color;
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++, pixel += 3) {
            int raster_x = x >= 2 ? x - 2 : x + 798;
            int raster_y = x >= 2 ? y : (y >= 1 ? y - 1 : (524 & 511));
            int old      = y == 0 && x == 0;
            int center_x = old ? before_center_x : s->center_x;
            int center_y = old ? before_center_y : s->center_y;
            int r, theta;
            polar_of(tilt, raster_x - center_x, raster_y - center_y, &r, &theta);
            int log    = LOG128[r];
            int turned = (theta + turn) & 4095;
            int flown  = (log - slide) & 2047;
            int texel;
            if (fine) {
                // 64 rows along by 64 texels around, 2 bits each, sixteen to a word.
                int around = (turned >> 4) & 63, along = (flown >> 2) & 63;
                texel = (memory[256 + along * 4 + (around >> 4)] >> (30 - 2 * (around & 15))) & 3;
            } else {
                // 32 rows along by 64 texels around, 4 bits each, eight to a word.
                int around = (turned >> 5) & 63, along = (flown >> 3) & 31;
                texel = (memory[256 + along * 8 + (around >> 3)] >> (28 - 4 * (around & 7))) & 15;
            }
            if (galaxy) {
                // From a radius of 256 there is nothing, and nothing is faint: the sky.
                if (log >= 1024)
                    continue;
                int step = (((log >> 6) & 15) << 1) | ((log >> 5) & 1);
                if (log >= 512 && faint[step][texel])
                    continue;
                pixel[0] = shade[step][texel][0];
                pixel[1] = shade[step][texel][1];
                pixel[2] = shade[step][texel][2];
            } else {
                int level = log >= 1024 ? 0 : minimum((1024 - log) >> 6, 15);
                const uint8_t *shaded = shade[level][texel];
                if (bolts_on && log >= head && log < head + BOLT_LENGTH) {
                    int off = minimum(magnitude(angle_diff(theta, 1024 - aside)), magnitude(angle_diff(theta, 1024 + aside)));
                    if (off < BOLT_CORE)
                        shaded = WHITE;
                    else if (off < BOLT_EDGE)
                        shaded = BOLT_TINT;
                }
                pixel[0] = shaded[0];
                pixel[1] = shaded[1];
                pixel[2] = shaded[2];
            }
        }
}

// ---- bodies between the wings

// With bodies, a pixel goes first to the bird whose body square covers it, and only then to the
// bird whose box does (bird_space() in the model, with bodies).  Boxes and squares are fixed
// in the plane's own scrolling world, so who has each of the world's pixels is worked out once:
// sprite_owner[plane - 2][world y][world x], 255 where no bird has it.
static uint8_t sprite_owner[2][H * W];

static void sprites_init(void)
{
    memset(sprite_owner, 255, sizeof sprite_owner);
    for (int speed = 2; speed <= 3; speed++)
        for (int pass = 0; pass < 2; pass++)                // the later test has the pixel: boxes, then body squares
            for (int index = 0; index < BIRD_COUNT; index++) {
                const Bird *box = pass ? &BODY_SQUARES[index] : &BIRDS[index];
                if (box->speed != speed)
                    continue;
                for (int ddy = -box->top; ddy <= box->bottom; ddy++)
                    for (int ddx = -box->left; ddx <= box->right; ddx++)
                        sprite_owner[speed - 2][modulo(box->y0 + ddy, H) * W + modulo(box->x0 + ddx, W)] = index;
            }
}

// A sprite program's birds on one plane, laid over the picture so far: the plane's own wings,
// then a body from the memory over them where the pyramid was (composite_sprites() in the
// model).  The memory holds four bodies, each 32 texels square, four bits a texel (0: nothing
// here), eight to a word; a bird wears the body its number's low two bits name.  The lookups
// take a pixel clock more than the wings' painting does, so a body stands one pixel to the
// right of where its wings have it, and the picture's first column has none.
static void sprite_plane_add(int speed, int frame)
{
    const Plane *plane = &PLANES[speed];
    const uint8_t *owner = sprite_owner[speed - 2];
    int shift_x = scroll_x(speed, frame), shift_y = scroll_y(speed, frame);
    int scale   = 1 << plane->inverse_shift;

    for (int bodies = 0; bodies < 2; bodies++)              // all of the plane's wings, then all of its bodies
        for (int index = 0; index < BIRD_COUNT; index++) {
            const Bird *bird = &BIRDS[index], *square = &BODY_SQUARES[index];
            if (bird->speed != speed)
                continue;
            Motion motion = bird_motion(bird, frame, plane);
            int tilt  = TILT[((motion.spin + 16) >> 4) & 15];
            int pose  = FORWARD_AND_BACK[((motion.flap + 16) >> 5) & 7];
            int angle = ((motion.flap + 8) >> 4) & 15;
            // The pixels this bird can have: its box and its body square.
            int left = maximum(bird->left, square->left), right  = maximum(bird->right, square->right);
            int top  = maximum(bird->top, square->top),   bottom = maximum(bird->bottom, square->bottom);

            for (int ddy = -top; ddy <= bottom; ddy++) {
                int world_y  = modulo(bird->y0 + ddy, H);
                int y        = modulo(world_y + shift_y, H);
                int dy       = ddy - motion.sway_y;
                int fine_v   = (dy * bird->inverse * scale) >> 3;
                int sheared  = (tilt * fine_v) >> 4;
                uint8_t *line = color + y * W * 3;
                for (int ddx = -left; ddx <= right; ddx++) {
                    int world_x = modulo(bird->x0 + ddx, W);
                    if (owner[world_y * W + world_x] != index)
                        continue;
                    int x      = modulo(world_x - shift_x, W);
                    int dx     = ddx - motion.sway_x;
                    int fine_u = (dx * bird->inverse * scale) >> 3;
                    int u      = (fine_u + sheared + 4) >> 3;
                    int v      = (fine_v - ((tilt * fine_u) >> 4) + 4) >> 3;
                    if (!bodies) {
                        const uint8_t *paint = wing_paint(plane, u, v, pose, angle);
                        if (paint) {
                            line[x * 3]     = paint[0];
                            line[x * 3 + 1] = paint[1];
                            line[x * 3 + 2] = paint[2];
                        }
                    } else if (x + 1 < W) {
                        // The chip keeps nine bits of u and v, sign included.
                        int body_u = ((u + 256) & 511) - 256, body_v = ((v + 256) & 511) - 256;
                        if (body_u >= -64 && body_u < 64 && body_v >= -64 && body_v < 64) {
                            int column = ((body_u + 64) >> 2) & 31, texel_row = ((body_v + 64) >> 2) & 31;
                            int texel  = (memory[(index & 3) * 128 + texel_row * 4 + (column >> 3)] >> (28 - 4 * (column & 7))) & 15;
                            if (texel) {
                                line[(x + 1) * 3]     = SPRITE_PALETTE[texel][0];
                                line[(x + 1) * 3 + 1] = SPRITE_PALETTE[texel][1];
                                line[(x + 1) * 3 + 2] = SPRITE_PALETTE[texel][2];
                            }
                        }
                    }
                }
            }
        }
}

// ==================================================================================================
// One frame
// ==================================================================================================

void fp_init(void)
{
    tables_init();
    polar_init();
    sky_init();
    sprites_init();
    fp_reset(0);
}

// The chip's reset.  The program, the cycle bit and the galaxy's number are read from the pins
// here and held.  The same pins tell the chip which clock it has (src/project.v): the slow one
// for program 0 alone, and with that it does not drive the flash's pins; the fast one, which
// the flash needs, for any other program and for cycling.
void fp_reset(int ui_in)
{
    program_number = (ui_in >> 2) & 7;
    cycling        = (ui_in >> 5) & 1;
    galaxy_number  = (ui_in >> 6) & 3;
    flash_present  = (program_number != 0 || cycling) && memcmp(flash, MAGIC, sizeof MAGIC) == 0;
    program_start();
}

// The picture of the frame the chip is on: render() in the model, with what the player gives it.
void fp_render(void)
{
    int frame      = frame_number % PERIOD;                 // the prisms use the counter's low 11 bits
    int scripted   = streaming && is_scripted();
    int planes_off = scripted && (row.flags & 2) != 0;
    int light_off  = scripted && (row.flags & 4) != 0;
    int tilt       = scripted && row.tilt;
    int sprites    = streaming && is_sprites();

    sequencer_outputs(&sequencer, frame_number, &setup);
    // Half-speed flight is the row's flag as the player holds it, in the frames between a star's steps.
    setup.star_half_step = playing && is_scripted() && (row.flags & 8) != 0 && sequencer.star_turn;

    // What is behind everything.
    if (!streaming) {
        own_sky();
    } else if (program_number == 1 || program_number == 2) {
        picture_backdrop((row.field >> 5) & 3, row.field >> 7);
    } else if (is_tunnel()) {
        if (is_galaxy())
            own_sky();
        tunnel_add(&setup, is_galaxy(), program_number == 4 || (is_galaxy() && (row.bolts & 0x800) != 0), tilt);
    } else {
        own_sky();
        if (row.field & 16)
            picture_over_sky((row.field >> 5) & 3);
    }

    // The birds, the events' light, the shooting stars.
    if (!planes_off) {
        if (sprites) {
            sprite_plane_add(2, frame);
            sprite_plane_add(3, frame);
        } else {
            for (int speed = 1; speed <= 3; speed++)
                plane_add(speed, frame);
        }
    }
    if (!light_off)
        impact_add(&setup, tilt);
    shooting_star_add(setup.star_a_age, setup.star_a_path, setup.star_half_step);
    shooting_star_add(setup.star_b_age, setup.star_b_path, setup.star_half_step);

    // 6-bit channels -> 2-bit channels with the 4 x 4 ordered dither.
    const uint8_t *pixel = color;
    uint8_t *out = picture;
    for (int y = 0; y < H; y++) {
        const uint8_t (*cells)[64] = &DITHER[(y & 3) << 2];
        for (int x = 0; x < W; x++, pixel += 3) {
            const uint8_t *cell = cells[x & 3];
            *out++ = (cell[pixel[0]] << 4) | (cell[pixel[1]] << 2) | cell[pixel[2]];
        }
    }
}

// The end of a frame, in the chip's order:
//
//   line 480   the player reads the script's row of this frame (every frame, frozen or not: so
//              in the first frozen frame of a scripted program the picture is the next row's)
//   line 523   the freeze pin is looked at
//   line 524   cycling: after a program's 2,048th frame the chip resets itself for the next
//              program, unless frozen; else the sequencer steps (the row's number is its
//              dice) and the frame counter counts
//
// A starburst asked for at any time in the frame is remembered.  In program 7 the pin is not
// the button: a starburst the script did not ask for would put the galaxy's events out of step
// with it.
void fp_step(int ui_in)
{
    int freeze   = (ui_in & FP_UI_FREEZE) != 0;
    int request  = (ui_in & FP_UI_STARBURST) != 0 && !is_galaxy();
    int scripted = playing && is_scripted();
    if (request)
        sequencer.burst_pending = 1;
    if (scripted)
        row_read(frame_number);
    if (playing)
        streaming = 1;
    before_center_x = sequencer.center_x;
    before_center_y = sequencer.center_y;

    if (cycling && flash_present && !freeze && (frame_number & (cycle_frames - 1)) == cycle_frames - 1) {
        program_number = (program_number + 1) & 7;
        program_start();
        return;
    }
    if (freeze)
        return;
    Direction direction = {row.number, row.flags & 1, row.center_x, row.center_y, (row.flags >> 3) & 1};
    sequencer_tick(&sequencer, frame_number % PERIOD, request, scripted ? &direction : 0);
    frame_number = (frame_number + 1) % STAR_PERIOD;
}

const uint8_t *fp_picture(void)
{
    return picture;
}

const uint32_t *fp_rgba(void)
{
    for (int index = 0; index < H * W; index++)
        canvas[index] = CANVAS[picture[index]];
    return canvas;
}

const uint32_t *fp_frame(int ui_in)
{
    fp_render();
    fp_rgba();
    fp_step(ui_in);
    return canvas;
}

uint8_t *fp_flash(void)
{
    return flash;
}

int fp_flash_size(void)
{
    return FLASH_SIZE;
}

int fp_flash_present(void)
{
    return flash_present;
}

int fp_program(void)
{
    return program_number;
}

void fp_set_cycle_frames(int frames)
{
    cycle_frames = frames;
}

int fp_frame_number(void)
{
    return frame_number;
}

int fp_light_age(void)
{
    return setup.age;
}

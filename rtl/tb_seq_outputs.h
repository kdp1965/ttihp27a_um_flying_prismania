// Generated: prints the sequencer's outputs, one frame per line.
#include <cstdio>
template <class Top> static void print_outputs(FILE* f, Top* top) {
    fprintf(f, "center_x=%ld ", (long)top->center_x);
    fprintf(f, "center_y=%ld ", (long)top->center_y);
    fprintf(f, "seed=%ld ", (long)top->seed);
    fprintf(f, "age=%ld ", (long)top->age);
    fprintf(f, "ray_angle=%ld ", (long)top->ray_angle);
    fprintf(f, "ray_head=%ld ", (long)top->ray_head);
    fprintf(f, "ray_length=%ld ", (long)top->ray_length);
    fprintf(f, "ray_level=%ld ", (long)top->ray_level);
    fprintf(f, "fan_angle=%ld ", (long)top->fan_angle);
    fprintf(f, "fan_mirror=%ld ", (long)top->fan_mirror);
    fprintf(f, "fan_half=%ld ", (long)top->fan_half);
    fprintf(f, "fan_inverse=%ld ", (long)top->fan_inverse);
    fprintf(f, "fan_log_length=%ld ", (long)top->fan_log_length);
    fprintf(f, "fan_level=%ld ", (long)top->fan_level);
    fprintf(f, "glow0_log=%ld ", (long)top->glow0_log);
    fprintf(f, "glow1_log=%ld ", (long)top->glow1_log);
    fprintf(f, "white_glow_log=%ld ", (long)top->white_glow_log);
    fprintf(f, "glow0_level=%ld ", (long)top->glow0_level);
    fprintf(f, "glow1_level=%ld ", (long)top->glow1_level);
    fprintf(f, "white_glow_level=%ld ", (long)top->white_glow_level);
    fprintf(f, "flare_a=%ld ", (long)top->flare_a);
    fprintf(f, "flare_tall=%ld ", (long)top->flare_tall);
    fprintf(f, "flare_b=%ld ", (long)top->flare_b);
    fprintf(f, "flare_level=%ld ", (long)top->flare_level);
    fprintf(f, "spark_on=%ld ", (long)top->spark_on);
    fprintf(f, "spark_travel=%ld ", (long)top->spark_travel);
    fprintf(f, "burst_level=%ld ", (long)top->burst_level);
    fprintf(f, "burst_white_level=%ld ", (long)top->burst_white_level);
    fprintf(f, "burst_glow_level=%ld ", (long)top->burst_glow_level);
    fprintf(f, "spoke_turn=%ld ", (long)top->spoke_turn);
    fprintf(f, "spoke_log_grow=%ld ", (long)top->spoke_log_grow);
    fprintf(f, "flare2_a=%ld ", (long)top->flare2_a);
    fprintf(f, "flare2_tall=%ld ", (long)top->flare2_tall);
    fprintf(f, "flare2_b=%ld ", (long)top->flare2_b);
    fprintf(f, "ring_log=%ld ", (long)top->ring_log);
    fprintf(f, "particles_on=%ld ", (long)top->particles_on);
    fprintf(f, "streak_on=%ld ", (long)top->streak_on);
    { long v = top->streak_cos; if (v & (1L << 9)) v -= (1L << 10); fprintf(f, "streak_cos=%ld ", v); }
    { long v = top->streak_sin; if (v & (1L << 9)) v -= (1L << 10); fprintf(f, "streak_sin=%ld ", v); }
    fprintf(f, "streak_length=%ld ", (long)top->streak_length);
    { long v = top->streak_along; if (v & (1L << 21)) v -= (1L << 22); fprintf(f, "streak_along=%ld ", v); }
    { long v = top->streak_across; if (v & (1L << 21)) v -= (1L << 22); fprintf(f, "streak_across=%ld ", v); }
    fputc('\n', f);
}

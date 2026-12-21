#!/usr/bin/env python3
"""Write the model's tables as a C header, for the web model (fp_model.c).

usage: gen_tables.py OUT.h

Every table and constant here is read out of model/prismania.py as it stands, so the C model has
the same numbers as the Python one and as the chip's ROMs (rtl/gen_tables.py reads the same
arrays).  Nothing is worked out a second time.  The colors that the Python model writes in place
as '#rrggbb' are listed below by the name the C model knows them by: if one changes in the model
it has to change here, and web/check_web.py says so (the frames stop matching).
"""
import pathlib
import sys
import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "model"))
import prismania as model

lines = []


def comment(text):
    lines.append("")
    lines.append("// " + text)


def constant(name, value):
    """One integer, as an enum so that it can size an array."""
    lines.append("enum { %s = %d };" % (name, int(value)))


def table(name, values, kind=None):
    """An array of any shape, in the smallest of the integer types that holds it."""
    values = np.asarray(values, dtype=np.int64)
    low, high = int(values.min()), int(values.max())
    if kind is None:
        kind = ("uint8_t" if high < 256 else "uint16_t") if low >= 0 else ("int8_t" if low >= -128 and high < 128 else "int16_t")
    shape = "".join("[%d]" % n for n in values.shape)
    flat = values.reshape(-1)
    lines.append("static const %s %s%s = {" % (kind, name, shape))
    for start in range(0, len(flat), 24):
        lines.append("    " + ", ".join(str(int(v)) for v in flat[start:start + 24]) + ",")
    lines.append("};")


def color(name, hex_color):
    """A color the model writes as '#rrggbb', as its three 6-bit channels."""
    table(name, model.c6(hex_color))


comment("The picture and the frame counters")
constant("W", model.W)
constant("H", model.H)
constant("PERIOD", model.PERIOD)                  # the prisms' motion repeats
constant("STAR_PERIOD", model.STAR_PERIOD)        # the frame counter wraps
constant("OFF", model.OFF)                        # the brightness level that is no light at all

comment("Logarithms and the rectangular-to-polar converter")
table("MANT", model.MANT)
table("MANT_FINE", model.MANT_FINE)
table("ATAN", model.ATAN, "int16_t")
constant("CORDIC_STEPS", model.CORDIC_STEPS)
constant("CORDIC_X_STEPS", model.CORDIC_X_STEPS)
constant("LOG_UNITS_PER_PIXEL", model.LOG_UNITS_PER_PIXEL)

comment("The output dither")
table("BAYER", model.BAYER)

comment("Sky and stars")
table("SKY_ROM", model.SKY_ROM)
table("STAR_TINT", model.STAR_TINT)
table("STAR_HALO", model.STAR_HALO)
table("STAR_DIM", model.STAR_DIM)
table("STAR_BRIGHT", model.STAR_BRIGHT)
table("STAR_ARM", model.STAR_ARM)

comment("The birds: wings")
table("WINGS", model.WINGS)
table("WINGS_FAR", model.WINGS_FAR)
table("WING_PALETTE", model.WING_PALETTE)
table("WING_FLAT", model.WING_FLAT)
table("WING_FLAT_PALETTE", model.WING_FLAT_PALETTE)
table("WING_COS", model.WING_COS, "int8_t")
table("WING_SIN", model.WING_SIN, "int8_t")
table("FORWARD_AND_BACK", model.FORWARD_AND_BACK)
for name in ("WING_X0", "WING_Y0", "SHOULDER_X", "SHOULDER_Y", "FLAT_X0", "FLAT_Y0", "TIP_Y"):
    constant(name, getattr(model, name))

comment("The birds: the three planes (index 0 is not used) and the flock's constants")
plane_keys = ("inverse_shift", "sway_x", "sway_flap", "sway_y", "wing_shift", "edge_reach", "wing_turns")
lines.append("typedef struct { int %s; } Plane;" % ", ".join(plane_keys))
lines.append("static const Plane PLANES[4] = {")
lines.append("    {0},")
for speed in (1, 2, 3):
    lines.append("    {%s}," % ", ".join(str(int(model.PLANES[speed].get(key, 0))) for key in plane_keys))
lines.append("};")
bird_keys = ("speed", "x0", "y0", "inverse", "left", "right", "top", "bottom", "phase", "spin", "beat", "turn")
constant("BIRD_COUNT", len(model.BIRDS))
lines.append("typedef struct { int %s; } Bird;" % ", ".join(bird_keys))
for name, flock in (("BIRDS", model.BIRDS), ("BODY_SQUARES", model.BODY_SQUARES)):
    lines.append("static const Bird %s[BIRD_COUNT] = {" % name)
    for bird in flock:
        lines.append("    {%s}," % ", ".join(str(int(bird[key])) for key in bird_keys))
    lines.append("};")

comment("The birds: the pyramid")
table("CRYSTAL", model.CRYSTAL, "int8_t")
table("TILT", model.TILT, "int8_t")
table("LEFT_GRADIENT", model.LEFT_GRADIENT)
table("RIGHT_GRADIENT", model.RIGHT_GRADIENT)
table("INK", model.INK)
table("EDGE_CYAN", model.EDGE_CYAN)
table("EDGE_PINK", model.EDGE_PINK)
table("SPECTRUM", model.SPECTRUM)
color("LEFT_RIM", "#39d8f4")
color("LEFT_EDGE", "#d0f6ff")
color("RIGHT_RIM", "#e884f0")
color("RIGHT_EDGE", "#c9a0ee")
color("RAY_INSIDE", "#8eecff")
table("SPRITE_PALETTE", model.SPRITE_PALETTE)

comment("The light of an event")
color("RAY_MID", "#a4d6ff")
color("RAY_HALO", "#619bff")
table("IMPACT_GLOW_TINTS", [model.c6(tint) for tint in model.IMPACT_GLOW_TINTS])
color("BURST_GLOW_INNER", "#7ecaff")
color("BURST_GLOW_OUTER", "#f281cb")
for name in ("ODDS", "GLOW_LEVEL", "FAN_LEVEL", "SPOKE_FALL_LEVEL", "SPOKE_ALPHA_LEVEL", "SPOKE_HALF", "RAY_HALO_LEVEL",
             "PARTICLE_FADE", "PARTICLE_DELAY", "PARTICLE_WIDTH", "RAY_TAPER"):
    table(name, getattr(model, name), "int16_t")
for name in ("BURST_GLOW_LOG", "BURST_WHITE_LOG", "GLOW0_LOG", "GLOW1_LOG", "SPOKE_SETS", "PARTICLE_SETS"):
    constant(name, getattr(model, name))

comment("Shooting stars")
color("STREAK_MID_TINT", "#88bdff")
color("STREAK_GLOW_TINT", "#367eff")
color("STREAK_HEAD_TINT", "#8ecfff")
for name in ("STREAK_CORE", "STREAK_MID", "STREAK_GLOW_LEVEL", "STREAK_HEAD_LEVEL"):
    table(name, getattr(model, name), "int16_t")
constant("STAR_IDLE", model.STAR_IDLE)
constant("STAR_LENGTH", model.STAR_LENGTH)

comment("The sequencer: every curve over the frames since the hit")
for name in ("T_RAY_LEVEL", "T_FAN_LEVEL", "T_FAN_LOG", "T_GLOW0_LEVEL", "T_GLOW1_LEVEL", "T_WHITE_LEVEL", "T_FLARE_A", "T_FLARE_TALL",
             "T_FLARE_B", "T_FLARE_LEVEL", "T_BURST_LEVEL", "T_FLARE2_A", "T_FLARE2_TALL", "T_FLARE2_B", "T_SPOKE_GROW", "T_RING_LOG",
             "FAN_HALF", "FAN_INVERSE", "FAN_REACH", "WHITE_GLOW_LOG"):
    table(name, getattr(model, name), "int16_t")
constant("APPROACH", model.APPROACH)
constant("LFSR_RESET", model.LFSR_RESET)

comment("The player's tunnel")
color("BOLT_TINT", "#ff5a1e")
for name in ("BOLT_LENGTH", "BOLT_CORE", "BOLT_EDGE", "BACKDROP_FAINT"):
    constant(name, getattr(model, name))

out = pathlib.Path(sys.argv[1])
out.parent.mkdir(parents=True, exist_ok=True)
out.write_text("// Written by web/gen_tables.py from model/prismania.py: do not edit.\n#include <stdint.h>\n" + "\n".join(lines) + "\n")
print("wrote", out, "with", sum(1 for line in lines if line.startswith("static const")), "tables")

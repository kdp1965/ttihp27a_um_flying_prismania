#!/usr/bin/env python3
"""straighten_logo.py : redraw the long stroke across the logo so that it is straight on the monitor.

    straighten_logo.py ttlogo_flat.png ttlogo.png

Program 4 puts the picture model/sprites/ttlogo.png on its tunnel's wall, a pixel a texel
(logo_wall() in model/flash_image.py).  The tunnel puts a column of the picture at an angle around
its axis, and a row at the logarithm of a distance from it:

    angle  = column * pi / 128          64 columns are a quarter turn
    radius = 2 ** (row / 32)            64 rows are two octaves; the top row is the innermost

So the picture comes out wrapped around the tunnel, which is how the logo is meant to look: its
level lines are arcs and its upright lines point at the axis.  But a slanted straight line in the
picture is a spiral on the monitor, and the long stroke across the logo, drawn straight, looked
bent there.

This takes the logo as it was drawn flat (ttlogo_flat.png) and draws that one stroke again where a
straight line on the monitor is, between the stroke's two ends.  In the picture that is the curve

    row = row0 + 32 * log2(1 / cos((column - column0) * pi / 128))

which for this stroke is up to 11 rows above the straight line between the same ends: it leaves the
upper left nearly level and arrives at the lower right nearly upright.  The tunnel's turning and the
flight only turn and scale what is on the monitor, so the stroke stays straight there throughout.

What it does, exactly:

  the stroke   the pixels of the stroke's color within STROKE_BAND pixels of the picture's main
               diagonal: the long stroke, and the short one that continues it across the ring at
               the lower right.  (The four other short strokes across the ring are well off the
               diagonal and stay as drawn: over five pixels the bend is a fraction of a pixel.)
  taken out    those pixels become the logo's color, which is what the stroke was drawn on
  drawn again  along the monitor's straight line between the stroke's first and last rows, two
               pixels wide across the way it runs, and only on the logo's color: as drawn, the
               stroke shows on the logo and not on the ground or the outline.  The logo is still
               wrapped and the stroke is not, so the stroke now leaves the logo twice on its way,
               and is three pieces in a line.

The colors are found by use, as logo_wall() finds them: the most used is the logo's, the third most
used the strokes'.  Everything else in the picture is written out as it was read.
"""
import pathlib
import sys

import numpy as np
from PIL import Image

STROKE_BAND = 6                     # the stroke is the stroke-colored pixels this near the main diagonal (|row - column|)
STEPS = 2000                        # places along the stroke where it is drawn: far more than its pixels


def to_monitor(column, row):
    """A place in the picture as a point of the plane the monitor shows, the tunnel's axis at the origin."""
    angle, radius = column * np.pi / 128, 2.0 ** (row / 32)
    return np.array([radius * np.cos(angle), radius * np.sin(angle)])


def to_picture(point):
    """A point of the monitor's plane as a place in the picture: (column, row)."""
    return np.arctan2(point[1], point[0]) * 128 / np.pi, 32 * np.log2(np.hypot(point[0], point[1]))


def straighten(rgba):
    """The picture (64 x 64 x 4) with its long stroke drawn again; and what was done, for the report."""
    assert rgba.shape == (64, 64, 4), f"the picture is {rgba.shape[1]} x {rgba.shape[0]} pixels, not 64 x 64"
    solid = rgba[..., 3] >= 128
    colors, counts = np.unique(rgba[solid][:, :3], axis=0, return_counts=True)
    assert len(colors) >= 3, "the picture has fewer than three colors: no strokes to straighten"
    by_use = colors[np.argsort(-counts, kind="stable")]
    logo_color, stroke_color = by_use[0], by_use[2]
    is_logo = solid & (rgba[..., :3] == logo_color).all(axis=-1)
    is_stroke = solid & (rgba[..., :3] == stroke_color).all(axis=-1)

    # The stroke: its pixels, and its two ends (the middle of its first row and of its last).
    rows, columns = np.nonzero(is_stroke)
    near = np.abs(rows - columns) <= STROKE_BAND
    rows, columns = rows[near], columns[near]
    assert len(rows) > 0, "no stroke along the picture's main diagonal"
    start = (columns[rows == rows.min()].mean(), float(rows.min()))
    end = (columns[rows == rows.max()].mean(), float(rows.max()))

    # Taken out: the stroke was drawn on the logo.
    out = rgba.copy()
    out[rows, columns, :3] = logo_color
    out[rows, columns, 3] = 255
    is_logo[rows, columns] = True

    # Drawn again along the monitor's straight line, two pixels wide across the way it runs.
    first, last = to_monitor(*start), to_monitor(*end)
    drawn, highest = set(), 0.0
    for step in range(STEPS + 1):
        column, row = to_picture(first + (last - first) * step / STEPS)
        ahead = to_picture(first + (last - first) * min(step + 2, STEPS) / STEPS)
        steep = abs(ahead[1] - row) >= abs(ahead[0] - column)       # it runs more down than across here
        on_chord = start[1] + (column - start[0]) * (end[1] - start[1]) / (end[0] - start[0])
        highest = max(highest, on_chord - row)
        for beside_column, beside_row in ((0, 0), (1, 0) if steep else (0, 1)):
            c, r = int(round(column)) + beside_column, int(round(row)) + beside_row
            if 0 <= r < 64 and 0 <= c < 64 and is_logo[r, c]:
                drawn.add((r, c))
    for r, c in drawn:
        out[r, c, :3] = stroke_color
        out[r, c, 3] = 255
    return out, {"taken_out": len(rows), "drawn": len(drawn), "start": start, "end": end, "highest": highest}


if __name__ == "__main__":
    flat, wall = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    assert flat.resolve() != wall.resolve(), "write to another file than the flat drawing"
    picture, did = straighten(np.array(Image.open(flat).convert("RGBA")))
    Image.fromarray(picture).save(wall)
    print(f"{flat.name}: the stroke from column {did['start'][0]:.1f}, row {did['start'][1]:.0f} to column {did['end'][0]:.1f}, "
          f"row {did['end'][1]:.0f} ({did['taken_out']} pixels) drawn again as {did['drawn']} pixels, "
          f"up to {did['highest']:.1f} rows above the straight line in the picture")
    print(f"written to {wall}")

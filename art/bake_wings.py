#!/usr/bin/env python3
"""Bake the wing ROMs from the page's own wing() drawing code.

One wing (the right one; the left is its mirror) is rendered by the reference harness in
five poses from wings-down to wings-up, which the chip plays forward and back, then reduced
to three shades plus transparent (2 bits a texel).

  art/wings.npy         (5, 52, 40) palette indices, 2-pixel texels   (middle plane)
  art/wings_far.npy     (5, 26, 20) the same picture at 4-pixel texels (far plane)
  art/wing_palette.npy  (4, 3) colors, 6 bits a channel; index 0 is transparent
  art/wings.png         preview

The near plane's wings are drawn another way: one picture of the wing lying flat, at full
resolution in seven shades, which the chip turns about the shoulder per pixel.

  art/wing_flat.npy          (50, 80) palette indices, one texel a pixel
  art/wing_flat_palette.npy  (8, 3) colors; index 0 is transparent
  art/wing_flat.png          preview

Bird space: x to the right, y down, origin at the crystal's center.  The ROMs cover
x in [X0, X0 + 80), y in [Y0, Y0 + 104).

  bake_wings.py            use PALETTE below
  bake_wings.py fit        fit the three shades to the picture instead (prints them)
"""
import sys, pathlib
import numpy as np
from PIL import Image
here = pathlib.Path(__file__).parent
sys.path.insert(0, str(here.parent / "ref"))
from fetch import dump

X0, Y0, WIDTH, HEIGHT = 8, -64, 80, 104            # bird-space window, pixels
# Wings down ... wings up.  The page's wingtip lags the stroke by 0.85 rad; half of that lag is
# baked in so one set of pictures serves both the up stroke and the down stroke.
PHASES = [-np.pi / 2 + 0.42 + k * np.pi / 4 for k in range(5)]
# Outline ink, shadow, feather: each is an exact RGB222 level (multiples of 21), so the output
# dither leaves the wings flat and clean.  6 bits a channel.  ("fit" gives 16,16,30 / 33,36,51 /
# 55,58,62, closer to the page in tone but grainy once dithered.)
PALETTE = np.array([[0, 0, 0], [21, 21, 42], [42, 42, 63], [63, 63, 63]])

def render(texel, supersample):
    """True colors of the poses at one texel size: (rgb 0..63, opaque) arrays, box-filtered."""
    columns, rows, s = WIDTH // texel, HEIGHT // texel, supersample / texel
    q = (f"mode=wing&phase={','.join(f'{v:.5f}' for v in PHASES)}&scale={s}"
         f"&w={columns*supersample}&h={rows*supersample}&ox={-X0*s}&oy={-Y0*s}")
    frames = []
    for raw in dump(q):
        a = np.frombuffer(raw, np.uint8).reshape(rows*supersample, columns*supersample, 4).astype(float)
        a[..., :3] *= a[..., 3:] / 255.0                       # premultiply before filtering
        frames.append(a.reshape(rows, supersample, columns, supersample, 4).mean((1, 3)))
    rgba = np.array(frames)
    alpha = rgba[..., 3] / 255.0
    opaque = alpha > 0.5
    rgb = np.where(opaque[..., None], rgba[..., :3] / np.maximum(alpha, 1e-3)[..., None], 0) * 63 / 255
    return rgb, opaque

def fit(rgb, opaque, shades=3, rounds=40):
    """A palette of 'shades' colors by k-means over the opaque texels, dark to light."""
    points = rgb[opaque]
    order = np.argsort(points.sum(1))
    centers = points[order[[int((k + .5) * len(points) / shades) for k in range(shades)]]]
    for _ in range(rounds):
        nearest = ((points[:, None] - centers[None]) ** 2).sum(-1).argmin(1)
        centers = np.array([points[nearest == k].mean(0) if (nearest == k).any() else centers[k] for k in range(shades)])
    centers = centers[np.argsort(centers.sum(1))]
    return np.vstack([[0, 0, 0], np.round(centers)]).astype(int)

# The flat wing: bird-space window, the shoulder it turns about, and the pose it is drawn in.
FLAT_X0, FLAT_Y0, FLAT_WIDTH, FLAT_HEIGHT = 8, -19, 80, 50
SHOULDER = (20, 3)
FLAT_PHASE = 0.85                                   # the phase of the beat at which the tip does not lag

def render_flat(supersample=4):
    """The wing with no flex, turned back about its shoulder so that it lies along +x."""
    turn_back = 0.27 + 0.66 * np.sin(FLAT_PHASE)    # undo the page's own rotation at that phase
    q = (f"mode=wing&phase={FLAT_PHASE}&rot={turn_back:.5f}&scale={supersample}"
         f"&w={FLAT_WIDTH*supersample}&h={FLAT_HEIGHT*supersample}&ox={-FLAT_X0*supersample}&oy={-FLAT_Y0*supersample}")
    a = np.frombuffer(dump(q)[0], np.uint8).reshape(FLAT_HEIGHT*supersample, FLAT_WIDTH*supersample, 4).astype(float)
    a[..., :3] *= a[..., 3:] / 255.0
    a = a.reshape(FLAT_HEIGHT, supersample, FLAT_WIDTH, supersample, 4).mean((1, 3))
    alpha = a[..., 3] / 255.0
    opaque = alpha > 0.5
    return np.where(opaque[..., None], a[..., :3] / np.maximum(alpha, 1e-3)[..., None], 0) * 63 / 255, opaque

def index(rgb, opaque, palette):
    distance = ((rgb[..., None, :] - palette[None, None, None, 1:]) ** 2).sum(-1)
    return np.where(opaque, distance.argmin(-1) + 1, 0).astype(np.uint8)

if __name__ == "__main__":
    near, far = render(2, 4), render(4, 8)      # (the page needs a canvas big enough to hold a flock)
    palette = fit(*near) if sys.argv[1:] == ["fit"] else PALETTE
    wings, wings_far = index(*near, palette), index(*far, palette)
    np.save(here / "wings.npy", wings)
    np.save(here / "wings_far.npy", wings_far)
    np.save(here / "wing_palette.npy", palette.astype(np.uint8))
    print("palette (6-bit):", palette.tolist())
    print("ROM bits:", wings.size * 2, "and", wings_far.size * 2)
    sheet = np.concatenate(list((palette[wings] * 255 // 63).astype(np.uint8)), axis=1)
    small = np.concatenate(list((palette[wings_far] * 255 // 63).astype(np.uint8)), axis=1).repeat(2, 0).repeat(2, 1)
    Image.fromarray(np.concatenate([sheet, small], axis=0).repeat(3, 0).repeat(3, 1)).save(here / "wings.png")

    flat_rgb, flat_opaque = render_flat()
    assert not (flat_opaque[0].any() or flat_opaque[-1].any() or flat_opaque[:, 0].any() or flat_opaque[:, -1].any()), "the wing touches the window's edge"
    flat_palette = fit(flat_rgb, flat_opaque, shades=7)
    flat = index(flat_rgb[None], flat_opaque[None], flat_palette)[0]
    np.save(here / "wing_flat.npy", flat)
    np.save(here / "wing_flat_palette.npy", flat_palette.astype(np.uint8))
    print("flat wing palette (6-bit):", flat_palette.tolist())
    print("flat wing ROM bits:", flat.size * 3)
    Image.fromarray((flat_palette[flat] * 255 // 63).astype(np.uint8).repeat(4, 0).repeat(4, 1)).save(here / "wing_flat.png")

#!/usr/bin/env python3
"""Run the RTL over whole frames in Verilator and compare every pixel with the model.

  check.py FRAME [FRAME ...]        FRAME: a frame of the sequencer's own run from reset, or pFRAME for the
                                    reference page's events at that frame (more variety in a few frames)
"""
import pathlib, subprocess, sys
import numpy as np
here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / "model"))
import prismania

specs = sys.argv[1:]
frames = [int(f.lstrip('p')) for f in specs]
build = here / "build"; build.mkdir(exist_ok=True)
setups = []
for spec, f in zip(specs, frames):
    s = dict(prismania.page_setup(f) if spec.startswith('p') else prismania.sequence_setup(f))
    s['frame'] = f % prismania.STAR_PERIOD
    path = build / f"setup_{f}.txt"
    path.write_text("".join(f"{k} {v}\n" for k, v in s.items()))
    setups.append((path, s))
raw = build / "out.raw"
subprocess.run([str(build / "obj_dir" / "Vfp_tb"), str(raw)] + [str(p) for p, _ in setups], check=True)
data = np.fromfile(raw, np.uint8).reshape(len(frames), prismania.H, prismania.W, 25).astype(np.int32)
bad = 0
flagged = [[int(v) for v in line.split()] for line in (build / "seen.txt").read_text().split("\n") if line]
for i, (f, (_, s)) in enumerate(zip(frames, setups)):
    report = []
    # The picture must flag the center of the watched prism exactly once, where the model puts it.
    here_x, here_y = prismania.bird_center(s["watch"], f % prismania.PERIOD)
    if flagged[i] != [1, here_x, here_y]:
        print(f"   prism {s['watch']} center: flagged {flagged[i][0]} times, last at {flagged[i][1:]}; the model has it at {(here_x, here_y)}")
        bad += 1
    for plane in (1, 2, 3):
        opaque, paint, light = prismania.bird_plane(plane, f % prismania.PERIOD)
        got = data[i, :, :, (plane - 1) * 7:(plane - 1) * 7 + 7]
        want = np.concatenate([opaque[..., None].astype(np.int32), paint, light], axis=-1)
        wrong = (got != want).any(-1)
        report.append(f"plane {plane}: {int(wrong.sum())} of {int(opaque.sum())} opaque")
        if wrong.any():
            y, x = np.argwhere(wrong)[0]; print(f"   plane {plane} first mismatch x={x} y={y} rtl={got[y, x].tolist()} model={want[y, x].tolist()}")
        bad += int(wrong.sum())
    want = prismania.impact_pixels(s)
    got = data[i, :, :, 21:24]
    wrong = (got != want).any(-1)
    report.append(f"light: {int(wrong.sum())} of {int((want > 0).any(-1).sum())} lit")
    if wrong.any():
        y, x = np.argwhere(wrong)[0]; print(f"   light first mismatch x={x} y={y} rtl={got[y, x].tolist()} model={want[y, x].tolist()}")
    bad += int(wrong.sum())
    levels = prismania.render(f, s)
    want = (levels[..., 0] << 4) | (levels[..., 1] << 2) | levels[..., 2]
    got = data[i, :, :, 24]
    wrong = got != want
    report.append(f"picture: {int(wrong.sum())}")
    if wrong.any():
        y, x = np.argwhere(wrong)[0]; print(f"   picture first mismatch x={x} y={y} rtl={got[y, x]:06b} model={want[y, x]:06b}")
    bad += int(wrong.sum())
    print(f"frame {f} (light age {s['age']}, {(s['star_a_age'] != 63) + (s['star_b_age'] != 63)} shooting stars): mismatches  " + ",  ".join(report))
print("PASS: RTL matches the model on every pixel" if bad == 0 else f"FAIL: {bad} mismatching pixels")
sys.exit(bad != 0)

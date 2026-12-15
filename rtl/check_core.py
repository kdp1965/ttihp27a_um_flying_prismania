#!/usr/bin/env python3
"""Run sequencer and picture together from reset and compare whole frames with the model.

  check_core.py FRAME [FRAME ...]     frames counted from reset; the bench simulates every frame up to the last
  check_core.py --top FRAME ...       the same through fp_top's pins, which also checks the sync timing
  check_core.py --tt FRAME ...        the same through the Tiny Tapeout wrapper's pins (src/project.v)
  check_core.py --gates FRAME ...     the same on a hardened netlist (make check_gates)
"""
import pathlib, subprocess, sys
import numpy as np
here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / "model"))
import fancy

top = sys.argv[1] in ("--top", "--tt", "--gates")
frames = sorted(int(f) for f in sys.argv[2 if top else 1:])
# One output file per kind of run, so two kinds can run at the same time (the gate-level one takes most of an hour).
raw = here / "build" / (sys.argv[1].lstrip("-") + ".raw" if top else "core.raw")
bench = here / "build" / ("obj_gates/Vtt_um_pettit_flying_prisms_fancy" if sys.argv[1] == "--gates" else "obj_tt/Vtt_um_pettit_flying_prisms_fancy" if sys.argv[1] == "--tt" else "obj_top/Vfp_top" if top else "obj_core/Vfp_core")
subprocess.run([str(bench), str(raw)] + [str(f) for f in frames], check=True)
data = np.fromfile(raw, np.uint8).reshape(len(frames), fancy.H, fancy.W).astype(np.int32)
bad = 0
for i, f in enumerate(frames):
    s = fancy.sequence_setup(f)
    levels = fancy.render(f)
    want = (levels[..., 0] << 4) | (levels[..., 1] << 2) | levels[..., 2]
    wrong = data[i] != want
    bad += int(wrong.sum())
    what = ("ray approaching" if s["ray_level"] == 0 and s["ray_head"] else f"light age {s['age']}") + (", starburst" if s["particles_on"] else "") + (", shooting star" * ((s["star_a_age"] != 63) + (s["star_b_age"] != 63)))
    print(f"frame {f} ({what}): {int(wrong.sum())} mismatching pixels")
    if wrong.any():
        y, x = np.argwhere(wrong)[0]; print(f"   first at x={x} y={y} rtl={data[i][y, x]:06b} model={want[y, x]:06b}")
print("PASS: the chip's picture matches the model on every pixel" if bad == 0 else f"FAIL: {bad} mismatching pixels")
sys.exit(bad != 0)

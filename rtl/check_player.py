#!/usr/bin/env python3
"""The player's programs through the wrapper's pins, with the flash model on them, against the model.

Program 1 (a picture from the flash behind the prisms) is run from reset in fast-clock mode with
the flash's answers 0, 1 and 2 fast clocks late, and whole frames are compared with the model
drawing the same picture as its backdrop.  The first frames are left out: the flash is given
2.6 ms after reset before the chip talks to it, and the program starts with the frame after.
"""
import os
import pathlib
import subprocess
import sys
import numpy as np

here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / "model"))
import fancy
import flash_image

build = here / "build"
data, backdrop = flash_image.image()
(build / "flash.hex").write_text("".join(f"{b:02x}\n" for b in data))
frames = [2, 31, 68]
bad = 0
for delay in (0, 1, 2):
    raw = build / f"player_{delay}.raw"
    env = dict(os.environ, FP_DOUBLE="1", FP_PROGRAM="1", FP_FLASH=str(build / "flash.hex"), FP_DELAY=str(delay))
    run = subprocess.run([str(build / "obj_player" / "Vfp_player_tb"), str(raw)] + [str(f) for f in frames], env=env, capture_output=True, text=True)
    print(f"flash answers {delay} fast clocks late: {run.stdout.strip()}")
    bad += run.returncode != 0
    got = np.fromfile(raw, np.uint8).reshape(len(frames), fancy.H, fancy.W).astype(np.int32)
    for i, f in enumerate(frames):
        levels = fancy.render(f, backdrop=backdrop)
        want = (levels[..., 0] << 4) | (levels[..., 1] << 2) | levels[..., 2]
        wrong = int((got[i] != want).sum())
        print(f"   frame {f}: {wrong} mismatching pixels")
        if wrong:
            y, x = np.argwhere(got[i] != want)[0]
            print(f"      first at x={x} y={y}: chip {got[i][y, x]:06b}, model {want[y, x]:06b}")
        bad += wrong
print("PASS: the picture from the flash matches the model on every pixel" if bad == 0 else "FAIL")
sys.exit(bad != 0)

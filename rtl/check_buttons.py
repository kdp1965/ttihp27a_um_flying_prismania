#!/usr/bin/env python3
"""The two buttons, through fp_top's pins (or, with --tt, the Tiny Tapeout wrapper's ui_in).

  freeze:    held down over ten frames, the picture must stand still and then carry on from
             where it stopped;
  starburst: pressed for one frame early on, the next hit must be a starburst, pixel for pixel
             as the model draws it with the same press.
"""
import pathlib, subprocess, sys
import numpy as np
here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / "model"))
import prismania

def pins(options, frames):
    kind = "gates" if "--gates" in sys.argv else "tt" if "--tt" in sys.argv else "top"
    raw = here / "build" / f"buttons_{kind}.raw"            # one per kind of run, so two can run at once
    bench = here / "build" / ("obj_gates/Vtt_um_flying_prismania" if "--gates" in sys.argv else
                              "obj_tt/Vtt_um_flying_prismania" if "--tt" in sys.argv else "obj_top/Vfp_top")
    subprocess.run([str(bench), str(raw)] + options + [str(f) for f in frames], check=True, stdout=subprocess.DEVNULL)
    return np.fromfile(raw, np.uint8).reshape(len(frames), prismania.H, prismania.W).astype(np.int32)

def packed(levels):
    return (levels[..., 0] << 4) | (levels[..., 1] << 2) | levels[..., 2]

bad = 0
# Freeze during raster frames 40..49: frames 40..50 all show the animation's frame 40, frame 51 its frame 41.
got = pins(["freeze=40:50"], [39, 40, 45, 50, 51, 60])
for picture, raster, animation in zip(got, [39, 40, 45, 50, 51, 60], [39, 40, 40, 40, 41, 50]):
    wrong = int((picture != packed(prismania.render(animation))).sum())
    bad += wrong
    print(f"freeze: raster frame {raster} shows animation frame {animation}: {wrong} mismatching pixels")

# Starburst button down during frame 5: the model, given the same press, says what follows.
machine, setups = prismania.Sequencer(), []
for n in range(260):
    setups.append(prismania.sequencer_outputs(machine.s, n))
    machine.tick(n, int(n == 5))
hit = next(n for n in range(1, 260) if setups[n]["particles_on"] and setups[n]["spark_on"] and not setups[n - 1]["spark_on"])
frames = [hit + 2, hit + 15, hit + 40]
got = pins(["burst=5:6"], frames)
for picture, n in zip(got, frames):
    wrong = int((picture != packed(prismania.render(n, setups[n]))).sum())
    bad += wrong
    print(f"starburst button: frame {n} ({n - hit} frames after the asked-for starburst hits): {wrong} mismatching pixels")
plain = [n for n in range(1, 260) if prismania.sequence_setup(n)["particles_on"] and prismania.sequence_setup(n)["spark_on"]]
print(f"(without the press, there is {'a' if plain else 'no'} starburst in the first 260 frames; with it, one hits at frame {hit})")
print("PASS: both buttons behave as the model says" if bad == 0 else f"FAIL: {bad} mismatching pixels")
sys.exit(bad != 0)

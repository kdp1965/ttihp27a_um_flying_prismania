#!/usr/bin/env python3
"""The player's programs through the wrapper's pins, with the flash model on them, against the model.

Program 1 (a picture from the flash behind the prisms) is run from reset, from the fast clock, with
the flash's answers 0, 1 and 2 fast clocks late, and whole frames are compared with the model
drawing the same picture as its backdrop.  The first frames are left out: the flash is given
2.6 ms after reset before the chip talks to it, and the program starts with the frame after.

With --gates the same programs run on a hardened netlist (make check_player_gates NETLIST=...):
the flow's final netlist with plain models of its cells, no delays.  That simulation is several
times slower, so it compares fewer frames: one flash delay for program 1, and the frames of the
first event of programs 2 and 3.
"""
import os
import pathlib
import subprocess
import sys
import numpy as np

here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / "model"))
import prismania
import flash_image

build = here / "build"
gates = "--gates" in sys.argv
simulation = str(build / ("obj_player_gates" if gates else "obj_player") / "Vfp_player_tb")
raws = build / ("raw_gates" if gates else "raw")           # each kind of run keeps its own frames: the two can run at once
raws.mkdir(parents=True, exist_ok=True)
data, backdrop = flash_image.image()
(build / "flash.hex").write_text("".join(f"{b:02x}\n" for b in data))
frames = [2, 31, 68]
bad = 0
for delay in ((1,) if gates else (0, 1, 2)):
    raw = raws / f"player_{delay}.raw"
    env = dict(os.environ, FP_PROGRAM="1", FP_FLASH=str(build / "flash.hex"), FP_DELAY=str(delay))
    run = subprocess.run([simulation, str(raw)] + [str(f) for f in frames], env=env, capture_output=True, text=True)
    print(f"flash answers {delay} fast clocks late: {run.stdout.strip()}")
    bad += run.returncode != 0
    got = np.fromfile(raw, np.uint8).reshape(len(frames), prismania.H, prismania.W).astype(np.int32)
    for i, f in enumerate(frames):
        levels = prismania.render(f, backdrop=backdrop)
        want = (levels[..., 0] << 4) | (levels[..., 1] << 2) | levels[..., 2]
        wrong = int((got[i] != want).sum())
        print(f"   frame {f}: {wrong} mismatching pixels")
        if wrong:
            y, x = np.argwhere(got[i] != want)[0]
            print(f"      first at x={x} y={y}: chip {got[i][y, x]:06b}, model {want[y, x]:06b}")
        bad += wrong

# Program 2: the directed show.  The model's sequencer follows the same script, and the scene of
# frame f is the one script frame f - 1 names: the city, a fade to black from frame 488, Paris
# from frame 512, and from frame 1024 the next round.  The frames: the city coming up, the first
# rocket on its way, its hit and its starburst; then the city going down, Paris coming up with
# two shooting stars at half speed, two frames of Paris running, and the second round's start.
blocks2, setups = flash_image.fireworks()
frames = [2, 12, 158, 166, 186] if gates else [2, 12, 158, 166, 186, 498, 528, 560, 561, 1026]
raw = raws / "player_directed.raw"
env = dict(os.environ, FP_PROGRAM="2", FP_FLASH=str(build / "flash.hex"), FP_DELAY="1")
run = subprocess.run([simulation, str(raw)] + [str(f) for f in frames], env=env, capture_output=True, text=True)
print(f"program 2, the directed show: {run.stdout.strip()}")
bad += run.returncode != 0
got = np.fromfile(raw, np.uint8).reshape(len(frames), prismania.H, prismania.W).astype(np.int32)
for i, f in enumerate(frames):
    s = setups[f]
    picture, colors = flash_image.scene_at(f - 1)
    dark = bool(blocks2[f - 1][1] & 4)                      # the events' light is left out
    levels = prismania.render(f, setup=s, backdrop=flash_image.scene_colors(picture, colors), planes_off=True, light_off=dark)
    want = (levels[..., 0] << 4) | (levels[..., 1] << 2) | levels[..., 2]
    wrong = int((got[i] != want).sum())
    what = "events unseen" if dark else "starburst" if s["burst_level"] < 12 else "ray approaching" if s["ray_head"] else f"light age {s['age']}"
    stars = (s["star_a_age"] != 63) + (s["star_b_age"] != 63)
    print(f"   frame {f} ({what}, {stars} shooting stars, picture {picture} in colors {colors}): {wrong} mismatching pixels")
    if wrong:
        y, x = np.argwhere(got[i] != want)[0]
        print(f"      first at x={x} y={y}: chip {got[i][y, x]:06b}, model {want[y, x]:06b}")
    bad += wrong

# Program 3: the tunnel.
blocks, setups = flash_image.tunnel_show()
memory = flash_image.tunnel_memory()
frames = [2, 20, 60, 100, 140] if gates else [2, 20, 30, 60, 100, 140, 180]
raw = raws / "player_tunnel.raw"
env = dict(os.environ, FP_PROGRAM="3", FP_FLASH=str(build / "flash.hex"), FP_DELAY="1")
run = subprocess.run([simulation, str(raw)] + [str(f) for f in frames], env=env, capture_output=True, text=True)
print(f"program 3, the tunnel: {run.stdout.strip()}")
bad += run.returncode != 0
got = np.fromfile(raw, np.uint8).reshape(len(frames), prismania.H, prismania.W).astype(np.int32)
for i, f in enumerate(frames):
    s = setups[f]
    levels = prismania.render(f, setup=s, backdrop=prismania.tunnel_backdrop(f, s, setups[f - 1], memory, turn=blocks[f - 1][4], bolt=blocks[f - 1][5]), planes_off=True)
    want = (levels[..., 0] << 4) | (levels[..., 1] << 2) | levels[..., 2]
    wrong = int((got[i] != want).sum())
    print(f"   frame {f} (light age {s['age']}, axis at {s['center_x']},{s['center_y']}, turned {blocks[f - 1][4]}, bolts {'in flight' if blocks[f - 1][5] else 'none'}): {wrong} mismatching pixels")
    if wrong:
        y, x = np.argwhere(got[i] != want)[0]
        print(f"      first at x={x} y={y}: chip {got[i][y, x]:06b}, model {want[y, x]:06b}")
    bad += wrong

# Program 4: the same flight, down the wall of twice the detail in four colors, and with no bolts
# in its script.
blocks, setups = flash_image.tunnel_show(bolts=False)
memory = flash_image.fine_tunnel_memory()
frames = [2, 20, 100] if gates else [2, 20, 60, 100, 180]
raw = raws / "player_fine_tunnel.raw"
env = dict(os.environ, FP_PROGRAM="4", FP_FLASH=str(build / "flash.hex"), FP_DELAY="1")
run = subprocess.run([simulation, str(raw)] + [str(f) for f in frames], env=env, capture_output=True, text=True)
print(f"program 4, the tunnel with the finer wall: {run.stdout.strip()}")
bad += run.returncode != 0
got = np.fromfile(raw, np.uint8).reshape(len(frames), prismania.H, prismania.W).astype(np.int32)
for i, f in enumerate(frames):
    s = setups[f]
    levels = prismania.render(f, setup=s, backdrop=prismania.tunnel_backdrop(f, s, setups[f - 1], memory, turn=blocks[f - 1][4], bolt=blocks[f - 1][5], fine=True), planes_off=True)
    want = (levels[..., 0] << 4) | (levels[..., 1] << 2) | levels[..., 2]
    wrong = int((got[i] != want).sum())
    print(f"   frame {f} (light age {s['age']}, axis at {s['center_x']},{s['center_y']}, turned {blocks[f - 1][4]}, bolts {'in flight' if blocks[f - 1][5] else 'none'}): {wrong} mismatching pixels")
    if wrong:
        y, x = np.argwhere(got[i] != want)[0]
        print(f"      first at x={x} y={y}: chip {got[i][y, x]:06b}, model {want[y, x]:06b}")
    bad += wrong

# Program 5: sprites in place of the prisms (flying pigs), over the chip's own sky.  Its script
# leaves the events' light out and sends shooting stars.
memory = flash_image.pig_memory()
blocks, setups = flash_image.pig_show()
frames = [2, 45, 100] if gates else [2, 3, 45, 100, 110, 200, 290]
raw = raws / "player_sprites.raw"
env = dict(os.environ, FP_PROGRAM="5", FP_FLASH=str(build / "flash.hex"), FP_DELAY="1")
run = subprocess.run([simulation, str(raw)] + [str(f) for f in frames], env=env, capture_output=True, text=True)
print(f"program 5, sprites in place of the prisms: {run.stdout.strip()}")
bad += run.returncode != 0
got = np.fromfile(raw, np.uint8).reshape(len(frames), prismania.H, prismania.W).astype(np.int32)
for i, f in enumerate(frames):
    s = setups[f]
    levels = prismania.render(f, setup=s, sprites=memory, light_off=True)
    want = (levels[..., 0] << 4) | (levels[..., 1] << 2) | levels[..., 2]
    wrong = int((got[i] != want).sum())
    stars = (s["star_a_age"] != 63) + (s["star_b_age"] != 63)
    print(f"   frame {f} ({stars} shooting stars): {wrong} mismatching pixels")
    if wrong:
        y, x = np.argwhere(got[i] != want)[0]
        print(f"      first at x={x} y={y}: chip {got[i][y, x]:06b}, model {want[y, x]:06b}")
    bad += wrong
# Program 6: bodies between the wings again, with its own megabyte (another four, another
# shower, and a picture behind the birds).  Program 7: the galaxy, the tunnel's lookup slid by
# its script, seen from a slant, with the sky showing through.  Its frames: a ray flying in (20),
# the frame it arrives and is swallowed, the script leaving the light out from there (32, 33),
# the galaxy alone (160), the ray of the event that is shown (350), its starburst (420), and
# two later ones (700, a ray again; 1100, a swallowed event's light left out).
#
# Program 7's megabyte holds four galaxies, and the pins ui_in[7:6] at reset choose: each is
# run with its two pins held, as switches would hold them.
import player_expected
for program, galaxy, name, some, more in (
        (6, 0, "the second flock", [2, 45, 100], [3, 110, 200, 290]),
        (7, 0, f"galaxy 0, {flash_image.GALAXY_NAMES[0]}", [2, 20, 32, 160], [3, 33, 350, 420, 700, 1100]),
        (7, 1, f"galaxy 1, {flash_image.GALAXY_NAMES[1]}", [2, 34], [160, 350, 420]),
        (7, 2, f"galaxy 2, {flash_image.GALAXY_NAMES[2]}", [2, 34], [160, 420]),
        (7, 3, f"galaxy 3, {flash_image.GALAXY_NAMES[3]}", [2, 34], [160, 350, 420])):
    frames = sorted(some if gates else some + more)
    raw = raws / f"player_{program}_{galaxy}.raw"
    env = dict(os.environ, FP_PROGRAM=str(program), FP_GALAXY=str(galaxy), FP_FLASH=str(build / "flash.hex"), FP_DELAY="1")
    run = subprocess.run([simulation, str(raw)] + [str(f) for f in frames], env=env, capture_output=True, text=True)
    print(f"program {program}, {name}: {run.stdout.strip()}")
    bad += run.returncode != 0
    got = np.fromfile(raw, np.uint8).reshape(len(frames), prismania.H, prismania.W).astype(np.int32)
    for i, f in enumerate(frames):
        bad += player_expected.compare(got[i], program, f, version=galaxy)

# The starburst button in program 7 is not one: held down from reset, the galaxy plays as if it
# were untouched.  The frame to look at is one where a starburst would show.  The galaxy's first
# event is a spray (144 to 175 frames; a starburst takes 176 to 207), so while the second event's
# ray flies in, a chip that had taken the button would still be in its first event, with no ray.
blocks, setups = flash_image.galaxy_show(0)
pressed = prismania.Sequencer()
pressed_setups = []
for k in range(400):
    pressed_setups.append(prismania.sequencer_outputs(pressed.s, k))
    pressed.tick(k % prismania.PERIOD, 1, script=(blocks[k][0], (blocks[k][2], blocks[k][3])))
ray_flies = lambda s: s["ray_level"] == 0 and s["ray_head"] != 0
second_ray = next(n for n in range(100, 400) if ray_flies(setups[n]) and not ray_flies(setups[n - 1])) + 12
assert ray_flies(setups[second_ray]) and not ray_flies(pressed_setups[second_ray]), "the frame chosen would not show a button taken"
frames = [2, second_ray]
raw = raws / "player_7_button.raw"
env = dict(os.environ, FP_PROGRAM="7", FP_FLASH=str(build / "flash.hex"), FP_DELAY="1")
run = subprocess.run([simulation, str(raw), "burst=-1:400"] + [str(f) for f in frames], env=env, capture_output=True, text=True)
print(f"program 7 with the starburst button held down from reset: {run.stdout.strip()}")
bad += run.returncode != 0
got = np.fromfile(raw, np.uint8).reshape(len(frames), prismania.H, prismania.W).astype(np.int32)
for i, f in enumerate(frames):
    bad += player_expected.compare(got[i], 7, f, version=0, label="button held, ")

# Program 0 alone, with the flash there: the chip finds the image and asks nothing more of it,
# whatever the galaxy's pins say (ui_in[7:6] high here).  And the starburst button, held down from
# reset, is the button: every hit is a starburst, as the model draws them when it is asked for one
# at every frame.
machine, button_setups = prismania.Sequencer(), []
for n in range(260):
    button_setups.append(prismania.sequencer_outputs(machine.s, n))
    machine.tick(n, 1)
hit = next(n for n in range(1, 260) if button_setups[n]["particles_on"] and button_setups[n]["spark_on"] and not button_setups[n - 1]["spark_on"])
frames = [2, hit + 15]
raw = raws / "player_0_alone.raw"
env = dict(os.environ, FP_PROGRAM="0", FP_GALAXY="3", FP_FLASH=str(build / "flash.hex"), FP_DELAY="1")
run = subprocess.run([simulation, str(raw), "burst=-1:400"] + [str(f) for f in frames], env=env, capture_output=True, text=True)
print(f"program 0 alone, with ui_in[7:6] high and the starburst button held down from reset: {run.stdout.strip()}")
bad += run.returncode != 0
got = np.fromfile(raw, np.uint8).reshape(len(frames), prismania.H, prismania.W).astype(np.int32)
for i, n in enumerate(frames):
    levels = prismania.render(n, button_setups[n])
    wrong = int((got[i] != ((levels[..., 0] << 4) | (levels[..., 1] << 2) | levels[..., 2])).sum())
    bad += wrong
    print(f"  frame {n}{f' ({n - hit} frames after the first hit, a starburst)' if n > hit else ''}: {wrong} mismatching pixels")

print("PASS: the programs from the flash match the model on every pixel" if bad == 0 else "FAIL")
sys.exit(bad != 0)

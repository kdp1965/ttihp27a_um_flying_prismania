#!/usr/bin/env python3
"""Split the generated tables into the header files the modules in ../src include.

gen_tables.py writes every table and helper function into one file, build/fp_tables_all.vh.
This script sorts them into headers by who uses them:

  - what several modules share goes into a header named for what it is
    (fp_signed.vh, fp_levels.vh, fp_hash.vh, fp_colors.vh);
  - what one module alone uses goes into that module's own header (fp_impact_tables.vh, ...);
  - what nothing uses is left out.

Headers do not include each other; every module lists the ones it needs, shared ones first.
The script checks that each module's `include lines are exactly those, and with --fix-includes
rewrites them.
"""
import pathlib
import re
import sys
import textwrap

here = pathlib.Path(__file__).resolve().parent
src = here.parent / "src"

# ---------------------------------------------------------------- the items of the big file
# An item is a function or a localparam, with the comment lines directly above it.
items, pending = [], []
lines = (here / "build" / "fp_tables_all.vh").read_text().split("\n")
i = 0
while i < len(lines):
    line = lines[i]
    m = re.match(r"function\s+automatic\s+(?:signed\s+)?(?:\[[^\]]+\]\s*)?(\w+)\s*\(", line)
    if m:
        j = i
        while lines[j].strip() != "endfunction":
            j += 1
        items.append((m.group(1), "\n".join(pending + lines[i:j + 1]), "function"))
        pending, i = [], j + 1
        continue
    m = re.match(r"localparam\s+(?:signed\s+)?(?:\[[^\]]+\]\s*)?(\w+)\s*=", line)
    if m:
        items.append((m.group(1), "\n".join(pending + [line]), "localparam"))
        pending = []
    elif line.startswith("//") and "Generated" not in line:
        pending.append(line)
    else:
        pending = []
    i += 1
bodies = {name: body for name, body, _ in items}
kinds = {name: kind for name, _, kind in items}


def needed(text):
    """Names of the items 'text' uses, and what those use in turn."""
    used, frontier = set(), [text]
    while frontier:
        chunk = frontier.pop()
        for name in bodies:
            if name not in used and re.search(r"\b" + name + r"\b", chunk):
                used.add(name)
                frontier.append(bodies[name])
    return used


# ---------------------------------------------------------------- who uses what
INCLUDE = re.compile(r'^[ \t]*`include "(fp_\w+\.vh)"[ \t]*\n', re.M)
modules = {}                                # file name -> the items it needs
for path in sorted(src.glob("*.v")):
    text = path.read_text()
    if INCLUDE.search(text):
        # Only the code counts: a comment may well mention a table's name in passing.
        code = re.sub(r"/\*.*?\*/", "", INCLUDE.sub("", text), flags=re.S)
        code = re.sub(r"//[^\n]*", "", code)
        modules[path.name] = needed(code)
users = {}
for module, names in modules.items():
    for name in names:
        users.setdefault(name, set()).add(module)

# ---------------------------------------------------------------- which header each item goes to
SHARED = [                                  # (header, pattern of the names it holds), in include order
    ("fp_signed.vh", r"s32|sx\d+"),
    ("fp_levels.vh", r"OFF|add_levels|brighter|channel_at_level|at_level"),
    ("fp_hash.vh",   r"hash_round|hash16"),
    ("fp_colors.vh", r"C_[0-9A-F]{6}|spectrum"),
]
TITLES = {
    "fp_signed.vh": """Signed numbers.

Every signed value in this design is exactly 32 bits wide.  Registers and ports that hold a
signed number carry it as plain bits (two's complement), and one of the functions below widens
it where it is used.  The width is not needed for the numbers' sake; it is what every simulator
agrees on.  Some, the VGA Playground's among them, get sign extension and arithmetic shifts
wrong at other widths.  Synthesis drops the unused upper bits.""",
    "fp_levels.vh": """Brightness levels.

Light is dimmed in steps, not multiplied: a 4-bit level, 0 = full brightness, each step about
0.71 times the one before (two steps are one right shift, an odd step is three quarters of
that), and 12 or more is off.  Dimming twice is adding levels; of two lights the lower level is
the brighter.""",
    "fp_hash.vh": """A 16-bit hash made of gates alone (three rounds of AND and XOR on rotated copies), used
wherever the picture needs something that looks random but is the same on every frame: which
spark is lit, which lattice cell holds a star.""",
    "fp_colors.vh": """The colors, as {red[5:0], green[5:0], blue[5:0]}.  A name is the 24-bit color it was taken
from in the reference page (C_88BDFF is #88BDFF).""",
    "fp_bird_plane_tables.vh": "Tables of fp_bird_plane.v: the prisms' tilt and sway, the wing's poses and shades, the pyramid's face colors.",
    "fp_frame_tables.vh": "Tables of fp_frame.v: the ordered-dither thresholds that take 6 bits a channel to 2.",
    "fp_impact_tables.vh": "Tables of fp_impact.v: logarithms, and the brightness curves of the ray, the spray, the glows, the spokes and the sparks.",
    "fp_polar_tables.vh": "Tables of fp_polar.v: the CORDIC's angle constants.",
    "fp_sequencer_tables.vh": "Tables of fp_sequencer.v: how each part of the light changes with the age of the event, one entry per frame.",
    "fp_sky_tables.vh": "The table of fp_sky.v: the sky's blue and red on a grid of 16-pixel cells.",
    "fp_stars_tables.vh": "Tables of fp_stars.v: the stars' brightness, arms and tint.",
    "fp_streak_tables.vh": "Tables of fp_streak.v: the brightness along and across a shooting star's trail.",
}
header_of = {}
for name in bodies:
    if name not in users:
        continue                            # nothing uses it
    for header, pattern in SHARED:
        if re.fullmatch(pattern, name):
            header_of[name] = header
            break
    else:
        assert len(users[name]) == 1, f"{name} is used by {sorted(users[name])}: add it to a shared header"
        header_of[name] = next(iter(users[name])).replace(".v", "_tables.vh")

# ---------------------------------------------------------------- write the headers
order = [header for header, _ in SHARED]
written = sorted(set(header_of.values()), key=lambda h: (order.index(h) if h in order else len(order), h))
for old in src.glob("fp_*.vh"):
    if old.name not in written:
        old.unlink()
for header in written:
    names = [name for name, _, _ in items if header_of.get(name) == header]
    title = "\n".join(textwrap.fill(line, 96) if len(line) > 96 else line for line in TITLES[header].split("\n"))
    text = ["// " + line if line else "//" for line in title.split("\n")]
    text += ["//", "// Generated by rtl/gen_tables.py and rtl/split_tables.py from model/prismania.py.  Do not edit.", ""]
    last_kind = None
    for name in names:
        body = bodies[name]
        # A blank line between items, except inside a run of one-line localparams.
        if last_kind is not None and not (last_kind == "localparam" == kinds[name] and "\n" not in body):
            text.append("")
        text.append(body)
        last_kind = kinds[name]
    (src / header).write_text("\n".join(text) + "\n")
    print(f"{header:26s} {len(names):3d} items, {sum(bodies[n].count(chr(10)) + 1 for n in names):5d} lines")

# ---------------------------------------------------------------- the modules' include lines
wrong = 0
for module, names in modules.items():
    want = sorted({header_of[name] for name in names}, key=written.index)
    path = src / module
    text = path.read_text()
    have = INCLUDE.findall(text)
    if have == want:
        continue
    if "--fix-includes" not in sys.argv:
        print(f"{module}: includes {have}, needs {want}")
        wrong += 1
        continue
    first = INCLUDE.search(text)
    indent = re.match(r"[ \t]*", first.group(0)).group(0)
    block = "".join(f'{indent}`include "{header}"\n' for header in want)
    text = text[:first.start()] + block + INCLUDE.sub("", text[first.start():])
    path.write_text(text)
    print(f"{module}: includes rewritten: {want}")
if wrong:
    sys.exit("the include lines above are out of date: run split_tables.py --fix-includes")

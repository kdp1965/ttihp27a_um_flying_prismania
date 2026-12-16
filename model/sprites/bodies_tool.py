#!/usr/bin/env python3
"""Work on the birds' bodies (bodies.txt): look at them, edit them as pictures, mirror one.

    bodies_tool.py --sheet bodies6 ...   the same on program 6's bodies (bodies6.txt); without it,
                                         program 5's (bodies.txt).  It goes before the command.

    bodies_tool.py preview [OUT.png]     the four bodies side by side, ten times enlarged, on gray checks where
                                         nothing is, as a drawing program shows see-through (default:
                                         out/bodies.png in the project, or out/<sheet>.png)
    bodies_tool.py export DIR            each body as DIR/body0.png .. body3.png: 32 x 32 pixels in the
                                         palette's colors, see-through where nothing is, for a drawing program
    bodies_tool.py import DIR            the other way: read DIR/body0.png .. body3.png back into bodies.txt.
                                         A pixel more than half see-through is "nothing here"; any other
                                         becomes the nearest of the fifteen colors.  Black is one of them
                                         (color 5), so a picture's background must be see-through, not
                                         black: a black pixel is painted black.  A body with no file there
                                         is left as it is.
    bodies_tool.py mirror FROM TO        make body TO the mirror image of body FROM (0..3)
    bodies_tool.py check                 read bodies.txt and say what is in it, and how much of each body lies
                                         where a neighbor's body cuts it at times (see 'safe')
    bodies_tool.py palette [OUT.gpl]     write the colors as a GIMP palette (default: bodies.gpl beside this
                                         file): each as the screen shows it, which is not quite the PICO-8 color.
                                         The pins have four levels a channel, and the chip's dither mixes two of
                                         them over a 4 x 4 pattern; the palette's color is that pattern's mean.
                                         Sixteen entries, so that an entry's place is its color's number; entry 0
                                         is black like entry 5 and comes back as color 5.  "Nothing here" is not
                                         a color of the palette: it is the picture's see-through (alpha).  A
                                         picture turned to indexed color with this palette comes back through
                                         'import' as the same numbers.
    bodies_tool.py safe [OUT.png]        work out, from the model's flock, which texels of each body are always
                                         shown, and write that to safe_area.txt (a minute).  Where the birds wear
                                         bodies, a pixel goes first to the bird whose body square covers it, so a
                                         body is whole wherever no other body of its plane is in the way; where
                                         two birds of a plane fly so close that their body squares would overlap,
                                         the squares are cut back to a line between them, and a body's texels
                                         beyond that line go missing when the bird sways that way.  The file
                                         changes only if the flock does.

bodies.txt is 32 rows of 32 characters a body ('.' and the digits 1..9, a..f), which is as easy to edit
in a text editor.  Its comment lines are kept by import and mirror.
"""
import pathlib, sys
import numpy as np

here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent))
import fancy, flash_image

KINDS = flash_image.SPRITE_KINDS
SHEET = "bodies"                    # which file: bodies.txt (program 5); --sheet bodies6 for program 6's
if len(sys.argv) > 2 and sys.argv[1] == "--sheet":
    SHEET = sys.argv[2]
    del sys.argv[1:3]
FILE = here / f"{SHEET}.txt"
SHOWN = (fancy.SPRITE_PALETTE * 255 // 63).astype(np.uint8)        # the colors as a screen's 0..255


def write(bodies):
    """Put four bodies back into bodies.txt, keeping every comment line where it is."""
    lines, out, body, row = FILE.read_text().splitlines(), [], 0, 0
    for line in lines:
        if line.startswith("#") or not line.strip():
            out.append(line)
            continue
        out.append("".join(KINDS[v] for v in bodies[body][row]))
        row += 1
        if row == 32:
            body, row = body + 1, 0
    FILE.write_text("\n".join(out) + "\n")


SAFE = here / "safe_area.txt"
flash_hex = [None, "1d2b53", "7e2553", "008751", "ab5236", "000000", "c2c3c7", "fff1e8",       # the PICO-8 palette itself, but for 5:
             "ff004d", "ffa300", "ffec27", "00e436", "29adff", "83769c", "ff77a8", "ffccaa"]       # black, where PICO-8 has a dark gray (#5f574f)


def nearest_color(rgb):
    """The number, 1..15, of the color nearest each pixel of rgb (..., 3) on a screen's 0..255.
    Never 0: "nothing here" is not a color (its black is color 5's)."""
    apart = ((np.asarray(rgb, dtype=np.int32)[..., None, :] - SHOWN[1:].astype(np.int32)) ** 2).sum(axis=-1)
    return 1 + np.argmin(apart, axis=-1)


def always_shown(step=2):
    """For each of the four bodies, the texels that are on the screen in every frame, on every bird
    that wears the body: 4 x 32 x 32, True where always shown.

    The model's own first stage says which bird has each pixel and where the pixel is in that bird's
    space, sway and tilt and body square and all; this looks at every 'step'th frame of the flock's 2,048."""
    shown = np.ones((len(fancy.BIRDS), 32, 32), dtype=bool)
    for frame in range(0, fancy.PERIOD, step):
        for speed in (2, 3):                                        # the planes that wear bodies
            hit, u, v, _, _, _, which = fancy.bird_space(speed, frame, bodies=True)
            u, v = ((u + 256) & 511) - 256, ((v + 256) & 511) - 256
            there = hit & (u >= -64) & (u < 64) & (v >= -64) & (v < 64)
            seen = np.zeros_like(shown)
            seen[which[there], (v[there] + 64) >> 2, (u[there] + 64) >> 2] = True
            for index, b in enumerate(fancy.BIRDS):
                if b["speed"] == speed:
                    shown[index] &= seen[index]
    wearers = [[i for i, b in enumerate(fancy.BIRDS) if b["speed"] in (2, 3) and i & 3 == body] for body in range(4)]
    return np.array([np.logical_and.reduce([shown[i] for i in birds]) for birds in wearers]), wearers


def read_safe():
    """safe_area.txt as 4 x 32 x 32 booleans, or None if it has not been made."""
    if not SAFE.exists():
        return None
    rows = [line for line in SAFE.read_text().splitlines() if line and not line.startswith("#")]
    assert len(rows) == 128 and all(len(r) == 32 for r in rows), "safe_area.txt: four masks of 32 rows of 32"
    return np.array([[c == "+" for c in row] for row in rows]).reshape(4, 32, 32)


def main():
    command = sys.argv[1] if len(sys.argv) > 1 else "check"
    bodies = flash_image.sprite_sheet(SHEET)
    from PIL import Image
    if command == "palette":
        out = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else here / "bodies.gpl"
        names = ["black too: it is color 5 (nothing here is see-through, not a color)", "dark blue", "dark purple", "dark green", "brown", "black", "light gray", "white",
                 "red", "orange", "yellow", "green", "blue", "lavender", "pink", "peach"]
        lines = ["GIMP Palette", "Name: Flying Prisms bodies, as displayed", "Columns: 8",
                 "# The fifteen colors of the birds' bodies as the chip shows them on a VGA monitor: the PICO-8",
                 "# palette, but for 5, which is black here (PICO-8 has a dark gray there, #5f574f, and no black to",
                 "# paint with).  The chip holds each color at six bits a channel; the pins have two bits a channel,",
                 "# and an ordered 4 x 4 dither mixes the two nearest of the four levels (0, 85, 170, 255).  Each",
                 "# entry is the mean of that pattern, which is what the eye sees.",
                 "#",
                 "# Sixteen entries, so that an entry's place is its color's number.  Entry 0 is black, the same as",
                 "# entry 5, and bodies_tool.py import reads either as color 5.  Texel 0, \"nothing here\" (the wings",
                 "# and the sky show), is not a color: it is where the picture is see-through (its alpha), so erase",
                 "# for it.  Made by  bodies_tool.py palette  from model/fancy.py.",
                 "#"]
        nominal = fancy.SPRITE_PALETTE * 255 // 63
        colors, notes = [], []
        for n in range(16):
            levels = fancy.dither_rgb222(np.broadcast_to(fancy.SPRITE_PALETTE[n], (fancy.H, fancy.W, 3)).copy())[:4, :4].reshape(16, 3)
            r, g, b = (int(round(v)) for v in levels.mean(axis=0) * 85)
            mix = " ".join("/".join(str(85 * v) for v in sorted(set(levels[:, c].tolist()))) for c in range(3))
            colors.append(f"{r:3d} {g:3d} {b:3d}\t{n:2d} {KINDS[n]} {names[n]}")
            notes.append(f"#   {n:2d}  meant as #{flash_hex[n] or '000000'}  held as #{''.join('%02x' % int(v) for v in nominal[n])}  shown as #{r:02x}{g:02x}{b:02x}  (red, green, blue levels: {mix})")
            assert nearest_color(np.array([r, g, b])) == (n or 5), f"color {n} as displayed is nearer another color"
        lines += notes + ["#"] + colors                     # every comment before the first color: some readers want that
        out.write_text("\n".join(lines) + "\n")
        print("palette written to", out)
        return
    if command == "safe":
        safe, wearers = always_shown()
        text = ("# Which texels of each body are always shown ('+') and which are cut off at times ('.'), where two birds\n"
                "# of a plane fly so close that their body squares meet (fancy.body_squares).\n"
                "# Made by  bodies_tool.py safe  from the model's flock; it is the same for bodies.txt and bodies6.txt,\n"
                "# since a body is worn by the birds whose number's low two bits are the body's.\n")
        for body in range(4):
            rows = np.flatnonzero(safe[body].any(axis=1))
            text += f"#\n# Body {body}, worn by birds {', '.join(map(str, wearers[body]))}: rows {rows[0]} to {rows[-1]} are shown in full or in part\n"
            text += "\n".join("".join("+" if s else "." for s in row) for row in safe[body]) + "\n\n"
        SAFE.write_text(text.rstrip("\n") + "\n")
        print("written:", SAFE)
        out = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else here.parent.parent / "out" / "safe_area.png"
        out.parent.mkdir(parents=True, exist_ok=True)
        picture = np.zeros((32, 4 * 32 + 6, 3), np.uint8) + 60
        for n in range(4):
            picture[:, n * 34:n * 34 + 32] = np.where(safe[n][..., None], (200, 200, 200), (40, 20, 20))
        Image.fromarray(picture).resize((picture.shape[1] * 10, 320), Image.NEAREST).save(out)
        print("picture written to", out)
    if command == "preview":
        out = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else here.parent.parent / "out" / f"{SHEET}.png"
        out.parent.mkdir(parents=True, exist_ok=True)
        # Nothing here: gray checks, two texels to a check, as a drawing program shows see-through.
        # (Black is a color now, and so is dark blue: a dark plain background would hide both.)
        rows, columns = np.mgrid[0:32, 0:32]
        checks = np.where((((rows >> 1) + (columns >> 1)) & 1)[..., None], (118, 118, 118), (96, 96, 96)).astype(np.uint8)
        picture = np.zeros((32, 4 * 32 + 6, 3), np.uint8) + 60
        for n in range(4):
            picture[:, n * 34:n * 34 + 32] = np.where((bodies[n] > 0)[..., None], SHOWN[bodies[n]], checks)
        Image.fromarray(picture).resize((picture.shape[1] * 10, 320), Image.NEAREST).save(out)
        print("preview written to", out)
    elif command == "export":
        folder = pathlib.Path(sys.argv[2])
        folder.mkdir(parents=True, exist_ok=True)
        for n in range(4):
            rgba = np.zeros((32, 32, 4), np.uint8)
            rgba[..., :3] = SHOWN[bodies[n]]
            rgba[..., 3] = np.where(bodies[n] > 0, 255, 0)
            Image.fromarray(rgba).save(folder / f"body{n}.png")
        print("body0.png .. body3.png written to", folder)
    elif command == "import":
        folder = pathlib.Path(sys.argv[2])
        for n in range(4):
            path = folder / f"body{n}.png"
            if not path.exists():
                continue
            image = Image.open(path).convert("RGBA")
            assert image.size == (32, 32), f"{path}: {image.size[0]} x {image.size[1]} pixels, not 32 x 32"
            rgba = np.array(image).astype(np.int32)
            # See-through is "nothing here"; everything else is a color, black among them (color 5).
            bodies[n] = np.where(rgba[..., 3] < 128, 0, nearest_color(rgba[..., :3]))
            print(f"body {n} read from {path}")
        write(bodies)
    elif command == "mirror":
        source, target = int(sys.argv[2]), int(sys.argv[3])
        bodies[target] = bodies[source][:, ::-1]
        write(bodies)
        print(f"body {target} is now the mirror image of body {source}")
    safe = read_safe()
    for n in range(4):
        used = sorted(set(bodies[n].reshape(-1).tolist()) - {0})
        print(f"   body {n}: {int((bodies[n] > 0).sum())} of 1024 texels painted, in colors {' '.join(KINDS[c] for c in used)}")
        if safe is not None:
            cut = (bodies[n] > 0) & ~safe[n]
            if cut.any():
                rows = np.flatnonzero(cut.any(axis=1))
                print(f"      {int(cut.sum())} of them where a neighbor's body cuts this one at times: in rows {rows[0]} to {rows[-1]} (safe_area.txt)")


if __name__ == "__main__":
    main()

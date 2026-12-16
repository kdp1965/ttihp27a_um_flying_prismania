#!/usr/bin/env python3
"""Work on the birds' bodies (bodies.txt): look at them, edit them as pictures, mirror one.

    bodies_tool.py --sheet bodies6 ...   the same on program 6's bodies (bodies6.txt); without it,
                                         program 5's (bodies.txt).  It goes before the command.

    bodies_tool.py preview [OUT.png]     the four bodies side by side, ten times enlarged, on the sky's
                                         dark blue (default: out/bodies.png in the project, or out/<sheet>.png)
    bodies_tool.py export DIR            each body as DIR/body0.png .. body3.png: 32 x 32 pixels in the
                                         palette's colors, see-through (and black) where nothing is, for a
                                         drawing program
    bodies_tool.py import DIR            the other way: read DIR/body0.png .. body3.png back into bodies.txt.
                                         A pixel becomes the nearest of PICO-8's sixteen colors, and its
                                         color 0, black, is "nothing here", as it is for a sprite in PICO-8;
                                         so is a pixel more than half see-through.  There is no black to
                                         paint with: the darkest color is 1, dark blue.  A body with no
                                         file there is left as it is.
    bodies_tool.py mirror FROM TO        make body TO the mirror image of body FROM (0..3)
    bodies_tool.py check                 read bodies.txt and say what is in it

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


def main():
    command = sys.argv[1] if len(sys.argv) > 1 else "check"
    bodies = flash_image.sprite_sheet(SHEET)
    from PIL import Image
    if command == "preview":
        out = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else here.parent.parent / "out" / f"{SHEET}.png"
        out.parent.mkdir(parents=True, exist_ok=True)
        colors = SHOWN.copy()
        colors[0] = (10, 12, 40)
        picture = np.zeros((32, 4 * 32 + 6, 3), np.uint8) + 60
        for n in range(4):
            picture[:, n * 34:n * 34 + 32] = colors[bodies[n]]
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
            # SHOWN[0] is black, PICO-8's color 0: the nearest of all sixteen, and 0 is "nothing here".
            apart = ((rgba[:, :, None, :3] - SHOWN[None, None, :, :].astype(np.int32)) ** 2).sum(axis=-1)
            bodies[n] = np.where(rgba[..., 3] < 128, 0, np.argmin(apart, axis=-1))
            print(f"body {n} read from {path}")
        write(bodies)
    elif command == "mirror":
        source, target = int(sys.argv[2]), int(sys.argv[3])
        bodies[target] = bodies[source][:, ::-1]
        write(bodies)
        print(f"body {target} is now the mirror image of body {source}")
    for n in range(4):
        used = sorted(set(bodies[n].reshape(-1).tolist()) - {0})
        print(f"   body {n}: {int((bodies[n] > 0).sum())} of 1024 texels painted, in colors {' '.join(KINDS[c] for c in used)}")


if __name__ == "__main__":
    main()

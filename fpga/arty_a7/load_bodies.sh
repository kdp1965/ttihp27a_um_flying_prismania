#!/bin/sh
# load_bodies.sh : put the birds' bodies as they are in model/sprites/bodies.txt (program 5) and
# bodies6.txt (program 6) onto the board, and the picture behind program 6's birds (backdrop6.png).
# And the galaxy (program 7) as model/flash_image.py makes it: its colors and wall, and its script.
# And program 1's picture (the pyramids, pyramids() in model/flash_image.py) with its 16 colors.
# And program 4's wall (the logo, model/sprites/ttlogo.png) with its four colors, and its script.
#
# A sprite program's megabyte of the Pmod's flash holds its bodies (the first 2 KB), the picture
# that goes behind its birds if it has one (from +800h), and its script.  This builds the flash
# image from the model, and if a part of program 1's, 4's, 5's, 6's or 7's differs from what this script
# last wrote, writes that part and starts the board again.  Nothing else on the flash is touched, and
# the board's bitstream is the one already built (build/prismania_arty.bit): bodies, pictures, the
# tunnel's and the galaxy's walls and colors, and the scripts are data.
#
# The flash is written through the PRISM project's bitstream and its Ethernet tool, which is how
# the whole image got there (README.md): the board shows nothing for about half a minute.
#
#   PRISM    that project's fpga/arty_a7 directory
#   BASE     where the image begins in the flash, as in the Makefile's FLASH_BASE (800000h)
set -e
cd "$(dirname "$0")"
PRISM=${PRISM:-$HOME/projects/tiny_tapeout/ihp-um-janestreet-prism-fpga/fpga/arty_a7}
PYTHON=${PYTHON:-../../../ttihp27a-um-pettit-flying-prisms/.venv-tt/bin/python}
BASE=${BASE:-800000}

$PYTHON ../../model/sprites/bodies_tool.py preview
$PYTHON ../../model/sprites/bodies_tool.py --sheet bodies6 preview
make flash-image
# Program 5 is at 500000h of the image and program 6 at 600000h: the memory (the bodies) in the
# megabyte's first 64 KB block, with the first rows of the first picture after it; the rest of
# that picture in the next two blocks; the script at +30000h.  (A second to fourth picture, at
# +40800h and on, is not looked at here.)  A part that is all zeros has nothing in it and is
# left alone: a program with no picture.  Program 7 is at 700000h, four galaxies each in a
# quarter of the megabyte: a galaxy's memory (16 zones of colors and the wall) in its quarter's
# first block, its script at +30000h, and no picture.  Program 1 is at 100000h: its 16 colors (the
# first 2 KB) and its picture after them, 155,648 bytes in all, in the megabyte's first three
# blocks; it has no script.  Program 4 is at 400000h, laid out as a tunnel's megabyte is: its
# memory (four colors and the wall) in the first block, its script at +30000h.
$PYTHON - "$BASE" <<'PY'
import pathlib, sys
image = pathlib.Path("build/flash.bin").read_bytes()
base = int(sys.argv[1], 16)
todo = []
flock = (("bodies", 0, 0x10000), ("picture", 0x10000, 0x20000), ("script", 0x30000, 0x8000))
# Galaxy 0's parts are "galaxy" and "script", and galaxy g's "galaxy<g>" and "script<g>".
galaxies = tuple((f"{what}{g or ''}", g * 0x40000 + offset, length)
                 for g in range(4) for what, offset, length in (("galaxy", 0, 0x10000), ("script", 0x30000, 0x8000)))
picture_alone = (("picture", 0, 0x30000),)
tunnel = (("wall", 0, 0x10000), ("script", 0x30000, 0x8000))
parts = {1: picture_alone, 4: tunnel, 5: flock, 6: flock, 7: galaxies}
for program in sorted(parts):
    for what, offset, length in parts[program]:
        name, start = f"p{program}_{what}", program * 0x100000 + offset
        part = image[start:start + length]
        kept = pathlib.Path(f"build/on_board_{name}.bin")
        if not kept.exists() and not any(part):
            continue
        if not kept.exists() or kept.read_bytes() != part:
            pathlib.Path(f"build/to_write_{name}.bin").write_bytes(part)
            todo.append(f"{name} {base + start:06x}")
pathlib.Path("build/to_write_bodies.txt").write_text("\n".join(todo) + ("\n" if todo else ""))
print("to write:", ", ".join(todo) if todo else "nothing (the board has these bodies, pictures, walls and scripts already)")
PY
if [ ! -s build/to_write_bodies.txt ]; then exit 0; fi

# A part is recorded as on the board only when its write has succeeded: with the board unplugged
# or off the network nothing is written, and the next run has to try again.
here=$(pwd)
if ! (cd "$PRISM" && openocd -f arty_openocd.cfg -f cpld/xilinx-xc7.cfg -c "init; pld load 0 bitstreams/prism_arty_rewind60c.bit; shutdown" > "$here/build/load_writer.log" 2>&1); then
    tail -3 build/load_writer.log
    echo "The board did not take the flash writer's bitstream (is its USB cable in?): nothing was written."
    exit 1
fi
tail -1 build/load_writer.log
sleep 3
while read -r name address; do
    if (cd "$PRISM" && python3 prism_eth.py flash write "$here/build/to_write_$name.bin" "$address" > "$here/build/flash_write.log" 2>&1); then
        tail -2 build/flash_write.log
        mv "build/to_write_$name.bin" "build/on_board_$name.bin"
    else
        tail -2 build/flash_write.log
        echo "Writing $name at $address failed (is the board on the network?): it is not recorded as written.  Run this again."
        exit 1
    fi
done < build/to_write_bodies.txt
make fpga 2>&1 | tail -1
echo "The board is running again.  Program 4 is SW1 up; program 5 is SW1 and SW2 up; program 6 is SW1 and SW3 up; program 7 is all three up (BTN3: its next galaxy)."

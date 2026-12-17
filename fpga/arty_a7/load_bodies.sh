#!/bin/sh
# load_bodies.sh : put the birds' bodies as they are in model/sprites/bodies.txt (program 5) and
# bodies6.txt (program 6) onto the board, and the picture behind program 6's birds (backdrop6.png).
#
# A sprite program's megabyte of the Pmod's flash holds its bodies (the first 2 KB), the picture
# that goes behind its birds if it has one (from +800h), and its script.  This builds the flash
# image from the model, and if a part of program 5's or 6's differs from what this script last
# wrote, writes that part and starts the board again.  Nothing else on the flash is touched, and
# the board's bitstream is the one already built (build/prismania_arty.bit): bodies and pictures are data.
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
# left alone: a program with no picture.
$PYTHON - "$BASE" <<'PY'
import pathlib, sys
image = pathlib.Path("build/flash.bin").read_bytes()
base = int(sys.argv[1], 16)
todo = []
for program in (5, 6):
    for what, offset, length in (("bodies", 0, 0x10000), ("picture", 0x10000, 0x20000), ("script", 0x30000, 0x8000)):
        name, start = f"p{program}_{what}", program * 0x100000 + offset
        part = image[start:start + length]
        kept = pathlib.Path(f"build/on_board_{name}.bin")
        if not kept.exists() and not any(part):
            continue
        if not kept.exists() or kept.read_bytes() != part:
            pathlib.Path(f"build/to_write_{name}.bin").write_bytes(part)
            todo.append(f"{name} {base + start:06x}")
pathlib.Path("build/to_write_bodies.txt").write_text("\n".join(todo) + ("\n" if todo else ""))
print("to write:", ", ".join(todo) if todo else "nothing (the board has these bodies, pictures and scripts already)")
PY
if [ ! -s build/to_write_bodies.txt ]; then exit 0; fi

here=$(pwd)
(cd "$PRISM" && openocd -f arty_openocd.cfg -f cpld/xilinx-xc7.cfg -c "init; pld load 0 bitstreams/prism_arty_rewind60c.bit; shutdown" 2>&1 | tail -1)
sleep 3
while read -r name address; do
    (cd "$PRISM" && python3 prism_eth.py flash write "$here/build/to_write_$name.bin" "$address" 2>&1 | tail -2)
    mv "build/to_write_$name.bin" "build/on_board_$name.bin"
done < build/to_write_bodies.txt
make fpga 2>&1 | tail -1
echo "The board is running again.  Program 5 is SW1 and SW2 up; program 6 is SW1 and SW3 up."

#!/bin/sh
# load_bodies.sh : put the birds' bodies as they are in model/sprites/bodies.txt onto the board.
#
# Program 5's megabyte of the Pmod's flash holds the bodies (its first 2 KB) and its script.  This
# builds the flash image from the model, and if program 5's part differs from what this script
# last wrote, writes that part and starts the board again.  Nothing else on the flash is touched,
# and the board's bitstream is the one already built (build/fancy_arty.bit): bodies are data.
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
make flash-image
# Program 5 is at 500000h of the image: its memory in the first 64 KB block, its script at +30000h.
$PYTHON - "$BASE" <<'PY'
import pathlib, sys
image = pathlib.Path("build/flash.bin").read_bytes()
base = int(sys.argv[1], 16)
todo = []
for name, start, length in (("bodies", 0x500000, 0x10000), ("script", 0x530000, 0x8000)):
    part = image[start:start + length]
    kept = pathlib.Path(f"build/on_board_p5_{name}.bin")
    if not kept.exists() or kept.read_bytes() != part:
        pathlib.Path(f"build/to_write_p5_{name}.bin").write_bytes(part)
        todo.append(f"{name} {base + start:06x}")
pathlib.Path("build/to_write_p5.txt").write_text("\n".join(todo) + ("\n" if todo else ""))
print("to write:", ", ".join(todo) if todo else "nothing (the board has these bodies and this script already)")
PY
if [ ! -s build/to_write_p5.txt ]; then exit 0; fi

here=$(pwd)
(cd "$PRISM" && openocd -f arty_openocd.cfg -f cpld/xilinx-xc7.cfg -c "init; pld load 0 bitstreams/prism_arty_rewind60c.bit; shutdown" 2>&1 | tail -1)
sleep 3
while read -r name address; do
    (cd "$PRISM" && python3 prism_eth.py flash write "$here/build/to_write_p5_$name.bin" "$address" 2>&1 | tail -2)
    mv "build/to_write_p5_$name.bin" "build/on_board_p5_$name.bin"
done < build/to_write_p5.txt
make fpga 2>&1 | tail -1
echo "The board is running again.  Program 5 is SW1 up, SW3 down, SW2 up."

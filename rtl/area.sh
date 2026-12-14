#!/bin/sh
# area.sh NAME TOP ["yosys commands run before elaboration, e.g. chparam -set PLANE 3 fp_bird_plane;"]
# Synthesizes one block for ihp-sg13cmos5l; the report goes to build/area_NAME.log.
cd "$(dirname "$0")"
YOSYS=${YOSYS:-../../ttihp27a-um-pettit-flying-prisms/.venv-tt/bin/yowasp-yosys}
LIBERTY=${LIBERTY:-/Users/Ken2/projects/fossi/ciel/ihp-sg13/versions/e73adb4045731ddec21634146d536380057f6a26/ihp-sg13cmos5l/libs.ref/sg13cmos5l_stdcell/lib/sg13cmos5l_stdcell_typ_1p20V_25C.lib}
name=$1; top=$2; before=$3
mkdir -p build && [ -f build/cells.lib ] || cp "$LIBERTY" build/cells.lib
"$YOSYS" -q -l build/area_$name.log -p "
  read_verilog -I../src ../src/fp_top.v ../src/fp_video.v ../src/fp_core.v ../src/fp_sequencer.v ../src/fp_frame.v ../src/fp_sky.v ../src/fp_stars.v ../src/fp_shooting_star.v ../src/fp_streak.v ../src/fp_impact.v ../src/fp_polar.v ../src/fp_bird_plane.v ../src/fp_bird_select.v ../src/fp_wing_rom.v ../src/fp_crystal_rom.v;
  $before
  hierarchy -top $top; synth -flatten -top $top; dfflibmap -liberty build/cells.lib; abc -liberty build/cells.lib; opt_clean;
  tee -a build/area_$name.log stat -liberty build/cells.lib"
echo "$name $(grep 'Chip area' build/area_$name.log | tail -1 | awk '{printf "%d", $NF}')"

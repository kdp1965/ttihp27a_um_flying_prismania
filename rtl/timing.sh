#!/bin/sh
# timing.sh NAME TOP ["yosys commands before elaboration"]
# A first estimate of a block's longest combinational path: map it for speed against the
# slow corner (1.08 V, 125 C) with ABC, which buffers and sizes gates and reports the delay.
# No wires, no placement: the placed design will be slower.
cd "$(dirname "$0")"
YOSYS=${YOSYS:-../../ttihp27a-um-pettit-flying-prisms/.venv-tt/bin/yowasp-yosys}
name=$1; top=$2; before=$3
"$YOSYS" -q -l build/timing_$name.log -p "
  read_verilog -I../src ../src/fp_top.v ../src/fp_video.v ../src/fp_core.v ../src/fp_sequencer.v ../src/fp_frame.v ../src/fp_sky.v ../src/fp_stars.v ../src/fp_shooting_star.v ../src/fp_streak.v ../src/fp_impact.v ../src/fp_polar.v ../src/fp_bird_plane.v ../src/fp_bird_select.v ../src/fp_wing_rom.v ../src/fp_crystal_rom.v;
  $before
  hierarchy -top $top; synth -flatten -top $top; dfflibmap -liberty build/cells_slow.lib;
  abc -liberty build/cells_slow.lib -constr build/timing.constr -D 39680 -showtmp;
  tee -a build/timing_$name.log stat -liberty build/cells_slow.lib" > /dev/null 2>&1
delay=$(grep -E "Current delay|Delay =" build/timing_$name.log | tail -1)
area=$(grep 'Chip area' build/timing_$name.log | tail -1 | awk '{printf "%d", $NF}')
echo "$name: area $area; $delay"

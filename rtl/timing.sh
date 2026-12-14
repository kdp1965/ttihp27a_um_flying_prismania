#!/bin/sh
# timing.sh NAME TOP ["yosys commands before elaboration"]
# A first estimate of a block's longest combinational path: map it for speed against the
# slow corner (1.08 V, 125 C) with ABC, which buffers and sizes gates and reports the delay.
# No wires, no placement: the placed design will be slower.
cd "$(dirname "$0")"
YOSYS=${YOSYS:-../../ttihp27a-um-pettit-flying-prisms/.venv-tt/bin/yowasp-yosys}
name=$1; top=$2; before=$3
"$YOSYS" -q -l build/timing_$name.log -p "
  read_verilog -I. fp_top.v fp_video.v fp_core.v fp_sequencer.v fp_frame.v fp_sky.v fp_stars.v fp_shooting_star.v fp_streak.v fp_impact.v fp_polar.v fp_bird_plane.v fp_bird_select.v fp_wing_rom.v fp_crystal_rom.v;
  $before
  hierarchy -top $top; synth -flatten -top $top; dfflibmap -liberty build/cells_slow.lib;
  abc -liberty build/cells_slow.lib -constr build/timing.constr -D 39680 -showtmp;
  tee -a build/timing_$name.log stat -liberty build/cells_slow.lib" > /dev/null 2>&1
delay=$(grep -E "Current delay|Delay =" build/timing_$name.log | tail -1)
area=$(grep 'Chip area' build/timing_$name.log | tail -1 | awk '{printf "%d", $NF}')
echo "$name: area $area; $delay"

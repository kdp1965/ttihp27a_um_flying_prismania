# make tables   regenerate the ROMs and tables from the model
# make check    build the Verilator bench and compare RTL with the model, pixel for pixel
# make area     synthesize each block for ihp-sg13cmos5l and print its cell area
PYTHON  ?= ../../ttihp27a-um-pettit-flying-prisms/.venv-tt/bin/python
YOSYS   ?= ../../ttihp27a-um-pettit-flying-prisms/.venv-tt/bin/yowasp-yosys
LIBERTY ?= $(HOME)/projects/fossi/ciel/ihp-sg13/versions/e73adb4045731ddec21634146d536380057f6a26/ihp-sg13cmos5l/libs.ref/sg13cmos5l_stdcell/lib/sg13cmos5l_stdcell_typ_1p20V_25C.lib
# The design's Verilog is in ../src (what Tiny Tapeout builds); the benches and generators are here.
S        = ../src
HEADERS  = $(wildcard $(S)/*.vh)
PICTURE  = $(addprefix $(S)/,fp_frame.v fp_sky.v fp_stars.v fp_shooting_star.v fp_streak.v fp_impact.v fp_polar.v fp_bird_plane.v fp_bird_select.v fp_wing_rom.v fp_crystal_rom.v)
SOURCES  = fp_tb.v $(PICTURE)
# (2047 and 2048 straddle the wrap of the prisms' 2048-frame loop, which the star field must drift straight through)
FRAMES  ?= 20 40 68 100 350 380 400 430 2047 2048 p50 p150 p180 p540 p560 p600
DESIGN   = $(S)/fp_core.v $(S)/fp_sequencer.v $(PICTURE)
CORE_FRAMES ?= 0 1 20 31 45 68 100 130 350 376 390 420

tables:
	$(PYTHON) gen_tables.py
	$(PYTHON) split_tables.py
	$(PYTHON) gen_core.py
	$(PYTHON) gen_tb.py

build/obj_dir/Vfp_tb: $(SOURCES) $(HEADERS) tb.cpp tb_setup.h Makefile
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -I$(S) --top-module fp_tb --Mdir build/obj_dir $(SOURCES) tb.cpp -CFLAGS "-I.." > build/verilator.log 2>&1 || (tail -40 build/verilator.log; false)

check: build/obj_dir/Vfp_tb
	$(PYTHON) check.py $(FRAMES)

# The sequencer alone, from reset, against the model (fast: thousands of frames).
build/obj_seq/Vfp_sequencer: $(S)/fp_sequencer.v $(HEADERS) tb_seq.cpp tb_seq_outputs.h Makefile
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -I$(S) --top-module fp_sequencer --Mdir build/obj_seq $(S)/fp_sequencer.v tb_seq.cpp -CFLAGS "-I.." > build/verilator_seq.log 2>&1 || (tail -40 build/verilator_seq.log; false)
check_seq: build/obj_seq/Vfp_sequencer
	$(PYTHON) check_seq.py

# Sequencer and picture together, from reset, against the model (slow: every frame up to the last is simulated).
build/obj_core/Vfp_core: $(DESIGN) $(HEADERS) tb_core.cpp Makefile
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -I$(S) --top-module fp_core --Mdir build/obj_core $(DESIGN) tb_core.cpp > build/verilator_core.log 2>&1 || (tail -40 build/verilator_core.log; false)
check_core: build/obj_core/Vfp_core
	$(PYTHON) check_core.py $(CORE_FRAMES)

# The whole design through its pins, from reset: sync timing, blanking, and whole frames against the model.
build/obj_top/Vfp_top: $(S)/fp_top.v $(S)/fp_video.v $(DESIGN) $(HEADERS) tb_top.cpp Makefile
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -I$(S) --top-module fp_top --Mdir build/obj_top $(S)/fp_top.v $(S)/fp_video.v $(DESIGN) tb_top.cpp > build/verilator_top.log 2>&1 || (tail -40 build/verilator_top.log; false)
check_top: build/obj_top/Vfp_top
	$(PYTHON) check_core.py --top $(CORE_FRAMES)

check_buttons: build/obj_top/Vfp_top
	$(PYTHON) check_buttons.py

# The same checks through the Tiny Tapeout wrapper's pins (src/project.v).
# (FP_SRAM_MODEL: the player's SRAM as a plain model; without it the file only declares the macro)
# The last run asks for cycling (FP_CYCLE=1): with no flash there is nothing to cycle through, and
# the chip must play the same show on, without a break.
TT = $(S)/project.v $(S)/fp_clock_gate.v $(S)/fp_top.v $(S)/fp_video.v $(S)/fp_flash.v $(S)/fp_player.v $(S)/fp_sram_512x32.v $(DESIGN)
build/obj_tt/Vtt_um_flying_prismania: $(TT) $(HEADERS) tb_top.cpp Makefile
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -I$(S) -DFP_SRAM_MODEL --top-module tt_um_flying_prismania --Mdir build/obj_tt $(TT) tb_top.cpp -CFLAGS "-DTT_TOP" > build/verilator_tt.log 2>&1 || (tail -40 build/verilator_tt.log; false)
check_tt: build/obj_tt/Vtt_um_flying_prismania
	$(PYTHON) check_core.py --tt 0 31 68 350 390
	$(PYTHON) check_buttons.py --tt
	FP_CYCLE=1 $(PYTHON) check_core.py --tt 0 31 68

# The flash reader alone, against a model of the flash, at every read latency.
build/obj_flash/Vfp_flash_tb: $(S)/fp_flash.v flash_model.v fp_flash_tb.v tb_flash.cpp Makefile
	mkdir -p build
	verilator --cc --exe --build -O2 -Wno-fatal -Wno-WIDTH -Wno-UNUSED --top-module fp_flash_tb --Mdir build/obj_flash $(S)/fp_flash.v flash_model.v fp_flash_tb.v tb_flash.cpp > build/verilator_flash.log 2>&1 || (tail -40 build/verilator_flash.log; false)
check_flash: build/obj_flash/Vfp_flash_tb
	build/obj_flash/Vfp_flash_tb

# The player: the wrapper with the flash model on its pins, a program from the flash against the model.
PLAYER = fp_player_tb.v flash_model.v $(TT)
build/obj_player/Vfp_player_tb: $(PLAYER) $(HEADERS) tb_top.cpp Makefile
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -I$(S) -DFP_SRAM_MODEL --top-module fp_player_tb --Mdir build/obj_player $(PLAYER) tb_top.cpp -CFLAGS "-DTT_TOP -DPLAYER_TB" > build/verilator_player.log 2>&1 || (tail -40 build/verilator_player.log; false)
check_player: build/obj_player/Vfp_player_tb
	$(PYTHON) check_player.py

# Cycling through the programs (ui_in[5]): the same bench with a program's turn cut from 1,024
# frames to 8, so that four changes of program can be watched in a minute.
build/obj_cycle/Vfp_player_tb: $(PLAYER) $(HEADERS) tb_top.cpp Makefile
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -I$(S) -DFP_SRAM_MODEL -GCYCLE_BITS=3 --top-module fp_player_tb --Mdir build/obj_cycle $(PLAYER) tb_top.cpp -CFLAGS "-DTT_TOP -DPLAYER_TB" > build/verilator_cycle.log 2>&1 || (tail -40 build/verilator_cycle.log; false)
check_cycle: build/obj_cycle/Vfp_player_tb
	$(PYTHON) check_cycle.py

# Cycling at the chip's own length: the player's bench as the chip is built (a turn of
# 2 ** CYCLE_BITS frames, src/project.v), through its first change of program.
check_turn: build/obj_player/Vfp_player_tb
	$(PYTHON) check_turn.py

# The same checks on a hardened netlist: the flow's final netlist with plain models of its cells
# (gen_gate_cells.py), no delays.  make check_gates NETLIST=../runs/<run>/final/nl/<top>.nl.v
PDK_ROOT ?= $(HOME)/projects/fossi
LIBERTY  ?= $(firstword $(wildcard $(PDK_ROOT)/ciel/ihp-sg13/versions/*/ihp-sg13cmos5l/libs.ref/sg13cmos5l_stdcell/lib/sg13cmos5l_stdcell_typ_1p20V_25C.lib))
NETLIST  ?= ../runs/wokwi/final/nl/tt_um_flying_prismania.nl.v
build/gate_cells.v: $(NETLIST) gen_gate_cells.py
	$(PYTHON) gen_gate_cells.py $(LIBERTY) $(NETLIST) $@
build/obj_gates/Vtt_um_flying_prismania: $(NETLIST) build/gate_cells.v tb_top.cpp Makefile
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -Wno-PINMISSING -DFP_SRAM_MODEL --top-module tt_um_flying_prismania --Mdir build/obj_gates $(NETLIST) build/gate_cells.v $(S)/fp_sram_512x32.v tb_top.cpp -CFLAGS "-DTT_TOP" > build/verilator_gates.log 2>&1 || (tail -40 build/verilator_gates.log; false)
check_gates: build/obj_gates/Vtt_um_flying_prismania
	$(PYTHON) check_core.py --gates 0 31 68 350 390
	$(PYTHON) check_buttons.py --gates
	FP_CYCLE=1 $(PYTHON) check_core.py --gates 0 31

# The player's programs on the same netlist, from the fast clock with the flash model on its pins:
# the part of the netlist the checks above do not reach (the flash reader, the SRAM, the gated
# picture clock).  make check_player_gates NETLIST=../runs/<run>/final/nl/<top>.nl.v
build/obj_player_gates/Vfp_player_tb: $(NETLIST) build/gate_cells.v fp_player_tb.v flash_model.v tb_top.cpp Makefile
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -Wno-PINMISSING -DFP_SRAM_MODEL -DFP_GATES --top-module fp_player_tb --Mdir build/obj_player_gates fp_player_tb.v flash_model.v $(NETLIST) build/gate_cells.v $(S)/fp_sram_512x32.v tb_top.cpp -CFLAGS "-DTT_TOP -DPLAYER_TB" > build/verilator_player_gates.log 2>&1 || (tail -40 build/verilator_player_gates.log; false)
check_player_gates: build/obj_player_gates/Vfp_player_tb
	$(PYTHON) check_player.py --gates

# ... and the netlist's first change of program when it cycles: the restart the chip gives itself
# at the end of a turn, which nothing above reaches.  A few hours.
check_turn_gates: build/obj_player_gates/Vfp_player_tb
	$(PYTHON) check_turn.py --gates

.PHONY: tables check check_seq check_core check_top check_buttons check_tt check_gates check_player_gates check_flash check_player check_cycle
.PHONY: check_turn check_turn_gates

area:
	./area.sh polar fp_polar & ./area.sh impact fp_impact & \
	for e in RAY FAN GLOWS FLARES SPARKS SPOKES RINGS PARTICLES; do ./area.sh impact_no_$$e fp_impact "chparam -set ENABLE_$$e 0 fp_impact;" & done; \
	./area.sh impact_one_SPOKE_SET fp_impact "chparam -set SPOKE_SETS 1 fp_impact;" & ./area.sh impact_one_PARTICLE_SET fp_impact "chparam -set PARTICLE_SETS 1 fp_impact;" & wait
.PHONY: area

# What each part of a bird plane costs: plane 3 with one part removed at a time, and with everything removed.
PLANE_PARTS = WINGS PYRAMID INSIDE GLINTS TILT SWAY SCALE
plane_breakdown:
	./area.sh plane3 fp_bird_plane "chparam -set PLANE 3 fp_bird_plane;" & \
	for e in $(PLANE_PARTS); do ./area.sh plane3_no_$$e fp_bird_plane "chparam -set PLANE 3 -set ENABLE_$$e 0 fp_bird_plane;" & done; \
	./area.sh plane3_bare fp_bird_plane "chparam -set PLANE 3 $(foreach e,$(PLANE_PARTS),-set ENABLE_$(e) 0) fp_bird_plane;" & wait
.PHONY: plane_breakdown

# What each part of the sequencer costs: with one part removed at a time.
seq_breakdown:
	./area.sh sequencer fp_sequencer & \
	for e in CURVES BURST FOLLOW STARS; do ./area.sh sequencer_no_$$e fp_sequencer "chparam -set ENABLE_$$e 0 fp_sequencer;" & done; \
	./area.sh sequencer_bare fp_sequencer "chparam -set ENABLE_CURVES 0 -set ENABLE_BURST 0 -set ENABLE_FOLLOW 0 -set ENABLE_STARS 0 fp_sequencer;" & wait
.PHONY: seq_breakdown

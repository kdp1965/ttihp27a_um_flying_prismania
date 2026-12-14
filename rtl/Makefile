# make tables   regenerate the ROMs and tables from the model
# make check    build the Verilator bench and compare RTL with the model, pixel for pixel
# make area     synthesize each block for ihp-sg13cmos5l and print its cell area
PYTHON  ?= ../../ttihp27a-um-pettit-flying-prisms/.venv-tt/bin/python
YOSYS   ?= ../../ttihp27a-um-pettit-flying-prisms/.venv-tt/bin/yowasp-yosys
LIBERTY ?= /Users/Ken2/projects/fossi/ciel/ihp-sg13/versions/e73adb4045731ddec21634146d536380057f6a26/ihp-sg13cmos5l/libs.ref/sg13cmos5l_stdcell/lib/sg13cmos5l_stdcell_typ_1p20V_25C.lib
SOURCES  = fp_tb.v fp_frame.v fp_sky.v fp_stars.v fp_shooting_star.v fp_streak.v fp_impact.v fp_polar.v fp_bird_plane.v fp_bird_select.v fp_wing_rom.v fp_crystal_rom.v
FRAMES  ?= 20 40 68 100 350 380 400 430 p50 p150 p180 p540 p560 p600
DESIGN   = fp_core.v fp_sequencer.v $(filter-out fp_tb.v,$(SOURCES))
CORE_FRAMES ?= 0 1 20 31 45 68 100 130 350 376 390 420

tables:
	$(PYTHON) gen_tables.py
	$(PYTHON) gen_core.py
	$(PYTHON) gen_tb.py

build/obj_dir/Vfp_tb: $(SOURCES) fp_tables.vh tb.cpp tb_setup.h Makefile
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -I. --top-module fp_tb --Mdir build/obj_dir $(SOURCES) tb.cpp -CFLAGS "-I.." > build/verilator.log 2>&1 || (tail -40 build/verilator.log; false)

check: build/obj_dir/Vfp_tb
	$(PYTHON) check.py $(FRAMES)

# The sequencer alone, from reset, against the model (fast: thousands of frames).
build/obj_seq/Vfp_sequencer: fp_sequencer.v fp_tables.vh tb_seq.cpp tb_seq_outputs.h Makefile
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -I. --top-module fp_sequencer --Mdir build/obj_seq fp_sequencer.v tb_seq.cpp -CFLAGS "-I.." > build/verilator_seq.log 2>&1 || (tail -40 build/verilator_seq.log; false)
check_seq: build/obj_seq/Vfp_sequencer
	$(PYTHON) check_seq.py

# Sequencer and picture together, from reset, against the model (slow: every frame up to the last is simulated).
build/obj_core/Vfp_core: $(DESIGN) fp_tables.vh tb_core.cpp Makefile
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -I. --top-module fp_core --Mdir build/obj_core $(DESIGN) tb_core.cpp > build/verilator_core.log 2>&1 || (tail -40 build/verilator_core.log; false)
check_core: build/obj_core/Vfp_core
	$(PYTHON) check_core.py $(CORE_FRAMES)

# The whole design through its pins, from reset: sync timing, blanking, and whole frames against the model.
build/obj_top/Vfp_top: fp_top.v fp_video.v $(DESIGN) fp_tables.vh tb_top.cpp Makefile
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -I. --top-module fp_top --Mdir build/obj_top fp_top.v fp_video.v $(DESIGN) tb_top.cpp > build/verilator_top.log 2>&1 || (tail -40 build/verilator_top.log; false)
check_top: build/obj_top/Vfp_top
	$(PYTHON) check_core.py --top $(CORE_FRAMES)

check_buttons: build/obj_top/Vfp_top
	$(PYTHON) check_buttons.py

# The single-file source a Tiny Tapeout project reads, and the same checks through the wrapper's pins.
single ../src/project.v: tt_um_pettit_flying_prisms_fancy.v fp_top.v fp_video.v $(DESIGN) fp_tables.vh make_single_file.py
	$(PYTHON) make_single_file.py
build/obj_tt/Vtt_um_pettit_flying_prisms_fancy: ../src/project.v tb_top.cpp Makefile
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED --top-module tt_um_pettit_flying_prisms_fancy --Mdir build/obj_tt ../src/project.v tb_top.cpp -CFLAGS "-DTT_TOP" > build/verilator_tt.log 2>&1 || (tail -40 build/verilator_tt.log; false)
check_tt: build/obj_tt/Vtt_um_pettit_flying_prisms_fancy
	$(PYTHON) check_core.py --tt 0 31 68 350 390
	$(PYTHON) check_buttons.py --tt

# The same checks on a hardened netlist: the flow's final netlist with plain models of its cells
# (gen_gate_cells.py), no delays.  make check_gates NETLIST=../runs/<run>/final/nl/<top>.nl.v
PDK_ROOT ?= $(HOME)/projects/fossi
LIBERTY  ?= $(firstword $(wildcard $(PDK_ROOT)/ciel/ihp-sg13/versions/*/ihp-sg13cmos5l/libs.ref/sg13cmos5l_stdcell/lib/sg13cmos5l_stdcell_typ_1p20V_25C.lib))
NETLIST  ?= ../runs/wokwi/final/nl/tt_um_pettit_flying_prisms_fancy.nl.v
build/gate_cells.v: $(NETLIST) gen_gate_cells.py
	$(PYTHON) gen_gate_cells.py $(LIBERTY) $(NETLIST) $@
build/obj_gates/Vtt_um_pettit_flying_prisms_fancy: $(NETLIST) build/gate_cells.v tb_top.cpp Makefile
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -Wno-PINMISSING --top-module tt_um_pettit_flying_prisms_fancy --Mdir build/obj_gates $(NETLIST) build/gate_cells.v tb_top.cpp -CFLAGS "-DTT_TOP" > build/verilator_gates.log 2>&1 || (tail -40 build/verilator_gates.log; false)
check_gates: build/obj_gates/Vtt_um_pettit_flying_prisms_fancy
	$(PYTHON) check_core.py --gates 0 31 68 350 390
	$(PYTHON) check_buttons.py --gates

.PHONY: tables check check_seq check_core check_top check_buttons check_tt check_gates single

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

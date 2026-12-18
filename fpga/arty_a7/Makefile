# Flying Prismania with the player on the Digilent Arty A7-35T.
#
# On the Mac (no Vivado here), with the Arty on USB and a QSPI Pmod on JC:
#   make lint                      Verilator lint of the chip and the board's files (Xilinx cells left out)
#   make flash-image               the player's flash image: build/flash.bin (and .hex for the simulation)
#   make expected PROGRAM=n        simulate program n with the flash model: build/expected_p<n>.txt
#                                  (GALAXY=g, 1..3: with that one of program 7's galaxies on the pins: ..._g<g>.txt)
#   make check_uart                simulate the serial reporter and read its text back
#   make remote-synth              copy the sources to $(HOST) and synthesize there
#   make remote-bit                ... and place, route and fetch build/prismania_arty.bit and the reports
#   make fpga                      load $(BIT) into the Arty with OpenOCD (volatile: a power cycle clears it)
#   make check PROGRAM=n           choose program n over the serial port and compare the board's frames
#                                  (GALAXY=g: tell the board that galaxy too)
#   make check-cycle PROGRAM=n     the same with cycling on: program n, and the one that follows it 34 seconds later
# On a machine with Vivado on the PATH (source $(SETTINGS) first):
#   make synth | bit
#
# The flash.  FLASH_BASE is where the board's chip looks for the image: 800000h, the upper half of
# the Pmod's flash, so whatever is in the lower half is left alone.  (On a real chip it is 0.)
# The image is written through the PRISM project's Arty bitstream and its Ethernet flash writer,
# from a machine on the Arty's network: see fpga/README.md.
VIVADO     ?= vivado
PART       ?= xc7a35ticsg324-1L
HOST       ?= andromeda
SETTINGS   ?= ~/xilinx/Vivado/2024.1/settings64.sh
REMOTE_DIR ?= projects/tiny-tapeout/ttihp27a_um_flying_prismania
FLASH_BASE ?= 24'h800000
PROGRAM    ?= 0
# Which of program 7's four galaxies: the pins {ui_in[6], ui_in[1]}.  The simulation holds them,
# and the board is told over the serial port.  A run with another galaxy than 0 has its own file.
GALAXY     ?= 0
GALAXY_TAG  = $(if $(filter-out 0,$(GALAXY)),_g$(GALAXY))
BIT        ?= build/prismania_arty.bit
PYTHON     ?= ../../../ttihp27a-um-pettit-flying-prisms/.venv-tt/bin/python
# The Arty's USB cable is two serial ports: JTAG first, the UART second.
PORT       ?= $(lastword $(sort $(wildcard /dev/cu.usbserial-*)))
FRAMES     ?= 700
SECONDS    ?= 12

SRC   = ../../src
CHIP  = $(wildcard $(SRC)/*.v)
BOARD = frame_check.v frame_uart.v host_byte.v prismania_board.v prismania_arty_clk.v prismania_arty.v

synth bit:
	mkdir -p build
	$(VIVADO) -mode batch -nojournal -log build/vivado.log -source build.tcl -tclargs $(PART) $@

lint:
	verilator --lint-only -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC \
	    -Wno-PINCONNECTEMPTY --bbox-unsup -I$(SRC) -DFP_SRAM_MODEL -DFP_XILINX --top-module prismania_arty $(CHIP) $(BOARD) lint_cells.v

# The flash image, from the model.
build/flash.bin build/flash.hex: ../../model/flash_image.py ../../model/prismania.py $(wildcard ../../model/sprites/*.txt) $(wildcard ../../model/sprites/*.png)
	mkdir -p build
	$(PYTHON) ../../model/flash_image.py build/flash.bin build/flash.hex
flash-image: build/flash.bin

# What a good board reports: the chip and its frame checker with a model of the flash on the Pmod's pins.
SIM = $(CHIP) frame_check.v prismania_board.v prismania_board_sim.v ../../rtl/flash_model.v
build/obj_board/Vprismania_board_sim: $(SIM) $(wildcard $(SRC)/*.vh) tb_board.cpp Makefile
	mkdir -p build
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -I$(SRC) -DFP_SRAM_MODEL --top-module prismania_board_sim --Mdir build/obj_board \
	    $(SIM) tb_board.cpp > build/verilator_board.log 2>&1 || (tail -40 build/verilator_board.log; false)

build/expected_p$(PROGRAM)$(GALAXY_TAG).txt: build/obj_board/Vprismania_board_sim build/flash.hex
	build/obj_board/Vprismania_board_sim $(FRAMES) $(PROGRAM) build/flash.hex $(GALAXY) > $@
expected: build/expected_p$(PROGRAM)$(GALAXY_TAG).txt

# The serial reporter alone: its text read back the way a receiver reads it.
check_uart:
	mkdir -p build
	verilator --cc --exe --build -Wno-fatal -Wno-WIDTH --top-module frame_uart --Mdir build/obj_uart frame_uart.v tb_uart.cpp > build/verilator_uart.log 2>&1 || (tail -40 build/verilator_uart.log; false)
	build/obj_uart/Vframe_uart

remote-sync:
	rsync -a --delete --include="*.v" --include="*.vh" --exclude="*" --rsync-path="mkdir -p $(REMOTE_DIR)/src $(REMOTE_DIR)/fpga/arty_a7 && rsync" $(SRC)/ $(HOST):$(REMOTE_DIR)/src/
	rsync -a --exclude build --exclude .Xil --exclude __pycache__ ./ $(HOST):$(REMOTE_DIR)/fpga/arty_a7/

remote-synth: remote-sync
	ssh $(HOST) "source $(SETTINGS) && PRISMANIA_FLASH_BASE=\"$(FLASH_BASE)\" make -C $(REMOTE_DIR)/fpga/arty_a7 synth PART=$(PART)"
	$(MAKE) remote-reports

remote-bit: remote-sync
	ssh $(HOST) "source $(SETTINGS) && PRISMANIA_FLASH_BASE=\"$(FLASH_BASE)\" make -C $(REMOTE_DIR)/fpga/arty_a7 bit PART=$(PART)"
	$(MAKE) remote-reports
	rsync -a $(HOST):$(REMOTE_DIR)/fpga/arty_a7/build/prismania_arty.bit build/

remote-reports:
	mkdir -p build
	rsync -a $(HOST):$(REMOTE_DIR)/fpga/arty_a7/build/*.rpt $(HOST):$(REMOTE_DIR)/fpga/arty_a7/build/vivado.log build/

fpga:
	openocd -f arty_openocd.cfg -f cpld/xilinx-xc7.cfg -c "init; pld load 0 $(BIT); shutdown"

# Cycling on the board: PROGRAM for 2,048 frames, then the next, each against its own simulation.
NEXT_PROGRAM = $(shell expr \( $(PROGRAM) + 1 \) % 8)
check-cycle:
	$(MAKE) expected PROGRAM=$(PROGRAM)
	$(MAKE) expected PROGRAM=$(NEXT_PROGRAM)
	@test -n "$(PORT)" || { echo "no /dev/cu.usbserial-* port: is the Arty plugged in? (or PORT=...)"; exit 1; }
	$(PYTHON) check_board.py $(PORT) 45 $(PROGRAM) cycle galaxy=$(GALAXY)

check: build/expected_p$(PROGRAM)$(GALAXY_TAG).txt
	@test -n "$(PORT)" || { echo "no /dev/cu.usbserial-* port: is the Arty plugged in? (or PORT=...)"; exit 1; }
	$(PYTHON) check_board.py $(PORT) $(SECONDS) $(PROGRAM) galaxy=$(GALAXY)

clean:
	rm -rf build .Xil vivado*.jou vivado*.log

.PHONY: flash-image synth bit lint expected check_uart remote-sync remote-synth remote-bit remote-reports fpga check clean

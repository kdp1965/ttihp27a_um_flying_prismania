# Flying Prisms (fancy) on the Digilent Arty A7-35T.
#
# On the Mac (no Vivado here), with the Arty on USB:
#   make lint            Verilator lint of the chip and the board's files (the MMCM left out)
#   make expected        simulate the chip and its frame checker: build/expected_frames.txt
#   make check_uart      simulate the serial reporter and read its text back
#   make remote-synth    copy the sources to $(HOST) and synthesize there
#   make remote-bit      ... and place, route and fetch build/fancy_arty.bit and the reports
#   make fpga            load $(BIT) into the Arty with OpenOCD (volatile: a power cycle clears it)
#   make check           compare the frames the board reports on its serial port with the simulation
# On a machine with Vivado on the PATH (source $(SETTINGS) first):
#   make synth | bit
VIVADO     ?= vivado
PART       ?= xc7a35ticsg324-1L
HOST       ?= andromeda
SETTINGS   ?= ~/xilinx/Vivado/2024.1/settings64.sh
REMOTE_DIR ?= projects/tiny-tapeout/ttihp27a_um_pettit_fancy_prisms
BIT        ?= build/fancy_arty.bit
PYTHON     ?= ../../../ttihp27a-um-pettit-flying-prisms/.venv-tt/bin/python
# The Arty's USB cable is two serial ports: JTAG first, the UART second.
PORT       ?= $(lastword $(sort $(wildcard /dev/cu.usbserial-*)))
FRAMES     ?= 1200
SECONDS    ?= 12

SRC   = ../../src
CHIP  = $(wildcard $(SRC)/*.v)
BOARD = frame_check.v frame_uart.v fancy_board.v fancy_arty_clk.v fancy_arty.v

synth bit:
	mkdir -p build
	$(VIVADO) -mode batch -nojournal -log build/vivado.log -source build.tcl -tclargs $(PART) $@

lint:
	verilator --lint-only -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC \
	    -Wno-PINCONNECTEMPTY --bbox-unsup -I$(SRC) -DFP_SRAM_MODEL --top-module fancy_arty $(CHIP) $(BOARD) lint_cells.v

build/obj_board/Vfancy_board: $(CHIP) $(wildcard $(SRC)/*.vh) frame_check.v fancy_board.v tb_board.cpp Makefile
	mkdir -p build
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH -Wno-UNUSED -I$(SRC) -DFP_SRAM_MODEL --top-module fancy_board --Mdir build/obj_board \
	    $(CHIP) frame_check.v fancy_board.v tb_board.cpp > build/verilator_board.log 2>&1 || (tail -40 build/verilator_board.log; false)

build/expected_frames.txt: build/obj_board/Vfancy_board
	build/obj_board/Vfancy_board $(FRAMES) > $@
expected: build/expected_frames.txt

# The serial reporter alone: its text read back the way a receiver reads it.
check_uart:
	mkdir -p build
	verilator --cc --exe --build -Wno-fatal -Wno-WIDTH --top-module frame_uart --Mdir build/obj_uart frame_uart.v tb_uart.cpp > build/verilator_uart.log 2>&1 || (tail -40 build/verilator_uart.log; false)
	build/obj_uart/Vframe_uart

remote-sync:
	rsync -a --delete --include="*.v" --include="*.vh" --exclude="*" --rsync-path="mkdir -p $(REMOTE_DIR)/src $(REMOTE_DIR)/fpga/arty_a7 && rsync" $(SRC)/ $(HOST):$(REMOTE_DIR)/src/
	rsync -a --exclude build --exclude .Xil --exclude __pycache__ ./ $(HOST):$(REMOTE_DIR)/fpga/arty_a7/

remote-synth: remote-sync
	ssh $(HOST) 'source $(SETTINGS) && make -C $(REMOTE_DIR)/fpga/arty_a7 synth PART=$(PART)'
	$(MAKE) remote-reports

remote-bit: remote-sync
	ssh $(HOST) 'source $(SETTINGS) && make -C $(REMOTE_DIR)/fpga/arty_a7 bit PART=$(PART)'
	$(MAKE) remote-reports
	rsync -a $(HOST):$(REMOTE_DIR)/fpga/arty_a7/build/fancy_arty.bit build/

remote-reports:
	mkdir -p build
	rsync -a $(HOST):$(REMOTE_DIR)/fpga/arty_a7/build/*.rpt $(HOST):$(REMOTE_DIR)/fpga/arty_a7/build/vivado.log build/

fpga:
	openocd -f arty_openocd.cfg -f cpld/xilinx-xc7.cfg -c "init; pld load 0 $(BIT); shutdown"

check: build/expected_frames.txt
	@test -n "$(PORT)" || { echo "no /dev/cu.usbserial-* port: is the Arty plugged in? (or PORT=...)"; exit 1; }
	$(PYTHON) check_board.py $(PORT) $(SECONDS)

clean:
	rm -rf build .Xil vivado*.jou vivado*.log

.PHONY: synth bit lint expected check_uart remote-sync remote-synth remote-bit remote-reports fpga check clean

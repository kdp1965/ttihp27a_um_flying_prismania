# The web model: Flying Prismania's picture in a browser, without simulating the chip.
#
#   make          the page, in build/site: the model as WebAssembly, the page's files, the sources it shows
#   make check    the C model against the Python model, pixel for pixel (frames from reset and both
#                 buttons), then the WebAssembly build against the C model (one checksum of 5,000 frames)
#   make time     how long a frame takes: compiled for this machine, and as WebAssembly under Node
#   make serve    serve build/site at http://localhost:8017/ (PORT=... for another)
#   make clean
#
# Needs: the Python the model runs in (numpy, Pillow), a C compiler, Emscripten (emcc) and Node.
PYTHON ?= ../../ttihp27a-um-pettit-flying-prisms/.venv-tt/bin/python
CC     ?= cc
EMCC   ?= emcc
NODE   ?= node
PORT   ?= 8017

# What the page calls in the model.
EXPORTS = _fp_init,_fp_reset,_fp_render,_fp_step,_fp_picture,_fp_rgba,_fp_frame,_fp_frame_number,_fp_light_age

MODEL   = fp_model.c fp_model.h build/fp_tables.h
SITE    = $(wildcard site/*)
SOURCES = $(wildcard ../src/*.v ../src/*.vh) ../info.yaml

all: build/site/fp_model.wasm build/site/index.html

# The model's tables, read out of the Python model.
build/fp_tables.h: gen_tables.py ../model/prismania.py
	@mkdir -p build
	$(PYTHON) gen_tables.py build/fp_tables.h

# The model compiled for this machine: the bench that the check and the timing use.
build/fp_native: $(MODEL) fp_native.c
	$(CC) -O2 -Wall -Wextra -Wno-missing-braces -Ibuild -o build/fp_native fp_model.c fp_native.c

# The model as WebAssembly: one file with nothing to import, which the page loads itself.
build/site/fp_model.wasm: $(MODEL)
	@mkdir -p build/site
	$(EMCC) -O3 -Wall -Wno-missing-braces -Ibuild fp_model.c -o build/site/fp_model.wasm --no-entry \
	    -sSTANDALONE_WASM=1 -sINITIAL_MEMORY=33554432 -sEXPORTED_FUNCTIONS=$(EXPORTS)

# The page's own files and the Verilog it shows.
build/site/index.html: $(SITE) $(SOURCES) make_site.py
	$(PYTHON) make_site.py build/site

check: build/fp_native build/site/fp_model.wasm
	$(PYTHON) check_web.py
	@./build/fp_native hash 5000 > build/hash_native.txt
	@$(NODE) time_wasm.mjs build/site/fp_model.wasm hash 5000 > build/hash_wasm.txt
	@cat build/hash_native.txt
	@cmp -s build/hash_native.txt build/hash_wasm.txt \
	    && echo "PASS: the WebAssembly build shows the same 5,000 frames as the C model" \
	    || (echo "FAIL: the WebAssembly build's checksum differs:"; cat build/hash_wasm.txt; false)

time: build/fp_native build/site/fp_model.wasm
	@echo "compiled for this machine:"
	@./build/fp_native time 2400
	@echo "as WebAssembly, under Node:"
	@$(NODE) time_wasm.mjs build/site/fp_model.wasm time 2400

serve: all
	$(PYTHON) -m http.server $(PORT) --bind 127.0.0.1 --directory build/site

clean:
	rm -rf build

.PHONY: all check time serve clean

#!/bin/sh
# check_wasm.sh [NODE]
# The WebAssembly build against the C model compiled for this machine: both render the same
# frames from reset, and one checksum of all their pictures has to be the same from each.
# Program 0 for 5,000 frames (past the wrap of the prisms' 2,048-frame loop), then every program
# from the flash and every galaxy for 1,200.
NODE=${1:-node}
FLASH=build/flash.bin
bad=0

same() {
    # same LABEL OPTION ... : the options are fp_native's (and time_wasm.mjs's), ending in "hash FRAMES"
    label=$1
    shift
    native=$(./build/fp_native "$@")
    wasm=$($NODE time_wasm.mjs build/site/fp_model.wasm "$@")
    if [ "$native" = "$wasm" ]
    then
        echo "$label: $native, the same from both"
    else
        echo "$label: the C model has $native, the WebAssembly build $wasm"
        bad=1
    fi
}

same "program 0" hash 5000
for program in 1 2 3 4 5 6 7
do
    same "program $program" flash=$FLASH program=$program hash 1200
done
for galaxy in 1 2 3
do
    same "program 7, galaxy $galaxy" flash=$FLASH program=7 galaxy=$galaxy hash 1200
done
same "cycling from program 6" flash=$FLASH program=6 cycle=1 hash 4200

if [ $bad = 0 ]
then
    echo "PASS: the WebAssembly build shows the same frames as the C model"
else
    echo "FAIL: the WebAssembly build differs from the C model"
fi
exit $bad

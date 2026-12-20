// The web model as WebAssembly, outside a browser: how long a frame takes, and (with a file
// name) the pins' picture of chosen frames, for web/check_web.py to hold against the Python model.
//
//   node time_wasm.mjs FP_MODEL.wasm time FRAMES
//   node time_wasm.mjs FP_MODEL.wasm hash FRAMES                    (one checksum of all their pictures, as fp_native's)
//   node time_wasm.mjs FP_MODEL.wasm OUT.raw FRAME [FRAME ...]      (ascending; a byte a pixel, 00rrggbb)
import { readFileSync, writeFileSync } from "node:fs";

const [wasmPath, what, ...rest] = process.argv.slice(2);
const { instance } = await WebAssembly.instantiate(readFileSync(wasmPath), {});
const model = instance.exports;
const WIDTH = 640, HEIGHT = 480;
if (model._initialize)
    model._initialize();
const started = performance.now();
model.fp_init();
const initTime = performance.now() - started;

if (what === "time") {
    const frames = Number(rest[0]);
    let total = 0, slowest = 0, slowestFrame = 0;
    for (let n = 0; n < frames; n++) {
        const before = performance.now();
        model.fp_frame(0);                                  // the picture, the canvas pixels and the step
        const took = performance.now() - before;
        total += took;
        if (took > slowest) {
            slowest = took;
            slowestFrame = n;
        }
    }
    console.log(`${frames} frames: ${(total / frames).toFixed(3)} ms a frame on average (${Math.round(1000 * frames / total)} frames a second), ` +
                `the slowest ${slowest.toFixed(3)} ms (frame ${slowestFrame}); the tables took ${initTime.toFixed(0)} ms to build`);
} else if (what === "hash") {
    const frames = Number(rest[0]);
    let hash = 2166136261;
    for (let n = 0; n < frames; n++) {
        model.fp_render();
        const picture = new Uint8Array(model.memory.buffer, model.fp_picture(), WIDTH * HEIGHT);
        for (let index = 0; index < picture.length; index++)
            hash = Math.imul(hash ^ picture[index], 16777619);
        model.fp_step(0);
    }
    console.log(`${frames} frames: checksum ${(hash >>> 0).toString(16).padStart(8, "0")}`);
} else {
    const wanted = rest.map(Number);
    const out = new Uint8Array(wanted.length * WIDTH * HEIGHT);
    let next = 0;
    for (let n = 0; next < wanted.length; n++) {
        if (n === wanted[next]) {
            model.fp_render();
            out.set(new Uint8Array(model.memory.buffer, model.fp_picture(), WIDTH * HEIGHT), next * WIDTH * HEIGHT);
            next++;
        }
        model.fp_step(0);
    }
    writeFileSync(what, out);
}

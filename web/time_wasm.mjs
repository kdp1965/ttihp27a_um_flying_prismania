// The web model as WebAssembly, outside a browser: how long a frame takes, one checksum of many
// frames to hold against the C model's (fp_native), or the pins' picture of chosen frames.
//
//   node time_wasm.mjs FP_MODEL.wasm [OPTION ...] time FRAMES
//   node time_wasm.mjs FP_MODEL.wasm [OPTION ...] hash FRAMES
//   node time_wasm.mjs FP_MODEL.wasm [OPTION ...] OUT.raw FRAME [FRAME ...]     (ascending; a byte a pixel, 00rrggbb)
//
// Options, as fp_native's: flash=IMAGE (with the fast clock, ui_in[7]), program=N, galaxy=N, cycle=1.
import { readFileSync, writeFileSync } from "node:fs";

const [wasmPath, ...words] = process.argv.slice(2);
const { instance } = await WebAssembly.instantiate(readFileSync(wasmPath), {});
const model = instance.exports;
const WIDTH = 640, HEIGHT = 480;
if (model._initialize)
    model._initialize();
const started = performance.now();
model.fp_init();
const initTime = performance.now() - started;

// The options: the chip's pins and its Pmod.
let pins = 0;
while (words.length && words[0].includes("=")) {
    const [name, value] = words.shift().split("=");
    if (name === "flash") {
        new Uint8Array(model.memory.buffer, model.fp_flash(), model.fp_flash_size()).set(readFileSync(value));
        pins |= 0x80;
    } else if (name === "program") {
        pins |= (Number(value) & 7) << 2;
    } else if (name === "galaxy") {
        pins |= (Number(value) & 2 ? 0x40 : 0) | (Number(value) & 1 ? 0x02 : 0);
    } else if (name === "cycle") {
        pins |= Number(value) ? 0x20 : 0;
    } else {
        throw new Error(`what is ${name}?`);
    }
}
const [what, ...rest] = words;
model.fp_reset(pins);

if (what === "time") {
    const frames = Number(rest[0]);
    let total = 0, slowest = 0, slowestFrame = 0;
    for (let n = 0; n < frames; n++) {
        const before = performance.now();
        model.fp_frame(pins);                               // the picture, the canvas pixels and the step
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
        model.fp_step(pins);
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
        model.fp_step(pins);
    }
    writeFileSync(what, out);
}

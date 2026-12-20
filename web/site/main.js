// Flying Prismania, the page: the model (fp_model.wasm) drawn on a canvas at the chip's frame
// rate, the ui_in pins as switches, and the design's Verilog to read beside it.
//
//   index.html                 the page as a visitor sees it
//   ...?program=3              start on a program, 0 to 7 (pins 2 to 4)
//   ...?galaxy=2               with program 7: which of its four galaxies (pins 6 and 1)
//   ...?cycle=1                play every program in turn (pin 5)
//   ...?ui=0x8c                or all eight pins at once
//   ...?benchmark=600          work out 600 frames as fast as they go and say how long a frame takes
//   ...report=1                also ask the server for benchmark_result?... (after a benchmark) and
//                              for run_result?... (after three seconds of the ordinary run), so that
//                              a server's log has the figures: how a headless browser is measured

const WIDTH = 640, HEIGHT = 480;

// 640 x 480 at 60 Hz from a 25.175 MHz clock: 800 x 525 clocks a frame, 59.94 frames a second.
const FRAMES_A_SECOND = 25175000 / (800 * 525);

// What each pin of ui_in does on the chip (src/project.v).
const PINS = ["freeze", "starburst", "program +1", "program +2", "program +4", "cycle", "galaxy", "fast clock"];
const FAST_CLOCK = 0x80;
const READ_AT_RESET = 0xFC;             // pins 2 to 7: the program, cycle, the galaxy's high bit, the clock

const PROGRAMS = ["the chip's own show", "the flock over a picture", "a directed show: fireworks, then a meteor shower",
                  "a flight down a tunnel", "the tunnel with the Tiny Tapeout logo", "bodies between the wings",
                  "a second flock, over a picture", "a spiral galaxy"];

const element = (id) => document.getElementById(id);
const say = (text) => { element("status").textContent = text; };

// ==================================================================================================
// The model and its flash
// ==================================================================================================

async function loadModel() {
    let instance;
    try {
        ({ instance } = await WebAssembly.instantiateStreaming(fetch("fp_model.wasm"), {}));
    } catch (error) {
        // A server that does not call the file application/wasm: read it whole instead.
        const bytes = await (await fetch("fp_model.wasm")).arrayBuffer();
        ({ instance } = await WebAssembly.instantiate(bytes, {}));
    }
    const model = instance.exports;
    if (model._initialize)
        model._initialize();
    model.fp_init();
    return model;
}

// A file's bytes, unpacked if they are gzip's.
async function unpacked(bytes) {
    if (bytes.length < 2 || bytes[0] !== 0x1f || bytes[1] !== 0x8b)
        return bytes;
    if (typeof DecompressionStream === "undefined")
        throw new Error("this browser cannot unpack a .gz file");
    const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"));
    return new Uint8Array(await new Response(stream).arrayBuffer());
}

// Put an image into the model's flash, as model/flash_image.py writes one for the QSPI Pmod.
// Returns false, and leaves the flash as it was, if the image is larger than the flash.
function fillFlash(model, image) {
    const size = model.fp_flash_size();
    if (image.length > size)
        return false;
    const flash = new Uint8Array(model.memory.buffer, model.fp_flash(), size);
    flash.fill(0);
    flash.set(image);
    return true;
}

// ==================================================================================================
// The pins
// ==================================================================================================

let pins = FAST_CLOCK;                  // ui_in as the switches have it: a board set up for the flash has pin 7 high

function buildSwitches(onChange) {
    const row = element("switches");
    PINS.forEach((role, number) => {
        const holder = document.createElement("div");
        holder.className = "switch";
        const button = document.createElement("button");
        button.type = "button";
        button.id = `pin${number}`;
        button.setAttribute("aria-label", `ui_in ${number}, ${role}`);
        button.title = `ui_in[${number}]: ${role} (key ${number})`;
        button.addEventListener("click", () => togglePin(number, onChange));
        const label = document.createElement("span");
        label.className = "role";
        label.textContent = role;
        holder.append(button, label);
        row.append(holder);
        showPin(number);
    });
}

function showPin(number) {
    const high = (pins >> number) & 1;
    const button = element(`pin${number}`);
    button.setAttribute("aria-pressed", high ? "true" : "false");
    button.textContent = high ? `${number} = 1` : `${number}`;
}

function togglePin(number, onChange) {
    pins ^= 1 << number;
    showPin(number);
    if (onChange)
        onChange(number);
}

// The pins a page's address asks for.
function pinsAsked(asked) {
    if (asked.has("ui"))
        return Number(asked.get("ui")) & 0xFF;
    let value = FAST_CLOCK;
    value |= (Number(asked.get("program") || 0) & 7) << 2;
    value |= asked.get("cycle") === "1" ? 0x20 : 0;
    const galaxy = Number(asked.get("galaxy") || 0);
    value |= (galaxy & 2 ? 0x40 : 0) | (galaxy & 1 ? 0x02 : 0);
    return value;
}

// ==================================================================================================
// The sources
// ==================================================================================================

const KEYWORDS = new Set(("module endmodule input output inout wire reg integer parameter localparam assign always begin end if else " +
                          "case casez casex endcase default for function endfunction generate endgenerate genvar posedge negedge " +
                          "signed automatic initial").split(" "));

const escapeHtml = (text) => text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

// Verilog as HTML: comments, strings, numbers, compiler directives and keywords get a class each.
function highlight(source) {
    const token = /(\/\/.*$)|(\/\*)|("(?:[^"\\]|\\.)*")|(`\w+)|(\b\d+'[sS]?[bBdDhHoO][0-9a-fA-F_xXzZ?]+|\b\d[\d_]*\b)|(\b[A-Za-z_]\w*\b)/g;
    let inComment = false;
    return source.replace(/\n$/, "").split("\n").map((line) => {
        let html = "", at = 0;
        const plain = (to) => {
            html += escapeHtml(line.slice(at, to));
            at = to;
        };
        const marked = (to, kind) => {
            html += `<span class="t-${kind}">${escapeHtml(line.slice(at, to))}</span>`;
            at = to;
        };
        if (inComment) {
            const end = line.indexOf("*/");
            if (end < 0) {
                marked(line.length, "comment");
            } else {
                marked(end + 2, "comment");
                inComment = false;
            }
        }
        token.lastIndex = at;
        let match;
        while (!inComment && at < line.length && (match = token.exec(line))) {
            plain(match.index);
            if (match[1]) {
                marked(line.length, "comment");
            } else if (match[2]) {
                const end = line.indexOf("*/", match.index + 2);
                if (end < 0) {
                    marked(line.length, "comment");
                    inComment = true;
                } else {
                    marked(end + 2, "comment");
                }
            } else if (match[3]) {
                marked(token.lastIndex, "string");
            } else if (match[4]) {
                marked(token.lastIndex, "directive");
            } else if (match[5]) {
                marked(token.lastIndex, "number");
            } else if (KEYWORDS.has(match[6])) {
                marked(token.lastIndex, "keyword");
            } else {
                plain(token.lastIndex);
            }
            token.lastIndex = at;
        }
        if (at < line.length)
            plain(line.length);
        return `<span class="line">${html}</span>`;
    }).join("");
}

async function showSource(path) {
    const code = element("code");
    try {
        const response = await fetch(path);
        if (!response.ok)
            throw new Error(`${response.status}`);
        code.innerHTML = highlight(await response.text());
    } catch (error) {
        code.textContent = `Could not read ${path} (${error.message}).`;
    }
    code.scrollTop = 0;
    code.scrollLeft = 0;
}

async function buildSources() {
    const select = element("file");
    let files = [];
    try {
        files = await (await fetch("sources.json")).json();
    } catch (error) {
        element("code").textContent = "The list of sources (sources.json) could not be read.";
        return;
    }
    for (const name of files) {
        const option = document.createElement("option");
        option.value = `src/${name}`;
        option.textContent = name;
        select.append(option);
    }
    select.addEventListener("change", () => showSource(select.value));
    if (files.length)
        showSource(select.value);
}

// ==================================================================================================
// The picture
// ==================================================================================================

function run(model, report) {
    const context = element("vga").getContext("2d");
    // The model's canvas pixels live in its memory at one place: the picture is put from there.
    const image = new ImageData(new Uint8ClampedArray(model.memory.buffer, model.fp_rgba(), WIDTH * HEIGHT * 4), WIDTH, HEIGHT);

    let pinsAtReset = pins;
    // What is playing, in words: the program the chip is on, or why it is not the one on the pins.
    const showProgram = () => {
        const program = model.fp_program();
        let text = `program ${program}: ${PROGRAMS[program]}`;
        if (program === 7)
            text += ` (galaxy ${((pinsAtReset >> 5) & 2) | ((pinsAtReset >> 1) & 1)})`;
        if (program !== 0 && !model.fp_flash_present())
            text = `the chip's own show: program ${program} is on the pins, but ` +
                   (pinsAtReset & FAST_CLOCK ? "the flash holds no image of ours" : "pin 7, the fast clock that the flash needs, is low");
        element("program").textContent = text;
    };
    const reset = () => {
        pinsAtReset = pins;
        model.fp_reset(pins);
        showProgram();
    };
    // The pins the chip reads only at reset: the page resets it when one of them changes.
    buildSwitches((number) => {
        if ((1 << number) & READ_AT_RESET)
            reset();
    });
    element("reset").addEventListener("click", reset);
    document.addEventListener("keydown", (event) => {
        if (event.target instanceof HTMLSelectElement || event.target instanceof HTMLInputElement || event.metaKey || event.ctrlKey || event.altKey)
            return;
        if (event.key >= "0" && event.key <= "7")
            element(`pin${event.key}`).click();
        else if (event.key === "r" || event.key === "R")
            reset();
    });

    // A flash image of the visitor's own: what model/flash_image.py writes, as it is or gzipped.
    element("image").addEventListener("change", async (event) => {
        const file = event.target.files[0];
        if (!file)
            return;
        try {
            const bytes = await unpacked(new Uint8Array(await file.arrayBuffer()));
            if (!fillFlash(model, bytes)) {
                say(`${file.name} is ${bytes.length.toLocaleString()} bytes, more than the 8 MB flash holds: the flash is as it was.`);
                return;
            }
            reset();
            say(model.fp_flash_present() || !(pins & FAST_CLOCK)
                ? `The flash now holds ${file.name} (${bytes.length.toLocaleString()} bytes).`
                : `The flash now holds ${file.name}, which does not begin with this chip's eight bytes of MAGIC: the chip's own show plays.`);
        } catch (error) {
            say(`${file.name} could not be read: ${error.message}`);
        }
    });
    reset();

    // One chip frame for every 1/59.94 s that has passed, whatever the display's own rate is:
    // a 120 Hz display draws on every other call, and a 60 Hz one on (very nearly) every call.
    let last = performance.now(), owed = 1;
    let shown = 0, spent = 0, since = last, seconds = 0;
    const draw = (now) => {
        owed += (now - last) * FRAMES_A_SECOND / 1000;
        last = now;
        if (owed > 4)
            owed = 4;                               // the page was hidden: do not run to catch up
        if (owed >= 1) {
            const before = performance.now();
            while (owed >= 2) {                     // a frame the display had no time for: step past it
                model.fp_step(pins);
                owed -= 1;
                shown++;
            }
            model.fp_frame(pins);                   // the picture, the canvas pixels, the step
            owed -= 1;
            shown++;
            spent += performance.now() - before;
            context.putImageData(image, 0, 0);
        }
        if (now - since >= 1000) {
            element("rate").textContent = (shown * 1000 / (now - since)).toFixed(1);
            element("cost").textContent = shown ? (spent / shown).toFixed(1) : "0.0";
            element("frame").textContent = model.fp_frame_number();
            showProgram();                          // (it changes by itself when the chip cycles)
            if (report && ++seconds === 3)
                fetch(`run_result?rate=${element("rate").textContent}&model_ms=${element("cost").textContent}` +
                      `&frame=${model.fp_frame_number()}&program=${model.fp_program()}&flash=${model.fp_flash_present()}`).catch(() => {});
            shown = 0;
            spent = 0;
            since = now;
        }
        requestAnimationFrame(draw);
    };
    requestAnimationFrame(draw);
}

// Work out 'frames' frames as fast as they go, and say how long a frame takes.
async function benchmark(model, frames, report) {
    const context = element("vga").getContext("2d");
    const image = new ImageData(new Uint8ClampedArray(model.memory.buffer, model.fp_rgba(), WIDTH * HEIGHT * 4), WIDTH, HEIGHT);
    model.fp_reset(pins);
    let modelTime = 0, canvasTime = 0, slowest = 0, slowestFrame = 0;
    for (let n = 0; n < frames; n++) {
        const before = performance.now();
        model.fp_frame(pins);
        const worked = performance.now();
        context.putImageData(image, 0, 0);
        const put = performance.now();
        modelTime += worked - before;
        canvasTime += put - worked;
        if (worked - before > slowest) {
            slowest = worked - before;
            slowestFrame = n;
        }
        if (n % 50 === 49) {
            say(`benchmark: frame ${n + 1} of ${frames}`);
            await new Promise((resolve) => setTimeout(resolve));
        }
    }
    const average = modelTime / frames, canvas = canvasTime / frames;
    say(`${frames} frames of program ${(pins >> 2) & 7}: ${average.toFixed(2)} ms a frame for the model on average ` +
        `(the slowest ${slowest.toFixed(2)} ms, frame ${slowestFrame}), ${canvas.toFixed(2)} ms to put it on the canvas: ` +
        `${Math.round(1000 / (average + canvas))} frames a second if nothing held it to 60`);
    if (report)
        fetch(`benchmark_result?program=${(pins >> 2) & 7}&flash=${model.fp_flash_present()}&frames=${frames}&model_ms=${average.toFixed(3)}` +
              `&slowest_ms=${slowest.toFixed(3)}&slowest_frame=${slowestFrame}&canvas_ms=${canvas.toFixed(3)}`).catch(() => {});
}

// ==================================================================================================

buildSources();
try {
    const asked = new URLSearchParams(location.search);
    pins = pinsAsked(asked);
    const model = await loadModel();
    // The flash's image: the one the Pmod is given, packed.  Without it the chip's own show plays.
    try {
        const response = await fetch("flash.bin.gz");
        if (!response.ok)
            throw new Error(`the server answered ${response.status}`);
        fillFlash(model, await unpacked(new Uint8Array(await response.arrayBuffer())));
    } catch (error) {
        say(`The flash's image could not be loaded (${error.message}): only the chip's own show plays.`);
    }
    if (asked.has("benchmark"))
        await benchmark(model, Number(asked.get("benchmark")) || 600, asked.has("report"));
    run(model, asked.has("report"));
} catch (error) {
    say(`The model could not be started: ${error.message}`);
}

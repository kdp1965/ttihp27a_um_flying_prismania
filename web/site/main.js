// Flying Prismania, the page: the model (fp_model.wasm) drawn on a canvas at the chip's frame
// rate, the ui_in pins as switches, and the design's Verilog to read beside it.
//
//   index.html                 the page as a visitor sees it
//   index.html?benchmark=600   work out 600 frames as fast as they go and say how long a frame
//                              takes
//   ...report=1                also ask the server for benchmark_result?... (after a benchmark) and
//                              for run_result?... (after three seconds of the ordinary run), so that
//                              a server's log has the figures: how a headless browser is measured

const WIDTH = 640, HEIGHT = 480;

// 640 x 480 at 60 Hz from a 25.175 MHz clock: 800 x 525 clocks a frame, 59.94 frames a second.
const FRAMES_A_SECOND = 25175000 / (800 * 525);

// What each pin of ui_in does on the chip (src/project.v).
const PINS = ["freeze", "starburst", "program +1", "program +2", "program +4", "cycle", "galaxy", "fast clock"];

const element = (id) => document.getElementById(id);

// ==================================================================================================
// The model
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

// ==================================================================================================
// The pins
// ==================================================================================================

let pins = 0;                           // ui_in as the switches have it

function buildSwitches(onChange) {
    const row = element("switches");
    PINS.forEach((role, number) => {
        const holder = document.createElement("div");
        holder.className = "switch";
        const button = document.createElement("button");
        button.type = "button";
        button.id = `pin${number}`;
        button.setAttribute("aria-pressed", "false");
        button.setAttribute("aria-label", `ui_in ${number}, ${role}`);
        button.title = `ui_in[${number}]: ${role} (key ${number})`;
        button.textContent = `${number}`;
        button.addEventListener("click", () => togglePin(number, onChange));
        const label = document.createElement("span");
        label.className = "role";
        label.textContent = role;
        holder.append(button, label);
        row.append(holder);
    });
}

function togglePin(number, onChange) {
    pins ^= 1 << number;
    const high = (pins >> number) & 1;
    const button = element(`pin${number}`);
    button.setAttribute("aria-pressed", high ? "true" : "false");
    button.textContent = high ? `${number} = 1` : `${number}`;
    if (onChange)
        onChange();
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

    const reset = () => model.fp_reset(pins);
    buildSwitches(null);
    element("reset").addEventListener("click", reset);
    document.addEventListener("keydown", (event) => {
        if (event.target instanceof HTMLSelectElement || event.metaKey || event.ctrlKey || event.altKey)
            return;
        if (event.key >= "0" && event.key <= "7")
            togglePin(Number(event.key), null);
        else if (event.key === "r" || event.key === "R")
            reset();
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
            if (report && ++seconds === 3)
                fetch(`run_result?rate=${element("rate").textContent}&model_ms=${element("cost").textContent}&frame=${model.fp_frame_number()}`).catch(() => {});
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
    model.fp_reset(0);
    let modelTime = 0, canvasTime = 0, slowest = 0, slowestFrame = 0;
    for (let n = 0; n < frames; n++) {
        const before = performance.now();
        model.fp_frame(0);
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
            element("status").textContent = `benchmark: frame ${n + 1} of ${frames}`;
            await new Promise((resolve) => setTimeout(resolve));
        }
    }
    const average = modelTime / frames, canvas = canvasTime / frames;
    element("status").textContent =
        `${frames} frames: ${average.toFixed(2)} ms a frame for the model on average (the slowest ${slowest.toFixed(2)} ms, frame ${slowestFrame}), ` +
        `${canvas.toFixed(2)} ms to put it on the canvas: ${Math.round(1000 / (average + canvas))} frames a second if nothing held it to 60`;
    if (report)
        fetch(`benchmark_result?frames=${frames}&model_ms=${average.toFixed(3)}&slowest_ms=${slowest.toFixed(3)}&slowest_frame=${slowestFrame}` +
              `&canvas_ms=${canvas.toFixed(3)}&agent=${encodeURIComponent(navigator.userAgent)}`).catch(() => {});
}

// ==================================================================================================

buildSources();
try {
    const model = await loadModel();
    const asked = new URLSearchParams(location.search);
    if (asked.has("benchmark"))
        await benchmark(model, Number(asked.get("benchmark")) || 600, asked.has("report"));
    run(model, asked.has("report"));
} catch (error) {
    element("status").textContent = `The model could not be started: ${error.message}`;
}

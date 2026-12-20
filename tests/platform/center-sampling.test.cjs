// Run with node tests/platform/center-sampling.test.cjs.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const wasm = fs.readFileSync(path.resolve(__dirname, '../../tools/preview/probe.wasm'));
const { memory, input, output, plan, initial, sample } =
    new WebAssembly.Instance(new WebAssembly.Module(wasm)).exports;
const width = 448, height = 720;
const columns = Number(process.argv[2] || 56);
assert.ok([56, 112, 168].includes(columns));
const rows = columns * 45 / 28;
const frame = new Uint8Array(memory.buffer, input(), width * height * 4);
const metadata = new Uint8Array(memory.buffer, plan(), columns * rows * 4);
const field = new Uint8Array(memory.buffer, output(), columns * rows * 3);

function setPixel(x, y, rgb) {
    const at = 4 * (y * width + x);
    frame[at] = rgb[2];
    frame[at + 1] = rgb[1];
    frame[at + 2] = rgb[0];
    frame[at + 3] = 255;
}

function compose(background, covered) {
    function passAt(x, y) {
        return covered && x >= 104 && x < 256 && y >= 96 && y < 272 ? 0 : 128;
    }
    for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
        const pass = passAt(x, y), ink = pass ? 44 : 232;
        setPixel(x, y, background.map(v => ink + Math.round(v * pass / 255)));
    }
    // Integrate each tap by its overlap with the output cell in tap units.
    const scale = width / (2 * columns);
    for (let y = 0; y < rows; y++) for (let x = 0; x < columns; x++) {
        let ink = 0, opacity = 0;
        const x0 = x * scale, x1 = (x+1) * scale;
        const y0 = y * scale, y1 = (y+1) * scale;
        for (let j = Math.floor(y0); j < y1; j++) for (let i = Math.floor(x0); i < x1; i++) {
            const weight = (Math.min(i+1,x1)-Math.max(i,x0)) * (Math.min(j+1,y1)-Math.max(j,y0));
            const pass = passAt(2*i+1,2*j+1);
            ink += weight * (pass ? 44 : 232);
            opacity += weight * (255-pass);
        }
        const value = Math.round(ink/(scale*scale));
        metadata.set([value,value,value,Math.round(opacity/(scale*scale))],4*(y*columns+x));
    }
}

function stampPhaseZero() {
    for (let i = 0; i < 16; i++) {
        const x = 129 + 64*(i%4), y = 97 + 64*Math.floor(i/4);
        const sign = i < 8 ? 1 : -1;
        for (const [offset, delta] of [[0, 3*sign], [2, -3*sign]]) {
            const index = 4 * (y*width + x + offset);
            for (let c = 0; c < 3; c++) frame[index+c] += delta;
        }
    }
}

compose([96, 96, 96], false);
assert.equal(initial(columns), 1);
for (const rgb of [[206, 36, 80], [22, 105, 194]]) {
    compose(rgb, true);
    assert.equal(sample(0, columns), 0, 'capture from an unmarked frame');
    stampPhaseZero();
    assert.equal(sample(0, columns), 2);
    for (let i = 0; i < field.length; i++) {
        assert.ok(Math.abs(field[i] - rgb[i%3]) <= 2, 'stale or spurious colour after a cut');
    }
}
// A repeatable app gradient used to hide all the sync marks even though
// the submitted frame was visible. Its unmarked neighbour has the same slope.
compose([120, 120, 120], false);
for (let i = 0; i < 16; i++) {
    const x = 129 + 64*(i%4), y = 97 + 64*Math.floor(i/4);
    for (let row = y; row <= y+1; row++) {
        const at = 4 * (row*width + x);
        for (let c = 0; c < 3; c++) frame[at+c] += 14;
    }
}
stampPhaseZero();
assert.equal(sample(3, columns), 0, 'frame from a different phase');
assert.equal(sample(0, columns), 2, 'marked frame over a gradient');
compose([0, 0, 0], true);
stampPhaseZero();
assert.equal(sample(0, columns), 1, 'dark capture');


if (process.argv[2] === undefined) {
    for (const grid of ['112','168'])
        require('node:child_process').execFileSync(process.execPath,[__filename,grid],{stdio:'inherit'});
}

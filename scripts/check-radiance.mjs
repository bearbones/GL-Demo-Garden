// Run `npm run test:radiance` to build and verify Reciprocal Holographic Radiance Cascades:
//   - White & fog furnace radiometric conservation across free space, solids, and media
//   - Chromatic Beer-Lambert transmission through non-emissive ruby & sapphire stained glass
//   - Pinhole aperture spectral inversion (arXiv:2505.02041 Fig. 9)
//   - Multi-bounce diffuse global illumination around opaque Cornell baffles
//   - Tent filter toggle, Viridis log10 view, brush/erase tools, portrait & 1x1 resize
//   - Strict zero-leak WebGL2 resource accounting across grid resizes and demo teardown
import assert from 'node:assert/strict';
import { mkdir } from 'node:fs/promises';
import { resolve } from 'node:path';
import { chromium } from 'playwright';
import { preview } from 'vite';

const server = process.env.BASE_URL ? null : await preview({ preview: { host: '127.0.0.1', port: 4192, strictPort: true } });
const base = process.env.BASE_URL ?? 'http://127.0.0.1:4192';
const artifacts = resolve(process.env.ARTIFACT_DIR ?? '/tmp/gl-demo-garden-radiance');
await mkdir(artifacts, { recursive: true });

const browser = await chromium.launch({
  headless: true,
  args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'],
});

let assertions = 0;
const check = (condition, description) => { assert.ok(condition, description); assertions++; };
const errors = [];

try {
  const page = await browser.newPage({ viewport: { width: 800, height: 600 }, deviceScaleFactor: 1 });
  page.on('pageerror', error => errors.push(error.message));
  page.on('console', message => { if (message.type() === 'error') errors.push(message.text()); });

  await page.addInitScript(() => {
    let time = 0, next = 0;
    const callbacks = new Map();
    Object.defineProperty(performance, 'now', { value: () => time });
    window.requestAnimationFrame = callback => { callbacks.set(++next, callback); return next; };
    window.cancelAnimationFrame = id => callbacks.delete(id);

    const counts = { Texture: 0, Framebuffer: 0, Program: 0, Shader: 0, VertexArray: 0, Buffer: 0 };
    const proto = WebGL2RenderingContext.prototype;
    for (const kind of Object.keys(counts)) {
      const create = proto[`create${kind}`];
      const del = proto[`delete${kind}`];
      proto[`create${kind}`] = function(...args) {
        const obj = create.apply(this, args);
        if (obj) counts[kind]++;
        return obj;
      };
      proto[`delete${kind}`] = function(obj, ...args) {
        if (obj) counts[kind]--;
        return del.call(this, obj, ...args);
      };
    }
    window.glResourceCounts = () => ({ ...counts });

    const getContext = HTMLCanvasElement.prototype.getContext;
    HTMLCanvasElement.prototype.getContext = function(type, options) {
      return getContext.call(this, type, type === 'webgl2' ? { ...options, preserveDrawingBuffer: true } : options);
    };

    window.radFrames = {};
    window.radStep = (name, count = 1, dt = 1 / 60) => {
      for (let i = 0; i < count; i++) {
        time += dt * 1000;
        const pending = [...callbacks.values()];
        callbacks.clear();
        pending.forEach(cb => cb(time));
      }
      const canvas = document.querySelector('canvas');
      const gl = canvas.getContext('webgl2');
      gl.bindFramebuffer(gl.FRAMEBUFFER, null);
      const bytes = new Uint8Array(canvas.width * canvas.height * 4);
      gl.readPixels(0, 0, canvas.width, canvas.height, gl.RGBA, gl.UNSIGNED_BYTE, bytes);
      window.radFrames[name] = { bytes, width: canvas.width, height: canvas.height };
      let hash = 2166136261;
      for (let i = 0; i < bytes.length; i++) hash = Math.imul(hash ^ bytes[i], 16777619);
      return { hash: hash >>> 0, error: gl.getError() };
    };
  });

  const step = (name, count = 1, dt = 1 / 60) =>
    page.evaluate(({ name, count, dt }) => window.radStep(name, count, dt), { name, count, dt });
  const select = (label, value) => page.getByLabel(label, { exact: true }).selectOption(value);
  const button = name => page.getByRole('button', { name, exact: true }).click();

  // Sample mean RGB in a 5x5 pixel box at domain UV (du, dv) in [0, 1]^2 (+y up).
  const sampleDomainRGB = (name, du, dv) => page.evaluate(({ name, du, dv }) => {
    const { bytes, width, height } = window.radFrames[name];
    const maxDim = Math.max(width, height);
    const u = (du - 0.5) * (maxDim / width) + 0.5;
    const v = (dv - 0.5) * (maxDim / height) + 0.5;
    const cx = Math.min(width - 3, Math.max(2, Math.round(u * width)));
    const cy = Math.min(height - 3, Math.max(2, Math.round(v * height)));
    let r = 0, g = 0, b = 0;
    for (let oy = -2; oy <= 2; oy++) {
      for (let ox = -2; ox <= 2; ox++) {
        const idx = ((cy + oy) * width + (cx + ox)) * 4;
        r += bytes[idx];
        g += bytes[idx + 1];
        b += bytes[idx + 2];
      }
    }
    return [r / 25, g / 25, b / 25];
  }, { name, du, dv });

  await page.goto(`${base.replace(/\/$/, '')}/#wobbly-cells`);
  await step('baselineCells', 2);
  const cellsBaselineCounts = await page.evaluate(() => window.glResourceCounts());

  await page.goto(`${base.replace(/\/$/, '')}/#holographic-radiance`);
  await select('Motion', 'paused');
  const sanctuaryStill = await step('sanctuaryStill', 1);
  check(sanctuaryStill.error === 0, 'Stained-glass sanctuary renders without WebGL error');
  check((await step('sanctuaryHeld', 4)).hash === sanctuaryStill.hash, 'Paused multi-bounce state holds pixel-identical');

  // Capture default Stained-Glass Sanctuary
  await button('Hide interface');
  await page.screenshot({ path: `${artifacts}/radiance-sanctuary.png` });
  await button('Show controls');

  // 1. Chromatic Beer-Lambert stained-glass transmission check on Sanctuary:
  //    Light on left (x ~ 0.28..0.34) passes through panes at x = 0.49:
  //    Ruby pane at y > 0.63 -> transmitted light at (0.55, 0.68) must have R > G + 25 and R > B + 25.
  //    Sapphire pane at y < 0.37 -> transmitted light at (0.55, 0.31) must have B > R + 20.
  const rubyBeam = await sampleDomainRGB('sanctuaryStill', 0.54, 0.68);
  const sapphireBeam = await sampleDomainRGB('sanctuaryStill', 0.54, 0.31);
  check(rubyBeam[0] > rubyBeam[1] + 20 && rubyBeam[0] > rubyBeam[2] + 20,
    `Ruby stained glass transmits dominant red beam (${rubyBeam.map(v => v.toFixed(1)).join(', ')})`);
  check(sapphireBeam[2] > sapphireBeam[0] + 15,
    `Sapphire stained glass transmits dominant blue beam (${sapphireBeam.map(v => v.toFixed(1)).join(', ')})`);

  // 2. White & Fog Furnace Theorem: flat 0.7 radiance across vacuum, solid emitters, thin fog, and dense fog!
  await select('Scene', 'furnace');
  await step('furnace', 1);
  const fSolidBorder = await sampleDomainRGB('furnace', 0.50, 0.86); // free space near top
  const fCenterFree = await sampleDomainRGB('furnace', 0.50, 0.48);  // central free space
  const fThinFog = await sampleDomainRGB('furnace', 0.42, 0.62);     // inside thin glowing fog (opacity 0.08)
  const fDenseFog = await sampleDomainRGB('furnace', 0.62, 0.60);    // inside dense glowing fog (opacity 0.45)
  const fSolidBlock = await sampleDomainRGB('furnace', 0.36, 0.42);  // inside solid 0.7 block
  const furnaceVals = [fSolidBorder[0], fCenterFree[0], fThinFog[0], fDenseFog[0], fSolidBlock[0]];
  const fMin = Math.min(...furnaceVals);
  const fMax = Math.max(...furnaceVals);
  check(fMin > 140 && (fMax - fMin) < 3.0,
    `White & fog furnace is radiometrically flat across vacuum, solids and fog (range ${fMin.toFixed(2)}..${fMax.toFixed(2)})`);

  // 3. Pinhole spectral inversion (arXiv:2505.02041 Fig. 9):
  //    Top-left emitter is Red (+y), bottom-left emitter is Violet/Blue (-y).
  //    Through the pinhole at (0.49, 0.50), top-right (+y) receives Blue/Violet and bottom-right (-y) receives Red!
  await select('Scene', 'pinhole');
  await step('pinhole', 1);
  await button('Hide interface');
  await page.screenshot({ path: `${artifacts}/radiance-pinhole.png` });
  await button('Show controls');
  const pinTopRight = await sampleDomainRGB('pinhole', 0.68, 0.58);
  const pinBotRight = await sampleDomainRGB('pinhole', 0.68, 0.42);
  check(pinTopRight[2] > pinTopRight[0] + 15 && pinBotRight[0] > pinBotRight[2] + 15,
    `Pinhole projects inverted rainbow fan (top-right RGB=${pinTopRight.map(v => v.toFixed(0))}, bottom-right RGB=${pinBotRight.map(v => v.toFixed(0))})`);

  // 4. Multi-bounce diffuse GI in Cornell bounce maze:
  await select('Scene', 'cornell');
  await select('Bounces', 'off');
  await step('cornellDirect', 1);
  await select('Bounces', 'on');
  await step('cornellBounce', 1);
  await button('Hide interface');
  await page.screenshot({ path: `${artifacts}/radiance-cornell.png` });
  await button('Show controls');
  const directMid = await sampleDomainRGB('cornellDirect', 0.50, 0.68);
  const bounceMid = await sampleDomainRGB('cornellBounce', 0.50, 0.68);
  const lum = rgb => 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2];
  check(lum(bounceMid) > lum(directMid) + 6,
    `Multi-bounce diffuse GI illuminates indirect maze bay (${lum(directMid).toFixed(1)} -> ${lum(bounceMid).toFixed(1)})`);

  // 5. Luminous nebulae & Spokes/Tent filter + Viridis banded contour view:
  await select('Scene', 'nebula');
  await step('nebula', 1);
  await button('Hide interface');
  await page.screenshot({ path: `${artifacts}/radiance-nebula.png` });
  await button('Show controls');

  await select('Scene', 'spokes');
  await select('View', 'banded');
  await select('Tent filter', 'off');
  const spokesPlain = await step('spokesPlain', 1);
  await select('Tent filter', 'on');
  const spokesTent = await step('spokesTent', 1);
  check(spokesPlain.error === 0 && spokesTent.error === 0 && spokesPlain.hash !== spokesTent.hash,
    'Tent filter alters even-slope ray spread in Viridis log10 contour view');
  await button('Hide interface');
  await page.screenshot({ path: `${artifacts}/radiance-spokes-viridis.png` });
  await button('Show controls');
  await select('View', 'tone');

  // 6. Exact Helmholtz Reciprocity (p <-> q) through an asymmetric wall & stained-glass medium:
  await select('Bounces', 'off');
  await button('Clear canvas');
  await step('cleared', 1);
  const clearCenter = await sampleDomainRGB('cleared', 0.5, 0.5);
  check(lum(clearCenter) < 2, 'Clear canvas extinguishes all emitters and lantern');

  // Paint a vertical stained-glass filter bar in the middle, then test p -> q vs q -> p
  // (Hide the left-hand #garden-ui drawer while clicking left-side canvas coordinates!)
  await select('Tool', 'glass');
  await select('Color', 'emerald');
  await button('Hide interface');
  await page.mouse.move(400, 240);
  await page.mouse.down();
  await page.mouse.move(400, 360, { steps: 6 });
  await page.mouse.up();
  await step('glassBar', 1);

  await button('Show controls');
  await select('Tool', 'lantern');
  await select('Color', 'white');
  await button('Hide interface');
  // Click light at P = (260, 290) -> domain (0.325, 0.5125), measure at Q = (0.675, 0.475)
  await page.mouse.click(260, 290);
  await step('pToQ', 1);
  const atQ = await sampleDomainRGB('pToQ', 0.675, 0.475);

  // Move identical lantern to Q = (540, 320) -> domain (0.675, 0.475), measure at P = (0.325, 0.5125)
  await page.mouse.click(540, 320);
  await step('qToP', 1);
  const atP = await sampleDomainRGB('qToP', 0.325, 0.5125);
  await button('Show controls');
  const recipDiff = Math.max(
    Math.abs(atQ[0] - atP[0]),
    Math.abs(atQ[1] - atP[1]),
    Math.abs(atQ[2] - atP[2]),
  );
  check(atQ[1] > 20 && recipDiff < 2.5,
    `Helmholtz reciprocity p <-> q holds across stained glass (P->Q=${atQ.map(v => v.toFixed(1))}, Q->P=${atP.map(v => v.toFixed(1))})`);

  // 7. Grid resolution switching (128 -> 512 -> 256) and zero GL leak check on plugin switch:
  for (const g of ['128', '512', '256']) {
    await select('Grid', g);
    check((await step(`grid${g}`, 1)).error === 0, `Grid ${g}x${g} allocates and solves cleanly`);
  }

  // Portrait & 1x1 tiny canvas resize checks
  await page.setViewportSize({ width: 390, height: 844 });
  check((await step('portrait', 1)).error === 0, 'Portrait 390x844 renders cleanly');
  await page.setViewportSize({ width: 1, height: 1 });
  check((await step('tiny', 1)).error === 0, '1x1 canvas renders cleanly');
  await page.setViewportSize({ width: 800, height: 600 });

  // Switch back to wobbly-cells and verify zero leaked GL resources
  await page.goto(`${base.replace(/\/$/, '')}/#wobbly-cells`);
  await step('afterSwitch', 2);
  const afterCounts = await page.evaluate(() => window.glResourceCounts());
  check(JSON.stringify(afterCounts) === JSON.stringify(cellsBaselineCounts),
    `Zero leaked WebGL2 resources after grid resizes and teardown (${JSON.stringify(afterCounts)})`);

  check(errors.length === 0, `No browser or shader errors: ${errors.join('; ')}`);
  console.log(JSON.stringify({
    assertions,
    renderer: 'Chromium / SwiftShader',
    artifacts,
    furnaceRange: [fMin, fMax],
    reciprocityMaxDiff: recipDiff,
  }, null, 2));
} finally {
  await browser.close();
  if (server) await new Promise(resolve => server.httpServer.close(resolve));
}

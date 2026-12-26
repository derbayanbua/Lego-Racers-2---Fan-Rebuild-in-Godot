// Rebuild-Upscaler fuer den bereits migrierten Originaltexturkorpus.
//
// Quelle ist AUSSCHLIESSLICH assets/imported_private/original-textures-v1
// (verlustfrei dekodierte .rgba8-Raster, Level 0). Das Original unter
// dem Originalordner wird hier nicht geoeffnet.
//
// Verfahren: separables Lanczos-3 in LINEAREM Licht mit premultipliziertem
// Alpha. sRGB->linear vor dem Filtern, linear->sRGB danach; dadurch keine
// Abdunklung und keine Farbsaeume an transparenten Kanten. Ganzzahliger
// Faktor, Seitenverhaeltnis exakt erhalten.
//
// Kachelerkennung: Texturen, deren gegenueberliegende Raender statistisch wie
// benachbarte Innenspalten/-zeilen aussehen, werden mit WRAP gefiltert, alle
// anderen mit CLAMP. Die Entscheidung steht pro Textur im Manifest.
//
// GRENZEN: Das ist eine REBUILD-Rekonstruktion von Zwischenpixeln, keine
// Originalauflösung und keine Originalparitaet. Der Originalinhalt wird
// interpoliert, nicht ergaenzt - es entstehen keine neuen echten Details.
// Keine Material-, Sampler-, Gamma- oder UV-Bindung behauptet. Private
// Originalabkoemmlinge: bleiben unter assets/imported_private (gitignoriert)
// und gehoeren nicht in Export, Commit oder Veroeffentlichung.
import fs from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {createHash} from 'node:crypto';
import {Worker, isMainThread, parentPort, workerData} from 'node:worker_threads';
import {availableParallelism} from 'node:os';
import {encodePngRgba} from './import_preview_images.mjs';

export const DEFAULT_FACTOR = 4;
export const DEFAULT_MAX_SIZE = 4096;
const SUPPORT = 3; // Lanczos-3

const sha256 = buffer => createHash('sha256').update(buffer).digest('hex');

// ---------- Farbraum ----------
const SRGB_TO_LINEAR = new Float32Array(256);
for (let i = 0; i < 256; i++) {
  const c = i / 255;
  SRGB_TO_LINEAR[i] = c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
}
// Feine Ruecktabelle: 4096 Stuetzstellen in linear, Index per Rundung.
const LINEAR_TO_SRGB = new Uint8Array(4097);
for (let i = 0; i <= 4096; i++) {
  const c = i / 4096;
  const s = c <= 0.0031308 ? c * 12.92 : 1.055 * Math.pow(c, 1 / 2.4) - 0.055;
  LINEAR_TO_SRGB[i] = Math.max(0, Math.min(255, Math.round(s * 255)));
}
const toSrgb = v => LINEAR_TO_SRGB[v <= 0 ? 0 : v >= 1 ? 4096 : (v * 4096 + 0.5) | 0];

// ---------- Filterkern ----------
function lanczos(x) {
  if (x === 0) return 1;
  const a = Math.abs(x);
  if (a >= SUPPORT) return 0;
  const px = Math.PI * a, pxa = px / SUPPORT;
  return (Math.sin(px) / px) * (Math.sin(pxa) / pxa);
}

// Gewichte fuer eine Achse. Bei Vergroesserung bleibt der Kern in QUELLabstaenden.
// Mapping: Zielzentrum -> Quellkoordinate (dst + 0.5) / factor - 0.5.
function axisWeights(srcLength, dstLength, wrap) {
  const scale = dstLength / srcLength, rows = [];
  for (let d = 0; d < dstLength; d++) {
    const center = (d + 0.5) / scale - 0.5;
    const first = Math.ceil(center - SUPPORT), last = Math.floor(center + SUPPORT);
    const idx = [], wts = [];
    let sum = 0;
    for (let s = first; s <= last; s++) {
      const w = lanczos(s - center);
      if (w === 0) continue;
      let src = s;
      if (wrap) src = ((src % srcLength) + srcLength) % srcLength;
      else src = src < 0 ? 0 : src >= srcLength ? srcLength - 1 : src;
      idx.push(src); wts.push(w); sum += w;
    }
    // Normieren: Summe 1 verhindert Helligkeitsdrift an den Raendern.
    if (sum !== 0) for (let i = 0; i < wts.length; i++) wts[i] /= sum;
    rows.push({idx, wts});
  }
  return rows;
}

// ---------- Kachelerkennung ----------
// Vergleicht den Rand-zu-Rand-Uebergang mit dem typischen Innenuebergang.
// Kachelt die Textur, ist der Sprung ueber die Naht nicht groesser als innen.
function detectWrap(rgba, width, height) {
  const at = (x, y) => (y * width + x) * 4;
  const diff = (a, b) => {
    let s = 0;
    for (let c = 0; c < 4; c++) s += Math.abs(rgba[a + c] - rgba[b + c]);
    return s / 4;
  };
  const axis = (len, other, edgeA, edgeB, innerA, innerB) => {
    if (len < 4 || other < 1) return null;
    let seam = 0, inner = 0;
    for (let i = 0; i < other; i++) {
      seam += diff(edgeA(i), edgeB(i));
      inner += diff(innerA(i), innerB(i));
    }
    seam /= other; inner /= other;
    // Toleranz: Naht darf den Innenkontrast leicht ueberschreiten.
    return {seam, inner, tiles: seam <= inner * 1.5 + 2};
  };
  const h = axis(width, height,
    y => at(width - 1, y), y => at(0, y),
    y => at(0, y), y => at(1, y));
  const v = axis(height, width,
    x => at(x, height - 1), x => at(x, 0),
    x => at(x, 0), x => at(x, 1));
  const tiles = Boolean(h && v && h.tiles && v.tiles);
  return {wrap: tiles, horizontal: h, vertical: v};
}

// ---------- Kernoperation ----------
export function upscaleRgba(rgba, width, height, factor, {wrap = false} = {}) {
  if (!Buffer.isBuffer(rgba) && !(rgba instanceof Uint8Array)) throw Error('RGBA_BUFFER_REQUIRED');
  if (!Number.isInteger(width) || !Number.isInteger(height) || width < 1 || height < 1) throw Error('INVALID_DIMENSIONS');
  if (rgba.length !== width * height * 4) throw Error('RGBA_LENGTH_MISMATCH');
  if (!Number.isInteger(factor) || factor < 1) throw Error('INVALID_FACTOR');
  const dw = width * factor, dh = height * factor;
  if (factor === 1) return {rgba: Buffer.from(rgba), width, height};

  // 1) sRGB -> linear, Alpha premultiplizieren.
  const lin = new Float32Array(width * height * 4);
  for (let i = 0, n = width * height; i < n; i++) {
    const o = i * 4, a = rgba[o + 3] / 255;
    lin[o] = SRGB_TO_LINEAR[rgba[o]] * a;
    lin[o + 1] = SRGB_TO_LINEAR[rgba[o + 1]] * a;
    lin[o + 2] = SRGB_TO_LINEAR[rgba[o + 2]] * a;
    lin[o + 3] = a;
  }

  // 2) Horizontal: (width,height) -> (dw,height)
  const hw = axisWeights(width, dw, wrap);
  const mid = new Float32Array(dw * height * 4);
  for (let y = 0; y < height; y++) {
    const rowBase = y * width * 4, outBase = y * dw * 4;
    for (let x = 0; x < dw; x++) {
      const {idx, wts} = hw[x];
      let r = 0, g = 0, b = 0, a = 0;
      for (let k = 0; k < idx.length; k++) {
        const o = rowBase + idx[k] * 4, w = wts[k];
        r += lin[o] * w; g += lin[o + 1] * w; b += lin[o + 2] * w; a += lin[o + 3] * w;
      }
      const o = outBase + x * 4;
      mid[o] = r; mid[o + 1] = g; mid[o + 2] = b; mid[o + 3] = a;
    }
  }

  // 3) Vertikal: (dw,height) -> (dw,dh)
  const vw = axisWeights(height, dh, wrap);
  const out = Buffer.alloc(dw * dh * 4);
  for (let y = 0; y < dh; y++) {
    const {idx, wts} = vw[y], outBase = y * dw * 4;
    for (let x = 0; x < dw; x++) {
      let r = 0, g = 0, b = 0, a = 0;
      for (let k = 0; k < idx.length; k++) {
        const o = (idx[k] * dw + x) * 4, w = wts[k];
        r += mid[o] * w; g += mid[o + 1] * w; b += mid[o + 2] * w; a += mid[o + 3] * w;
      }
      // 4) Unpremultiply, linear -> sRGB.
      const o = outBase + x * 4;
      const alpha = a <= 0 ? 0 : a >= 1 ? 1 : a;
      if (alpha <= 0) { out[o] = 0; out[o + 1] = 0; out[o + 2] = 0; out[o + 3] = 0; continue; }
      out[o] = toSrgb(r / alpha);
      out[o + 1] = toSrgb(g / alpha);
      out[o + 2] = toSrgb(b / alpha);
      out[o + 3] = Math.round(alpha * 255);
    }
  }
  return {rgba: out, width: dw, height: dh};
}

// Effektiver Faktor unter der Kantenlaengenschranke, mindestens 1.
export function effectiveFactor(width, height, factor, maxSize) {
  const longest = Math.max(width, height);
  if (longest * factor <= maxSize) return factor;
  return Math.max(1, Math.floor(maxSize / longest));
}

// ---------- Worker ----------
async function runJobs(jobs, sourceRoot, destRoot) {
  const results = [];
  for (const job of jobs) {
    const raw = await fs.readFile(path.join(sourceRoot, job.rgba8File));
    if (raw.length !== job.width * job.height * 4) throw Error('SOURCE_RGBA_LENGTH_MISMATCH:' + job.rgba8File);
    const detection = detectWrap(raw, job.width, job.height);
    const factor = effectiveFactor(job.width, job.height, job.factor, job.maxSize);
    const up = upscaleRgba(raw, job.width, job.height, factor, {wrap: detection.wrap});
    const png = encodePngRgba(up.rgba, up.width, up.height);
    const file = 'pixels/' + up.width + 'x' + up.height + '-' + job.sourceSha + '.png';
    job.outWidth = up.width; job.outHeight = up.height;
    await fs.mkdir(path.dirname(path.join(destRoot, file)), {recursive: true});
    await fs.writeFile(path.join(destRoot, file), png);
    results.push({
      key: job.key,
      source_sha256: job.sourceSha,
      source_width: job.width,
      source_height: job.height,
      applied_factor: factor,
      requested_factor: job.factor,
      capped: factor !== job.factor,
      width: up.width,
      height: up.height,
      edge_mode: detection.wrap ? 'WRAP' : 'CLAMP',
      tile_metrics: {
        horizontal_seam: detection.horizontal ? Number(detection.horizontal.seam.toFixed(3)) : null,
        horizontal_inner: detection.horizontal ? Number(detection.horizontal.inner.toFixed(3)) : null,
        vertical_seam: detection.vertical ? Number(detection.vertical.seam.toFixed(3)) : null,
        vertical_inner: detection.vertical ? Number(detection.vertical.inner.toFixed(3)) : null
      },
      png_file: file,
      png: {bytes: png.length, sha256: sha256(png)}
    });
  }
  return results;
}

if (!isMainThread && workerData && workerData.role === 'upscale') {
  const out = await runJobs(workerData.jobs, workerData.sourceRoot, workerData.destRoot);
  parentPort.postMessage(out);
}

// ---------- Hauptlauf ----------
export async function upscaleOriginalTextures({
  source, output, factor = DEFAULT_FACTOR, maxSize = DEFAULT_MAX_SIZE, limit = 0,
  workers = 0, progress = () => {}
}) {
  const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const privateRoot = path.join(project, 'assets/imported_private');
  const sourceRoot = path.resolve(source), destRoot = path.resolve(output);
  if (path.dirname(destRoot) !== privateRoot) throw Error('Output must be a direct private bundle under assets/imported_private');
  if (!Number.isInteger(factor) || factor < 2 || factor > 16) throw Error('factor must be an integer 2..16');
  if (!Number.isInteger(maxSize) || maxSize < 64 || maxSize > 16384) throw Error('maxSize must be an integer 64..16384');

  const manifest = JSON.parse(await fs.readFile(path.join(sourceRoot, 'manifest.json'), 'utf8'));
  if (manifest.status !== 'ORIGINAL_TEXTURE_CORPUS_RASTER_MIGRATION') throw Error('UNEXPECTED_SOURCE_BUNDLE_STATUS');

  // Der Faktor wird je QUELLE aus Level 0 bestimmt und dann auf alle ihre Stufen
  // angewandt - sonst verschoeben sich die Verhaeltnisse innerhalb einer Mipkette.
  let sources = manifest.entries.filter(entry => Array.isArray(entry.levels) && entry.levels.length);
  if (limit > 0) sources = sources.slice(0, limit);
  const unique = new Map();
  const plan = sources.map(entry => {
    const l0 = entry.levels[0];
    const applied = effectiveFactor(l0.width, l0.height, factor, maxSize);
    const levels = entry.levels.map(level => {
      // Gleiches Raster bei gleichem Faktor nur einmal rechnen. Die Masse MUESSEN
      // in den Schluessel: ein einfarbiges 2x2, 4x1 und 1x4 haben identische Bytes
      // und damit denselben SHA, sind aber verschiedene Bilder.
      const key = level.rgba8.sha256 + '|' + level.width + 'x' + level.height + '|' + applied;
      if (!unique.has(key)) unique.set(key, {key, sourceSha: level.rgba8.sha256, rgba8File: level.rgba8.file, width: level.width, height: level.height, factor: applied, maxSize: Number.MAX_SAFE_INTEGER});
      return {level, key};
    });
    return {entry, applied, levels};
  });
  const jobs = [...unique.values()].sort((a, b) => b.width * b.height - a.width * a.height); // Grosse zuerst

  await fs.mkdir(destRoot, {recursive: false});
  await fs.writeFile(path.join(destRoot, '.gdignore'), '');

  const poolSize = Math.max(1, Math.min(workers || Math.max(1, availableParallelism() - 1), jobs.length));
  const slices = Array.from({length: poolSize}, () => []);
  jobs.forEach((job, i) => slices[i % poolSize].push(job)); // Round robin ueber groessensortierte Liste
  const started = Date.now();
  let done = 0;
  const self = fileURLToPath(import.meta.url);
  const results = (await Promise.all(slices.filter(s => s.length).map(slice => new Promise((resolve, reject) => {
    const worker = new Worker(self, {workerData: {role: 'upscale', jobs: slice, sourceRoot, destRoot}});
    worker.on('message', value => { done += slice.length; progress({done, total: jobs.length, seconds: (Date.now() - started) / 1000}); resolve(value); });
    worker.on('error', reject);
    worker.on('exit', code => { if (code !== 0) reject(Error('WORKER_EXIT_' + code)); });
  })))).flat();

  const byKey = new Map(results.map(r => [r.key, r]));
  const outputBytes = results.reduce((sum, r) => sum + r.png.bytes, 0);
  const wrapped = results.filter(r => r.edge_mode === 'WRAP').length;
  const capped = plan.filter(p => p.applied !== factor).length;

  // Drop-in-Form: gleiche Huelle wie das Quellbundle, damit
  // assets/original_texture_corpus.gd das Bundle ohne Codeaenderung liest.
  const entries = plan.map(({entry, applied, levels}) => ({
    id: entry.id,
    source: entry.source,
    kind: entry.kind,
    decode_status: 'REBUILD_UPSCALED_FROM_LOSSLESS_RASTER',
    rebuild_upscale: {
      applied_factor: applied,
      requested_factor: factor,
      capped_by_max_edge: applied !== factor,
      filter: 'LANCZOS3',
      edge_mode: byKey.get(levels[0].key).edge_mode
    },
    metadata: {
      ...(entry.metadata || {}),
      width: byKey.get(levels[0].key).width,
      height: byKey.get(levels[0].key).height,
      original_width: entry.levels[0].width,
      original_height: entry.levels[0].height,
      rebuild_upscaled: true,
      original_resolution_parity_verified: false
    },
    levels: levels.map(({level, key}, index) => {
      const r = byKey.get(key);
      return {
        level: index,
        width: r.width,
        height: r.height,
        original_width: level.width,
        original_height: level.height,
        edge_mode: r.edge_mode,
        png: {file: r.png_file, bytes: r.png.bytes, sha256: r.png.sha256}
      };
    })
  }));

  const out = {
    schema_version: 1,
    status: 'ORIGINAL_TEXTURE_CORPUS_REBUILD_UPSCALE',
    drop_in_for: 'assets/original_texture_corpus.gd (LEGO_RACERS2_TEXTURE_CORPUS)',
    source_bundle: {
      path: 'assets/imported_private/' + path.basename(sourceRoot),
      source_inventory_sha256: manifest.source_inventory_sha256,
      status: manifest.status
    },
    parameters: {
      requested_factor: factor,
      max_edge_pixels: maxSize,
      filter: 'LANCZOS3',
      kernel_support_source_pixels: SUPPORT,
      color_space: 'SRGB_DECODE_LINEAR_RESAMPLE_SRGB_ENCODE',
      alpha: 'PREMULTIPLIED_DURING_RESAMPLE',
      edge_modes_observed: {WRAP: wrapped, CLAMP: results.length - wrapped},
      level_scope: 'ALL_STORED_LEVELS'
    },
    counts: {
      // "discovered" ist Pflichtfeld des Lesers und muss entries.length entsprechen.
      discovered: entries.length,
      sources: entries.length,
      unique_rasters_upscaled: results.length,
      stored_levels: entries.reduce((sum, e) => sum + e.levels.length, 0),
      capped_sources: capped,
      output_png_bytes: outputBytes,
      elapsed_seconds: Number(((Date.now() - started) / 1000).toFixed(1))
    },
    original_material_binding_verified: false,
    original_renderer_parity_verified: false,
    original_resolution_parity_verified: false,
    limitations: [
      'REBUILD-Interpolation: Zwischenpixel sind rekonstruiert, keine Originaldetails und keine Originalauflösung',
      'Jede gespeicherte Originalstufe wird einzeln skaliert; es werden KEINE Mipstufen neu erzeugt',
      'Stufenzahl und Groessenverhaeltnisse der Originalkette bleiben erhalten, alles um denselben Faktor groesser',
      'Kachelerkennung ist eine Heuristik aus Randstatistik, keine belegte Original-UV- oder Sampleraussage',
      'Keine Material-, Blend-, Gamma- oder Sampleraussage; Originalrendererverhalten unverifiziert',
      'Private Originalabkoemmlinge: nicht committen, nicht exportieren, nicht veroeffentlichen'
    ],
    entries
  };
  await fs.writeFile(path.join(destRoot, 'manifest.json'), JSON.stringify(out, null, 1) + '\n', {flag: 'wx'});
  return out;
}

if (isMainThread && process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2), opts = {};
  for (let i = 0; i < args.length; i += 2) opts[args[i].replace(/^--/, '')] = args[i + 1];
  if (!opts.source || !opts.output) throw Error('Usage: --source BUNDLE --output PRIVATE_BUNDLE [--factor 4] [--max-size 4096] [--limit N] [--workers N]');
  const manifest = await upscaleOriginalTextures({
    source: opts.source,
    output: opts.output,
    factor: opts.factor ? Number(opts.factor) : DEFAULT_FACTOR,
    maxSize: opts['max-size'] ? Number(opts['max-size']) : DEFAULT_MAX_SIZE,
    limit: opts.limit ? Number(opts.limit) : 0,
    workers: opts.workers ? Number(opts.workers) : 0,
    progress: p => process.stderr.write('  ' + p.done + '/' + p.total + '  ' + p.seconds.toFixed(1) + 's\n')
  });
  console.log(JSON.stringify({counts: manifest.counts, parameters: manifest.parameters}, null, 1));
}

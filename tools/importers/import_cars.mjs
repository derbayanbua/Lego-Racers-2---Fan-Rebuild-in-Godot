// Alle 46 vorgebauten Autos (GAME DATA/CAR BUILDER/<welt>/*.CCD) und der
// Bausteinkatalog (UniqueBricks.txt + .BCD) nach assets/imported_private/cars-v1.
//
// CCD (Schreiber FUN_00403060, 0x2f4 B): +0 Anzahl, +4 0x13, +8 Chassis-ID,
// +0x0C..+0x23 Kopfbox (min xyz, max xyz) = Vereinigung der Steinboxen
// (FUN_004031e0, Box je Ausrichtung bei Steinsatz+0x28c+k*0x28, auf das
// Noppenraster eingerastet durch FUN_00405330), ab +0x24 Anzahl x 20 B:
// Position xyz relativ zum Chassis, Stein-ID, Ausrichtung k (Stein+0xd0).
//
// Ausrichtung k (REA FUN_00404ff0, auf Positionen UND Normalen angewandt):
//   k=1: (x,z) -> ( z, -x)   k=2: (x,z) -> (-x, -z)   k=3: (x,z) -> (-z, x)
// = Drehung um +Y um k*90 Grad (rechtshaendig). Quaternion [0, sin(k*45), 0, cos(k*45)].
//
// Stein-ID = 0-basierter Index ueber die Zeilen von UniqueBricks.txt, die ".md2"
// enthalten und nicht mit "#" beginnen (Lader FUN_00404300/FUN_00404450).
// BCD (je Stein, gleicher Pfad mit .BCD): +4..+6 Versatz, +8..+10 Abmessungen in
// Rasterzellen, ab +12 eine Zelle je Byte (Groesse == 12 + dx*dy*dz bei 377/377).
// Zellbits siehe Manifest bcd_cells (FUN_00402470/00402eb0); Bytes +0..+3, +7, +11 ungedeutet.
import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {wheelsFor, WHEEL_TABLE} from './wheel_table.mjs';

const hash = b => crypto.createHash('sha256').update(b).digest('hex');
const CAR_ROOT = 'GAME DATA/CAR BUILDER';
const BRICKS = 'GAME DATA/OBJECTS/BRICKS/UNIQUEBRICKS.TXT';
export const CCD_BYTES = 0x2f4, CCD_MAGIC = 0x13, BRICK_RECORD = 20, BRICK_BASE = 0x24;

export function orientationQuaternion(k) {
  const a = (((k % 4) + 4) % 4) * Math.PI / 4;   // halber Winkel
  const q = [0, Math.sin(a), 0, Math.cos(a)];
  return q.map(v => Math.abs(v) < 1e-12 ? 0 : v);
}
// Loaderformel direkt (fuer Tests und Boxpruefung).
export function orientPoint([x, y, z], k) {
  switch (((k % 4) + 4) % 4) {
    case 1: return [z, y, -x];
    case 2: return [-x, y, -z];
    case 3: return [-z, y, x];
    default: return [x, y, z];
  }
}

export function parseUniqueBricks(text) {
  const table = [];
  for (const line of text.split('\n')) {
    if (line.startsWith('#')) continue;
    const m = line.match(/^(.*?\.md2)/i);
    if (!m) continue;
    const num = k => { const v = line.match(new RegExp(k + '=(-?[\\d.]+)', 'i')); return v ? Number(v[1]) : null; };
    table.push({md2: m[1].trim().replace(/\\/g, '/'), scale: num('SCALE'), ori: num('ORI'), offset: num('OFFSET')});
  }
  return table;
}

export function parseCcd(b) {
  if (b.length !== CCD_BYTES || b.readInt32LE(4) !== CCD_MAGIC) throw Error('CCD_LAYOUT');
  const count = b.readInt32LE(0);
  if (count < 1 || BRICK_BASE + count * BRICK_RECORD > b.length) throw Error('CCD_COUNT ' + count);
  return {
    chassis_id: b.readInt32LE(8),
    bounds: {min: [b.readFloatLE(0x0c), b.readFloatLE(0x10), b.readFloatLE(0x14)], max: [b.readFloatLE(0x18), b.readFloatLE(0x1c), b.readFloatLE(0x20)]},
    bricks: Array.from({length: count}, (_, i) => {
      const o = BRICK_BASE + i * BRICK_RECORD;
      return {position: [b.readFloatLE(o), b.readFloatLE(o + 4), b.readFloatLE(o + 8)], id: b.readInt32LE(o + 12), orientation: b.readInt32LE(o + 16)};
    })
  };
}

export function parseBcd(b) {
  const offset = [b[4], b[5], b[6]], dims = [b[8], b[9], b[10]];
  if (b.length !== 12 + dims[0] * dims[1] * dims[2]) throw Error('BCD_SIZE');
  return {offset, dims, header_u32_0: b.readUInt32LE(0), byte_7: b[7], byte_11: b[11]};
}

async function findCI(root, rel) {
  let cur = root;
  for (const part of rel.split(/[\\/]/).filter(Boolean)) {
    const hit = (await fs.readdir(cur)).find(n => n.toUpperCase() === part.toUpperCase());
    if (!hit) return null;
    cur = path.join(cur, hit);
  }
  return cur;
}

// Auto-glTF: Knoten je Stein, Meshes/Accessoren/Puffer aus den Stein-glTFs
// uebernommen, Puffer- und Bild-URIs auf die Dateien im Modellbundle umgebogen
// (keine Kopie der Geometrie). Kollisionsknoten (-colonly) werden NICHT
// uebernommen: ein Auto ist kein statischer Kollisionskoerper.
// Auswahl FUN_00405a00/FUN_004059a0: Texturname (Grossschrift) enthaelt "PIN" ohne "PINK", "HOLE" oder "UND".
export function uvRotatesTexture(sourceTexture) {
  const n = path.posix.basename(String(sourceTexture || '').replaceAll('\\', '/')).toUpperCase();
  return (n.includes('PIN') && !n.includes('PINK')) || n.includes('HOLE') || n.includes('UND');
}

// rotateUv: roher UV-Raum, wie FUN_00404ff0: k=1 (u,v)->(v,-u), k=2 (-u,-v), k=3 (-v,u).
export function rotateUv([u, v], k) {
  switch (((k % 4) + 4) % 4) {
    case 1: return [v, -u];
    case 2: return [-u, -v];
    case 3: return [-v, u];
    default: return [u, v];
  }
}

// readBuffer(i) liefert die Bytes von out.buffers[i]; uvBinUri ist der relative Name
// der autoeigenen Pufferdatei fuer gedrehte UVs (Rueckgabe out.__uvBin, nicht im JSON).
export function composeCarGltf(car, brickGltf, relToModel, readBuffer, uvBinUri) {
  const out = {asset: {version: '2.0', generator: 'LR2 rebuild import_cars.mjs'}, scene: 0, scenes: [{name: car.name, nodes: []}],
    nodes: [], meshes: [], accessors: [], bufferViews: [], buffers: [], materials: [], textures: [], images: [], samplers: []};
  const cache = new Map();
  const absorb = id => {
    if (cache.has(id)) return cache.get(id);
    const {json: g, gltfPath} = brickGltf(id);
    const base = {buffer: out.buffers.length, view: out.bufferViews.length, acc: out.accessors.length, mat: out.materials.length,
      tex: out.textures.length, img: out.images.length, smp: out.samplers.length};
    const rel = u => relToModel(path.posix.join(path.posix.dirname(gltfPath), u));
    for (const b of g.buffers) out.buffers.push({...b, uri: rel(b.uri)});
    for (const v of g.bufferViews) out.bufferViews.push({...v, buffer: v.buffer + base.buffer});
    for (const a of g.accessors) out.accessors.push({...a, bufferView: a.bufferView + base.view});
    for (const i of g.images || []) out.images.push({...i, uri: rel(i.uri)});
    for (const s of g.samplers || []) out.samplers.push({...s});
    for (const t of g.textures || []) out.textures.push({...t, source: t.source + base.img, ...(t.sampler !== undefined ? {sampler: t.sampler + base.smp} : {})});
    const remapTex = o => o ? {...o, index: o.index + base.tex} : o;
    for (const m of g.materials || []) {
      const p = m.pbrMetallicRoughness ? {...m.pbrMetallicRoughness, baseColorTexture: remapTex(m.pbrMetallicRoughness.baseColorTexture)} : undefined;
      if (p && !p.baseColorTexture) delete p.baseColorTexture;
      out.materials.push({...m, ...(p ? {pbrMetallicRoughness: p} : {})});
    }
    const renderNodes = g.nodes.filter(n => n.mesh !== undefined && !/-colonly$/.test(n.name || ''));
    const meshIds = [];
    for (const n of renderNodes) {
      const m = g.meshes[n.mesh];
      out.meshes.push({...m, primitives: m.primitives.map(p => ({...p,
        attributes: Object.fromEntries(Object.entries(p.attributes).map(([k, v]) => [k, v + base.acc])),
        ...(p.indices !== undefined ? {indices: p.indices + base.acc} : {}),
        ...(p.material !== undefined ? {material: p.material + base.mat} : {})}))});
      meshIds.push(out.meshes.length - 1);
    }
    cache.set(id, meshIds);
    return meshIds;
  };
  // UV-Drehung je Ausrichtung (FUN_00404ff0, zweiter Block; Auswahl FUN_00405a00):
  // Texturname der Stufe enthaelt "PIN" (nicht "PINK"), "HOLE" oder "UND"
  // (Teilstring, FUN_004059a0). Die gedrehten UVs werden im ROHEN UV-Raum in einen
  // autoeigenen Puffer geschrieben (keine V-Umkehr, keine glTF-Erweiterung).
  const uvChunks = [], uvAcc = new Map(), meshVariant = new Map();
  let uvBuffer = -1, uvBytes = 0;
  const rotatedAccessor = (accIndex, k) => {
    const key = accIndex + ':' + k;
    if (uvAcc.has(key)) return uvAcc.get(key);
    const a = out.accessors[accIndex], v = out.bufferViews[a.bufferView];
    if (a.componentType !== 5126 || a.type !== 'VEC2') throw Error('UV accessor not float VEC2');
    const src = readBuffer(out.buffers[v.buffer].uri), stride = v.byteStride || 8, base = (v.byteOffset || 0) + (a.byteOffset || 0);
    const dst = Buffer.alloc(a.count * 8);
    const mn = [Infinity, Infinity], mx = [-Infinity, -Infinity];
    for (let i = 0; i < a.count; i++) {
      const r = rotateUv([src.readFloatLE(base + i * stride), src.readFloatLE(base + i * stride + 4)], k);
      dst.writeFloatLE(r[0], i * 8); dst.writeFloatLE(r[1], i * 8 + 4);
      const f = [dst.readFloatLE(i * 8), dst.readFloatLE(i * 8 + 4)];
      for (let j = 0; j < 2; j++) { mn[j] = Math.min(mn[j], f[j]); mx[j] = Math.max(mx[j], f[j]); }
    }
    if (uvBuffer < 0) { uvBuffer = out.buffers.length; out.buffers.push({uri: uvBinUri, byteLength: 0}); }
    out.bufferViews.push({buffer: uvBuffer, byteOffset: uvBytes, byteLength: dst.length, target: 34962});
    out.accessors.push({bufferView: out.bufferViews.length - 1, componentType: 5126, count: a.count, type: 'VEC2', min: mn, max: mx});
    uvChunks.push(dst); uvBytes += dst.length;
    uvAcc.set(key, out.accessors.length - 1);
    return out.accessors.length - 1;
  };
  const uvRotated = m => uvRotatesTexture(m?.extras?.sourceTexture);
  const orientedMesh = (mesh, k) => {
    if (!k) return mesh;
    const key = mesh + ':' + k;
    if (meshVariant.has(key)) return meshVariant.get(key);
    const src = out.meshes[mesh];
    if (!src.primitives.some(p => uvRotated(out.materials?.[p.material]))) { meshVariant.set(key, mesh); return mesh; }
    const prims = src.primitives.map(p => {
      const m = out.materials[p.material];
      if (!uvRotated(m)) return p;
      const set = 'TEXCOORD_' + (m.pbrMetallicRoughness?.baseColorTexture?.texCoord ?? 0);
      return {...p, attributes: {...p.attributes, [set]: rotatedAccessor(p.attributes[set], k)},
        extras: {...(p.extras || {}), uv_rotation: {orientation: k, rule: ['(u,v)', '(v,-u)', '(-u,-v)', '(-v,u)'][k], space: 'raw', evidence: 'FUN_00404ff0 / FUN_00405a00'}}};
    });
    out.meshes.push({...src, name: (src.name || 'mesh') + '@k' + k, primitives: prims, extras: {...(src.extras || {}), source_mesh: mesh, uv_orientation: k}});
    meshVariant.set(key, out.meshes.length - 1);
    return out.meshes.length - 1;
  };
  car.bricks.forEach((b, i) => {
    const k = ((b.orientation % 4) + 4) % 4;
    for (const base of absorb(b.id)) {
      const mesh = orientedMesh(base, k);
      out.nodes.push({name: `${i}_${path.posix.basename(b.md2, path.posix.extname(b.md2))}`, mesh,
        translation: b.position, rotation: orientationQuaternion(b.orientation),
        extras: {brick_id: b.id, orientation: b.orientation}});
      out.scenes[0].nodes.push(out.nodes.length - 1);
    }
  });
  // Raeder aus der Radtabelle des Programms (wheel_table.mjs, FUN_0046a500).
  for (const w of car.wheels || []) {
    for (const mesh of absorb('wheel:' + w.model)) {
      out.nodes.push({name: `wheel_${w.index}`, mesh, translation: w.position, rotation: w.quaternion,
        extras: {wheel_index: w.index, wheel_model: w.model, source: 'FUN_0046a500 / Radtabelle FUN_00466470'}});
      out.scenes[0].nodes.push(out.nodes.length - 1);
    }
  }
  if (uvBuffer >= 0) {
    const bin = Buffer.concat(uvChunks);
    out.buffers[uvBuffer].byteLength = bin.length;
    Object.defineProperty(out, '__uvBin', {value: bin, enumerable: false});
  }
  for (const k of ['textures', 'images', 'samplers', 'materials']) if (!out[k].length) delete out[k];
  return out;
}

export async function importCars(extractRoot, outDir) {
  const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const privateRoot = path.join(project, 'assets/imported_private');
  const out = path.resolve(outDir);
  if (path.dirname(out) !== privateRoot) throw Error('Output must be a direct child of assets/imported_private');
  const modelBundle = path.join(privateRoot, 'source-models-gltf-v1');
  const gm = JSON.parse(await fs.readFile(path.join(modelBundle, 'manifest.json'), 'utf8'));
  const gltfOf = new Map(gm.entries.map(e => [e.source.toUpperCase(), e.gltf]));
  await fs.mkdir(out);
  await fs.mkdir(path.join(out, 'originals'));
  await fs.mkdir(path.join(out, 'cars'));
  const files = [];
  const keep = async (rel, b) => { await fs.writeFile(path.join(out, rel), b, {flag: 'wx'}); files.push({name: rel, bytes: b.length, sha256: hash(b)}); };
  const original = async (srcRel, b) => {
    const name = 'originals/' + hash(b) + path.extname(srcRel).toLowerCase();
    if (!files.some(f => f.name === name)) await keep(name, b);
    return {path: srcRel, bytes: b.length, sha256: hash(b), file: name};
  };

  // Bausteinkatalog
  const listBytes = await fs.readFile(await findCI(extractRoot, BRICKS));
  const table = parseUniqueBricks(listBytes.toString('latin1'));
  const bricks = [];
  for (const [id, t] of table.entries()) {
    const gltf = gltfOf.get(('GAME DATA/' + t.md2.replace(/^game data\//i, '')).toUpperCase()) || null;
    const bcdRel = t.md2.replace(/\.md2$/i, '.BCD');
    const bcdAbs = await findCI(extractRoot, bcdRel);
    let bcd = null;
    if (bcdAbs) { const b = await fs.readFile(bcdAbs); bcd = {...parseBcd(b), source: await original(bcdRel, b)}; }
    const parts = t.md2.toLowerCase().split('/');
    const bi = parts.indexOf('bricks');
    const category = parts[parts.length - 2];
    const world = parts.length - bi > 3 ? parts[bi + 1] : 'generic';
    bricks.push({id, md2: t.md2, gltf, category, world, list_scale: t.scale, list_ori: t.ori, list_offset: t.offset, bcd});
  }

  // Autos
  const carRoot = await findCI(extractRoot, CAR_ROOT);
  const cars = [], checks = {cars: 0, bricks_total: 0, unresolved_ids: 0, missing_gltf: 0, chassis_is_last_brick: 0, orientation_values: {}, bounds_max_error: 0};
  const gltfCache = new Map(), binCache = new Map();
  const brickGltf = id => {
    if (!gltfCache.has(id)) {
      const rel = typeof id === 'string' && id.startsWith('wheel:')
        ? gltfOf.get(('GAME DATA/' + id.slice(6).replace(/^game data\//i, '')).toUpperCase())
        : bricks[id].gltf;
      if (!rel) throw Error('Kein glTF fuer ' + id);
      gltfCache.set(id, {gltfPath: rel, json: JSON.parse(require_(path.join(modelBundle, rel)))});
    }
    return gltfCache.get(id);
  };
  const require_ = p => fsSync.readFileSync(p, 'utf8');
  const fsSync = await import('node:fs');
  // Geometrieboxen je Stein (fuer die Kopfboxpruefung)
  const geomBox = id => {
    const {json: g, gltfPath} = brickGltf(id);
    const mn = [Infinity, Infinity, Infinity], mx = [-Infinity, -Infinity, -Infinity];
    for (const n of g.nodes.filter(n => n.mesh !== undefined && !/-colonly$/.test(n.name || '')))
      for (const p of g.meshes[n.mesh].primitives) { const a = g.accessors[p.attributes.POSITION]; for (let k = 0; k < 3; k++) { mn[k] = Math.min(mn[k], a.min[k]); mx[k] = Math.max(mx[k], a.max[k]); } }
    return {mn, mx};
  };

  for (const world of (await fs.readdir(carRoot)).sort()) {
    for (const file of (await fs.readdir(path.join(carRoot, world))).filter(n => /\.ccd$/i.test(n)).sort()) {
      const srcRel = CAR_ROOT + '/' + world + '/' + file;
      const raw = await fs.readFile(path.join(carRoot, world, file));
      const ccd = parseCcd(raw);
      const car = {world, name: file.replace(/\.ccd$/i, ''), source: await original(srcRel, raw), chassis_id: ccd.chassis_id, bounds: ccd.bounds, bricks: []};
      const mn = [Infinity, Infinity, Infinity], mx = [-Infinity, -Infinity, -Infinity];
      for (const b of ccd.bricks) {
        const e = bricks[b.id];
        if (!e) { checks.unresolved_ids++; continue; }
        if (!e.gltf) checks.missing_gltf++;
        checks.orientation_values[b.orientation] = (checks.orientation_values[b.orientation] || 0) + 1;
        car.bricks.push({id: b.id, md2: e.md2, gltf: e.gltf, position: b.position, orientation: b.orientation,
          rotation_y_degrees: b.orientation * 90, quaternion: orientationQuaternion(b.orientation)});
        if (e.gltf) {
          const box = geomBox(b.id);
          const corners = [];
          for (const x of [box.mn[0], box.mx[0]]) for (const y of [box.mn[1], box.mx[1]]) for (const z of [box.mn[2], box.mx[2]]) corners.push(orientPoint([x, y, z], b.orientation));
          for (const c of corners) for (let k = 0; k < 3; k++) { mn[k] = Math.min(mn[k], c[k] + b.position[k]); mx[k] = Math.max(mx[k], c[k] + b.position[k]); }
        }
      }
      if (ccd.bricks.at(-1).id === ccd.chassis_id) checks.chassis_is_last_brick++;
      // Chassis-ID (CCD +8) == Baustein-ID == Index der Radtabelle (40/40 Namen gleich).
      car.wheels = wheelsFor(ccd.chassis_id);
      car.wheel_config = {chassis_id: ccd.chassis_id, wheel_model_index: WHEEL_TABLE[ccd.chassis_id]?.[0] ?? null,
        has_wheels: car.wheels.length > 0, note: car.wheels.length ? null : 'Radmodell >= 9: keine sichtbaren Raeder (Ketten/Kufen)'};
      checks.cars_with_wheels = (checks.cars_with_wheels || 0) + (car.wheels.length ? 1 : 0);
      const err = Math.max(...[...mn, ...mx].map((v, i) => Math.abs(v - [...ccd.bounds.min, ...ccd.bounds.max][i])));
      car.geometry_bounds = {min: mn, max: mx, max_abs_diff_to_stored_bounds: err};
      checks.bounds_max_error = Math.max(checks.bounds_max_error, err);
      checks.cars++; checks.bricks_total += car.bricks.length;

      // glTF des Autos
      const carFile = 'cars/' + world.toLowerCase() + '-' + car.name.toLowerCase().replace(/[^a-z0-9]+/g, '-') + '.gltf';
      const carDir = path.posix.dirname('cars-v1/' + carFile), uvBinName = path.posix.basename(carFile, '.gltf') + '.uv.bin';
      const gltf = composeCarGltf(car, brickGltf, p => path.posix.relative(carDir, 'source-models-gltf-v1/' + p),
        uri => binCache.get(uri) ?? binCache.set(uri, fsSync.readFileSync(path.join(path.dirname(modelBundle), carDir, decodeURIComponent(uri)))).get(uri),
        uvBinName);
      if (gltf.__uvBin) await keep(path.posix.dirname(carFile) + '/' + uvBinName, gltf.__uvBin);
      await keep(carFile, Buffer.from(JSON.stringify(gltf)));
      car.gltf = carFile;
      cars.push(car);
    }
  }
  const carsJson = Buffer.from(JSON.stringify({schema_version: 1, cars}, null, 1) + '\n');
  await keep('cars.json', carsJson);
  // Regel fuer den Autobauer je Stein: welche Primitive ihre UVs mit der Platzierungs-
  // ausrichtung k (CCD-Feld +16, dieselbe wie die Geometriedrehung) drehen.
  for (const b of bricks) {
    if (!b.gltf) { b.uv_rotation = null; continue; }
    const {json: g} = brickGltf(b.id), prims = [];
    g.nodes.forEach((n, ni) => {
      if (n.mesh === undefined || /-colonly$/.test(n.name || '')) return;
      g.meshes[n.mesh].primitives.forEach((p, pi) => {
        const m = g.materials?.[p.material];
        if (uvRotatesTexture(m?.extras?.sourceTexture)) prims.push({node: ni, mesh: n.mesh, primitive: pi, material: m.name,
          texcoord: 'TEXCOORD_' + (m.pbrMetallicRoughness?.baseColorTexture?.texCoord ?? 0)});
      });
    });
    b.uv_rotation = {rotates_with_orientation_k: prims.length > 0, uses_list_ori: false, primitives: prims,
      rule: 'raw UV: k=1 (u,v)->(v,-u), k=2 (-u,-v), k=3 (-v,u); k = CCD-Feld +16 (dieselbe Vierteldrehung wie die Geometrie)',
      evidence: 'FUN_00404ff0 (Index Argument 2 = Ausrichtung, gleiche Variable fuer Geometrie und UV), FUN_00405a00; list_ori nur in FUN_00469590 (Menueeintrag)'};
  }
  const bricksJson = Buffer.from(JSON.stringify({schema_version: 1, source: await original(BRICKS, listBytes), bricks}, null, 1) + '\n');
  await keep('bricks.json', bricksJson);
  const manifest = {
    schema_version: 1,
    status: 'ORIGINAL_PREBUILT_CARS_ORIENTATION_LOADER_PROVEN',
    model_bundle: 'source-models-gltf-v1',
    orientation: {rule: 'k -> Drehung um +Y um k*90 Grad; k=1: (x,z)->(z,-x)', evidence: 'REA FUN_00404ff0 (Positionen und Normalen), FUN_004031e0 (Kopfbox je Ausrichtung)'},
    checks,
    files,
    bcd_cells: {
      loader: 'FUN_004035d0 ("car builder collision data", .BCD je Stein; Kopf-Zeiger, Zellen ab +12)',
      cell_lookup: 'FUN_004036d0: Zelle (x,y,z) nach Ausrichtung gedreht; Index (y*dz + z)*dx + x',
      bits: {
        nonzero: 'belegt - Ueberlappung zweier Steine = Kollision (FUN_00402470, FUN_00402b70); Raster +0x54C ist das ODER aller Zellen (FUN_004028b0), Entfernen loescht (FUN_00402a10)',
        bit0_1: 'fest; erste feste Zelle je Saeule von oben ist die Auflageflaeche (FUN_00402eb0)',
        bit1_2: 'Noppen oben: darauf kann ein Stein einrasten (Rasterbit 2 unter der Auflage)',
        bit2_4: 'Aufnahme unten: Stein rastet ein, wenn darunter Bit 1 gesetzt ist (FUN_00402eb0, Ergebnis 4 = haelt, 3 = schwebt, 2 = oben aus dem Raster)',
        bit3_8: 'vom PC-Baukasten nicht gelesen (alle Aufrufer von FUN_004036d0 und alle Rasternutzer geprueft)'
      },
      value_histogram_note: 'vorkommende Werte 0,1,3,5,7,9,11,13,15'
    },
    unknowns: [
      'Kopfbox ist auf das Noppenraster eingerastet (FUN_00405330); die Geometriebox weicht daher um bis zu eine Rasterzelle ab, siehe checks.bounds_max_error',
      'UniqueBricks SCALE/ORI/OFFSET: gelesen von FUN_00404450 (zeichenweise, daher keine Textkonstanten in der EXE), gespeichert je Stein +0x328/+0x32C/+0x330 (FUN_004047b0), Getter FUN_00404920/60/a0. Einziger Leser FUN_00469590: traegt sie als GANZZAHL ((int)1.5 = 1, (int)0.2 = 0) in einen Menuelisten-Eintrag Typ 9 ein (FUN_00468f40). Kein Einfluss auf Fahrzeuggeometrie. Ein Minus bei OFFSET geht beim Lesen verloren (Vorzeichen wird quadriert).',
      'BCD-Kopf: +0..+3 (laufende Nummer, Editor) vom Spiel nie gelesen; +7 und +11 sind Fuellbytes (Leser FUN_00402680/00402d70/00402eb0 maskieren sie aus; Werte wie 0xCC = MSVC-Debugfuellung)',
      'UV-Drehung (FUN_00404ff0/FUN_00405a00) im ROHEN UV-Raum in autoeigene Puffer <auto>.uv.bin geschrieben (Primitive-extras.uv_rotation); keine V-Umkehr - die macht der Spielcode zentral beim Laden. Dass die Texturverwaltung Namen in Grossschrift fuehrt (Vergleich mit "PIN"/"HOLE"/"UND"), ist gefolgert, nicht im Code belegt'
    ]
  };
  await fs.writeFile(path.join(out, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n', {flag: 'wx'});
  return manifest;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const m = await importCars(path.join(project, 'work/extracted'), path.join(project, 'assets/imported_private/cars-v1'));
  console.log(JSON.stringify(m.checks, null, 1));
}

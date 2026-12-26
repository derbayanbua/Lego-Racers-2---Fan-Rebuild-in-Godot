// Gehaeutete Modelle mit Skelett und Animationen als glTF:
// assets/imported_private/skinned-models-v1/<name>.gltf
//
// Haut (SKN0-Chunk im MD2, REA): Lader FUN_004a7d40 -> FUN_004e7f10:
//   u32 n, u32 n*48, n Blend-Vertices zu 48 B; u32 Primitivzahl, je Primitiv
//   u32 Vertexzahl, u32 Bytes, u16 Blend-Index je Vertex.
// Haeutung FUN_004e8090: Blend-Vertex = bis zu 2 Einfluesse zu 16 B
//   (+0 Position im Knochenraum, +12 i16 Gewicht*256, +14 i16 Knochen),
//   +32..+43 Ausgabeposition (Laufzeit), +44 i16 Einflusszahl.
//   Knochenmatrix ueber FUN_004a4d30 (dieselbe Quaternion->Matrix wie die
//   WRL-Saetze) -> Quaternionfolge (x,y,z,w) belegt.
// Der Renderer nutzt bei Hautmodellen NICHT die MD2-Positionen, sondern die
// gehaeuteten. Daher: POSITION = Haeutung in der BSB-Ruhepose (Eltern*lokal).
// Belege: 8 Modelle treffen die MD2-Positionen bis auf einen konstanten Versatz
// auf <=0,0002 (u.a. Minifigur, T-Rex mit Zweifach-Mischung); bei Zweifach-
// Einfluessen liegen beide Ruhepositionen <=0,004 beieinander.
// .skn-Verweise der WRL-Saetze zeigen auf genau diese MD2: nur die 19 Modelle mit
// .BSB daneben tragen SKN0, kein anderes.
import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {decodeSourceModel} from './decode_source_model.mjs';
import {parseBsb, parseBsa} from './import_animations.mjs';
import {quaternionToOriginalMatrix} from './inspect_object_bases.mjs';

const hash = b => crypto.createHash('sha256').update(b).digest('hex');

export function parseSkn0(s) {
  let o = 0; const u = () => { const v = s.readUInt32LE(o); o += 4; return v; };
  const n = u(), bytes = u();
  if (bytes !== n * 48) throw Error('SKN0_BLEND_BYTES');
  const blend = [];
  for (let i = 0; i < n; i++) {
    const b = o + i * 48, count = s.readInt16LE(b + 44);
    if (count < 1 || count > 2) throw Error('SKN0_INFLUENCES ' + count);
    blend.push(Array.from({length: count}, (_, k) => ({pos: [s.readFloatLE(b + k * 16), s.readFloatLE(b + k * 16 + 4), s.readFloatLE(b + k * 16 + 8)],
      weight: count === 1 ? 1 : s.readInt16LE(b + k * 16 + 12) / 256, bone: s.readInt16LE(b + k * 16 + 14)})));
  }
  o += bytes;
  const lc = u(), lookups = [];
  for (let i = 0; i < lc; i++) {
    const cnt = u(), lb = u();
    if (lb !== cnt * 2) throw Error('SKN0_LOOKUP_BYTES');
    lookups.push(Array.from({length: cnt}, (_, k) => s.readUInt16LE(o + k * 2))); o += lb;
  }
  if (o !== s.length) throw Error('SKN0_TRAILING ' + (s.length - o));
  return {blend, lookups};
}

const mul = (a, b) => [0, 1, 2].flatMap(r => [0, 1, 2].map(c => a[r * 3] * b[c] + a[r * 3 + 1] * b[3 + c] + a[r * 3 + 2] * b[6 + c]));
const app = (m, v) => [m[0] * v[0] + m[1] * v[1] + m[2] * v[2], m[3] * v[0] + m[4] * v[1] + m[5] * v[2], m[6] * v[0] + m[7] * v[1] + m[8] * v[2]];
export function restPose(bones) {
  const W = [];
  for (const b of bones) {
    const R = quaternionToOriginalMatrix(b.rotation);
    if (b.parent < 0) W.push({R, t: b.translation});
    else { const p = W[b.parent]; W.push({R: mul(p.R, R), t: app(p.R, b.translation).map((v, i) => v + p.t[i])}); }
  }
  return W;
}

class Bin {
  constructor() { this.parts = []; this.length = 0; }
  add(buf) { const pad = (4 - this.length % 4) % 4; if (pad) { this.parts.push(Buffer.alloc(pad)); this.length += pad; } const at = this.length; this.parts.push(buf); this.length += buf.length; return at; }
  get buffer() { return Buffer.concat(this.parts); }
}

export async function exportSkinned(extractRoot, privateRoot, out) {
  const models = path.join(privateRoot, 'source-models-gltf-v1');
  const gm = JSON.parse(await fs.readFile(path.join(models, 'manifest.json'), 'utf8'));
  const gltfOf = new Map(gm.entries.map(e => [e.source.toUpperCase(), e.gltf]));
  const anims = JSON.parse(await fs.readFile(path.join(privateRoot, 'animations-v1/animations.json'), 'utf8')).animations;
  await fs.mkdir(out, {recursive: true});
  const dirs = [];
  const walk = async (d, rel) => { const es = await fs.readdir(d, {withFileTypes: true});
    if (es.some(e => /\.bsb$/i.test(e.name))) dirs.push(rel);
    for (const e of es) if (e.isDirectory()) await walk(path.join(d, e.name), rel + '/' + e.name); };
  await walk(extractRoot, '');
  const results = [], files = [];
  for (const rel of dirs.map(r => r.slice(1)).sort()) {
    const names = await fs.readdir(path.join(extractRoot, rel));
    const md2 = names.find(n => /\.md2$/i.test(n)), bsb = names.find(n => /\.bsb$/i.test(n));
    if (!md2) { results.push({directory: rel, skipped: 'KEIN_MD2'}); continue; }
    const raw = await fs.readFile(path.join(extractRoot, rel, md2));
    const model = decodeSourceModel(raw, {collectVertices: true});
    const chunk = model.tailChunks.find(c => c.tag === 'SKN0');
    if (!chunk) { results.push({directory: rel, skipped: 'KEIN_SKN0'}); continue; }
    const skin = parseSkn0(raw.subarray(chunk.offset, chunk.offset + chunk.bytes));
    const bsbRel = rel + '/' + bsb, bones = parseBsb(await fs.readFile(path.join(extractRoot, bsbRel))).bones;
    const W = restPose(bones);
    const prims = model.groups.flatMap(g => g.prims);
    if (skin.lookups.length !== prims.length) throw Error(rel + ': SKN0 lookups != prims');

    // Statisches glTF als Quelle fuer UV, Farben, Indizes und Materialien.
    const srcRel = gltfOf.get((rel + '/' + md2).toUpperCase());
    const srcPath = path.join(models, srcRel), src = JSON.parse(await fs.readFile(srcPath, 'utf8'));
    const srcMesh = src.meshes[src.nodes.find(n => n.mesh !== undefined && !/-colonly$/.test(n.name)).mesh];
    if (srcMesh.primitives.length !== prims.length) throw Error(rel + ': glTF prims != MD2 prims');
    const name = path.basename(md2, path.extname(md2)).toLowerCase().replace(/[^a-z0-9]+/g, '_');
    const relTo = p => path.relative(out, path.resolve(path.dirname(srcPath), p)).replace(/\\/g, '/');
    const g = {asset: {version: '2.0', generator: 'LR2 rebuild export_skinned_gltf.mjs'}, scene: 0, scenes: [{name, nodes: []}],
      nodes: [], meshes: [], skins: [], animations: [], accessors: [], bufferViews: [],
      buffers: [{uri: relTo(src.buffers[0].uri), byteLength: src.buffers[0].byteLength}, null],
      materials: src.materials, textures: src.textures, samplers: src.samplers, images: (src.images || []).map(i => ({...i, uri: relTo(i.uri)}))};
    for (const k of ['textures', 'samplers', 'images', 'materials']) if (!g[k] || !g[k].length) delete g[k];
    const bin = new Bin();
    const acc = (buf, type, comp, count, extra = {}) => {
      const at = bin.add(buf); g.bufferViews.push({buffer: 1, byteOffset: at, byteLength: buf.length});
      g.accessors.push({bufferView: g.bufferViews.length - 1, componentType: comp, count, type, ...extra}); return g.accessors.length - 1;
    };
    const copyAcc = i => { const a = src.accessors[i], v = src.bufferViews[a.bufferView];
      g.bufferViews.push({...v, buffer: 0}); g.accessors.push({...a, bufferView: g.bufferViews.length - 1}); return g.accessors.length - 1; };

    let agree = 0; const primitives = [];
    prims.forEach((p, pi) => {
      const n = p.vertexCount, pos = new Float32Array(n * 3), joints = new Uint16Array(n * 4), weights = new Float32Array(n * 4);
      for (let v = 0; v < n; v++) {
        const infl = skin.blend[skin.lookups[pi][v]];
        const pts = infl.map(f => { const w = W[f.bone]; return app(w.R, f.pos).map((x, i) => x + w.t[i]); });
        if (pts.length > 1) agree = Math.max(agree, Math.hypot(...pts[0].map((x, i) => x - pts[1][i])));
        const p0 = [0, 1, 2].map(i => pts.reduce((s, q, k) => s + q[i] * infl[k].weight, 0));
        pos.set(p0, v * 3);
        infl.forEach((f, k) => { joints[v * 4 + k] = f.bone; weights[v * 4 + k] = f.weight; });
      }
      // Normalen aus der gehaeuteten Ruhegeometrie (Blend-Vertices tragen keine).
      const idx = p.listIndices, nrm = new Float32Array(n * 3);
      for (let i = 0; i < idx.length; i += 3) {
        const [a, b, c] = [idx[i], idx[i + 1], idx[i + 2]];
        const e1 = [0, 1, 2].map(k => pos[b * 3 + k] - pos[a * 3 + k]), e2 = [0, 1, 2].map(k => pos[c * 3 + k] - pos[a * 3 + k]);
        const fn = [e1[1] * e2[2] - e1[2] * e2[1], e1[2] * e2[0] - e1[0] * e2[2], e1[0] * e2[1] - e1[1] * e2[0]];
        for (const x of [a, b, c]) for (let k = 0; k < 3; k++) nrm[x * 3 + k] += fn[k];
      }
      for (let v = 0; v < n; v++) { const l = Math.hypot(nrm[v * 3], nrm[v * 3 + 1], nrm[v * 3 + 2]) || 1; for (let k = 0; k < 3; k++) nrm[v * 3 + k] /= l; }
      const mn = [0, 1, 2].map(k => Math.min(...Array.from({length: n}, (_, v) => pos[v * 3 + k]))), mx = [0, 1, 2].map(k => Math.max(...Array.from({length: n}, (_, v) => pos[v * 3 + k])));
      const sp = srcMesh.primitives[pi];
      const attributes = {POSITION: acc(Buffer.from(pos.buffer), 'VEC3', 5126, n, {min: mn, max: mx}), NORMAL: acc(Buffer.from(nrm.buffer), 'VEC3', 5126, n),
        JOINTS_0: acc(Buffer.from(joints.buffer), 'VEC4', 5123, n), WEIGHTS_0: acc(Buffer.from(weights.buffer), 'VEC4', 5126, n)};
      for (const [k, v] of Object.entries(sp.attributes)) if (!['POSITION', 'NORMAL'].includes(k)) attributes[k] = copyAcc(v);
      if (src.accessors[sp.attributes.POSITION].count !== n) throw Error(rel + ': vertex count mismatch prim ' + pi);
      primitives.push({attributes, indices: copyAcc(sp.indices), mode: 4, ...(sp.material !== undefined ? {material: sp.material} : {})});
    });
    g.meshes.push({name, primitives});

    // Knochenknoten (lokale TRS aus dem BSB) + Hautknoten
    const boneNode = bones.map((b, i) => { g.nodes.push({name: 'bone_' + i, rotation: b.rotation, translation: b.translation}); return g.nodes.length - 1; });
    bones.forEach((b, i) => { if (b.parent >= 0) (g.nodes[boneNode[b.parent]].children ||= []).push(boneNode[i]); });
    const ibm = new Float32Array(bones.length * 16);
    W.forEach((w, i) => { const R = w.R, t = w.t, it = [0, 1, 2].map(r => -(R[r] * t[0] + R[3 + r] * t[1] + R[6 + r] * t[2]));
      // Spaltenweise: Inverse = [R^T | -R^T t]
      ibm.set([R[0], R[1], R[2], 0, R[3], R[4], R[5], 0, R[6], R[7], R[8], 0, it[0], it[1], it[2], 1], i * 16); });
    g.skins.push({name: name + '_skin', joints: boneNode, skeleton: boneNode[0], inverseBindMatrices: acc(Buffer.from(ibm.buffer), 'MAT4', 5126, bones.length)});
    g.nodes.push({name, mesh: 0, skin: 0});
    g.scenes[0].nodes.push(...bones.map((b, i) => b.parent < 0 ? boneNode[i] : -1).filter(x => x >= 0), g.nodes.length - 1);

    // Animationen dieses Skeletts
    const mine = anims.filter(a => a.skeleton === bsbRel);
    for (const a of mine) {
      const b = parseBsa(await fs.readFile(path.join(extractRoot, a.source.path)));
      const times = new Float32Array(b.frame_count).map((_, i) => i / b.fps);
      const tAcc = acc(Buffer.from(times.buffer), 'SCALAR', 5126, b.frame_count, {min: [0], max: [times[times.length - 1] || 0]});
      const channels = [], samplers = [];
      for (let j = 0; j < Math.min(b.bone_count, bones.length); j++) {
        const q = new Float32Array(b.frame_count * 4);
        b.frames.forEach((f, i) => q.set(f.rotations[j], i * 4));
        samplers.push({input: tAcc, output: acc(Buffer.from(q.buffer), 'VEC4', 5126, b.frame_count), interpolation: 'LINEAR'});
        channels.push({sampler: samplers.length - 1, target: {node: boneNode[j], path: 'rotation'}});
      }
      // Wurzel (CODE FUN_004f68f0): Flag Bit 0 = 0 -> vec_a ist die Wurzelposition (als
      // Translationskanal); Bit 0 = 1 -> Wurzel bleibt am Ort, das OBJEKT bewegt sich mit
      // vec_b x Abspieltempo. Diese Geschwindigkeit steht dann in extras.root_velocity.
      const tr = new Float32Array(b.frame_count * 3);
      b.frames.forEach((f, i) => tr.set((b.root_motion_as_velocity ? [0, 0, 0] : f.vec_a).map((x, k) => x + bones[0].translation[k]), i * 3));
      samplers.push({input: tAcc, output: acc(Buffer.from(tr.buffer), 'VEC3', 5126, b.frame_count), interpolation: 'LINEAR'});
      channels.push({sampler: samplers.length - 1, target: {node: boneNode[0], path: 'translation'}});
      g.animations.push({name: a.name.toLowerCase(), channels, samplers, extras: {fps: b.fps, frames: b.frame_count, bone_count: b.bone_count,
        root_motion_as_velocity: b.root_motion_as_velocity,
        ...(b.root_motion_as_velocity ? {root_velocity: b.frames.map(f => f.vec_b)} : {}), source: a.source.path}});
    }
    if (!g.animations.length) delete g.animations;
    const binBuf = bin.buffer;
    g.buffers[1] = {uri: name + '.bin', byteLength: binBuf.length};
    const gBuf = Buffer.from(JSON.stringify(g));
    await fs.writeFile(path.join(out, name + '.bin'), binBuf);
    await fs.writeFile(path.join(out, name + '.gltf'), gBuf);
    files.push({name: name + '.gltf', bytes: gBuf.length, sha256: hash(gBuf)}, {name: name + '.bin', bytes: binBuf.length, sha256: hash(binBuf)});
    results.push({directory: rel, model: rel + '/' + md2, skeleton: bsbRel, gltf: name + '.gltf', bones: bones.length, blend_vertices: skin.blend.length,
      two_influence: skin.blend.filter(x => x.length === 2).length, influences_agree_max: agree, animations: mine.length,
      animations_with_fewer_bones: mine.filter(a => a.bone_count < bones.length).map(a => a.name)});
  }
  const manifest = {schema_version: 1, status: 'SKINNING_LOADER_PROVEN_REST_POSE_FROM_BSB', models: results, files,
    evidence: {skn0_reader: 'FUN_004a7d40 -> FUN_004e7f10', skinning: 'FUN_004e8090', quaternion_matrix: 'FUN_004a4d30 (wie WRL)'},
    unknowns: ['Normalen neu aus der Ruhegeometrie berechnet (Blend-Vertices tragen keine)',
      'Wurzelverschiebung vec_a als Translation des Wurzelknochens angenommen; vec_b (geschwindigkeitsartig) nicht verwendet',
      'Animationen mit weniger Knochen als das Skelett (Frosch: 17 von 22) treiben nur die ersten Knochen',
      'Konstanter Versatz zwischen MD2- und Hautpositionen (Ladernormierung in FUN_004a7d40) nicht angewandt']};
  await fs.writeFile(path.join(out, 'manifest.json'), JSON.stringify(manifest, null, 1) + '\n');
  return manifest;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const priv = path.join(project, 'assets/imported_private');
  const m = await exportSkinned(path.join(project, 'work/extracted'), priv, path.join(priv, 'skinned-models-v1'));
  for (const r of m.models) console.log(JSON.stringify(r));
}

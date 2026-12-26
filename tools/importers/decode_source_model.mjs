// Leser fuer das Originalmodellformat der `.MD2`-Dateien.
//
// WICHTIG: Das ist KEIN Quake-MD2. Die Magic ist `MDL0`/`MDL1`/`MDL2`; die
// Dateiendung ist irrefuehrend. Belegt aus dem Loader FUN_004a8140 der
// Arbeitskopie work/binary/LEGO Racers 2.exe (Lesefunktion FUN_004a2290 mit
// dem Muster read(ziel, groesse, anzahl)); Herleitung in
// own notes.
//
// Die Magic ist zugleich die VERSION: der Loader vergleicht mit `<`, nicht mit
// `==`. MDL1 und MDL2 haben Felder, die MDL0 fehlen.
//
// Nur lesend, rein strukturell. Es wird KEINE Aussage ueber Achsenkonvention,
// Einheiten, Wicklungsrichtung, UV-Ursprung, Materialsemantik oder
// Originalrendererverhalten gemacht.
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const tag = t => t.charCodeAt(0) | (t.charCodeAt(1) << 8) | (t.charCodeAt(2) << 16) | (t.charCodeAt(3) << 24);
export const GEO0 = tag('GEO0'), GEO1 = tag('GEO1'), P2G0 = tag('P2G0');
const tagText = v => String.fromCharCode(v & 255, (v >> 8) & 255, (v >> 16) & 255, (v >> 24) & 255);

export const TEXTURE_RECORD_BYTES = 0x108;   // 256 Byte Pfad + 2 x uint32
export const PRIM_RECORD_BYTES = 0x3c;
export const VERTEX_DESC_BYTES = 0x28;
export const MATERIAL_BYTES = {MDL0: 0x1c, MDL1: 0x1c, MDL2: 0x58};
export const MAX_TEXTURE_LAYERS = 4;         // 24 + 2 + 2 + 4*8 = 60 fuellt den Satz genau
export const LAYER_OFFSET = 28, LAYER_BYTES = 8, LAYER_UNUSED = 0xffff;
export const VERTEX_FLAG_COLOR = 4;          // +0x18: 11 ohne, 15 mit Farbe

// Vertexaufbau aus Stride, UV-Satzzahl (+0x14) und Formatbits (+0x18).
// Belegt: Position +0 und Normale +12 (Laenge 1 bei 80.373/80.373 Proben);
// die Farbe liegt VOR der UV (bei Stride 36 sind 99,7 % der UVs ab +28
// plausibel gegen 1,8 % ab +24); Alphabyte dort 0xff/0x00 wie ein D3DCOLOR.
export function vertexLayout(stride, uvSets, formatFlags) {
  const layout = {stride, position: 0, normal: 12, color: null, uv: []};
  let at = 24;
  if ((formatFlags & VERTEX_FLAG_COLOR) !== 0) { layout.color = at; at += 4; }
  for (let i = 0; i < uvSets; i++) { layout.uv.push(at); at += 8; }
  layout.consumed = at;
  layout.exact = at === stride;   // muss den Stride genau ausfuellen
  return layout;
}

// Umkehrung von triangleCount: MDL0 speichert im Primitivsatz (+0) die
// DREIECKSZAHL, nicht die Indexzahl. Belegt an den 7 Arctic-Strassenpatches
// (Typ 1): Indexlauf == Dreiecke + 2, direkt danach beginnt der COLD-Block.
export function indexCountForTriangles(primType, triangles) {
  switch (primType) {
    case 0: return triangles * 3;
    case 1: case 2: return triangles + 2;
    case 3: return triangles * 2;
    case 4: return triangles + 1;
    case 5: return triangles;
    default: throw Error('UNSUPPORTED_PRIM_TYPE ' + primType);
  }
}

// Typ 1 als Dreiecksstreifen in eine Liste wandeln (ungerade Dreiecke gespiegelt,
// entartete Verbindungsdreiecke entfallen). Typ 1 = Streifen ist am Indexmuster
// belegt (0,7,1,8,... mit doppelten Indizes an den Zeilenenden); Typ 2 (Faecher)
// kommt im Bestand nicht vor und wird nicht geraten.
export function stripToList(indices) {
  const out = [];
  for (let i = 0; i + 2 < indices.length; i++) {
    const a = indices[i], b = indices[i + 1], c = indices[i + 2];
    if (a === b || b === c || a === c) continue;
    if (i % 2 === 0) out.push(a, b, c); else out.push(b, a, c);
  }
  return out;
}

// Primitivtyp -> Dreiecke, exakt nach dem switch im Loader.
export function triangleCount(primType, indexCount) {
  switch (primType) {
    case 0: return Math.trunc(indexCount / 3);
    case 1: case 2: return indexCount - 2;
    case 3: return Math.trunc(indexCount / 2);
    case 4: return indexCount - 1;
    case 5: return indexCount;
    default: return null;
  }
}

// COLD-Chunk (Kollision). Belegt ueber FUN_004a7d40 -> FUN_004a80c0 -> FUN_004b97f0
// -> FUN_004fa8f0 (Version 0x82) -> FUN_004fa930/9a0/aa90 (Zeigerkorrektur):
//   +0x00 u32 Version (0x82)      +0x04 Struktur: [0] 0x100-Teil vorhanden,
//   [1] 0x14-Teil vorhanden (im Bestand nie), [4] Kugelzahl, [5] Boxzahl
//   +0x1c f32 Radius, +0x20 AABB min(3), +0x2c AABB max(3); Daten ab +0x50:
//   [0x100-Teil] Kugeln je 20 B (Mitte, r, r^2), Boxen je 60 B (Mitte, 3x3, Halbachsen),
//   dann u16-Liste[c1], Dreiecke je 28 B (3 ALTE Zeiger + Ebene n,d), Eckpunkte je 24 B
//   (Position, Normale). Zeiger -> Index: (zeiger - alteBasis[B+0x0c]) / 24.
// Gegen alle 776 nichtleeren Bloecke: Groesse exakt, Ecken auf der Ebene 135809/135809,
// Normale gleichsinnig mit (b-a)x(c-a) 135809/135809 (Wicklung gegen den Uhrzeigersinn).
export const COLD_VERSION = 0x82;
export function decodeCollision(blob) {
  if (blob.length === 0) return {empty: true, regenerate: true};
  if (blob.length < 0x50) throw Error('COLD_TRUNCATED');
  const version = blob.readUInt32LE(0);
  if (version !== COLD_VERSION) throw Error('COLD_VERSION_' + version.toString(16));
  const d = k => blob.readUInt32LE(4 + k * 4);
  const f = at => blob.readFloatLE(at);
  const hasMesh = d(0) !== 0, hasExtra = d(1) !== 0, sphereCount = d(4), boxCount = d(5);
  if (hasExtra) throw Error('COLD_UNOBSERVED_0X14_PART');
  const out = {
    version, radius: f(0x1c),
    aabb: {min: [f(0x20), f(0x24), f(0x28)], max: [f(0x2c), f(0x30), f(0x34)]},
    spheres: [], boxes: [], mesh: null
  };
  let o = 0x50 + (hasMesh ? 0x100 : 0);
  const need = n => { if (o + n > blob.length) throw Error('COLD_TRUNCATED_AT_0x' + o.toString(16)); };
  need(sphereCount * 20 + boxCount * 60);
  for (let i = 0; i < sphereCount; i++, o += 20) out.spheres.push({centre: [f(o), f(o + 4), f(o + 8)], radius: f(o + 12)});
  for (let i = 0; i < boxCount; i++, o += 60) {
    const v = k => f(o + k * 4);
    out.boxes.push({centre: [v(0), v(1), v(2)], basis: [[v(3), v(4), v(5)], [v(6), v(7), v(8)], [v(9), v(10), v(11)]], halfExtents: [v(12), v(13), v(14)]});
  }
  if (hasMesh) {
    const B = 0x50, listCount = blob.readUInt32LE(B + 4), vertexCount = blob.readUInt32LE(B + 0x10), triCount = blob.readUInt32LE(B + 0x14);
    const oldBase = blob.readUInt32LE(B + 0x0c);
    need(listCount * 2 + triCount * 28 + vertexCount * 24);
    const listAt = o; o += listCount * 2;
    const triAt = o; o += triCount * 28;
    const vAt = o; o += vertexCount * 24;
    const positions = new Float32Array(vertexCount * 3), normals = new Float32Array(vertexCount * 3);
    for (let i = 0; i < vertexCount; i++) for (let k = 0; k < 3; k++) {
      positions[i * 3 + k] = f(vAt + i * 24 + k * 4);
      normals[i * 3 + k] = f(vAt + i * 24 + 12 + k * 4);
    }
    const indices = new Uint32Array(triCount * 3), planes = new Float32Array(triCount * 4);
    for (let i = 0; i < triCount; i++) {
      const t = triAt + i * 28;
      for (let k = 0; k < 3; k++) {
        const rel = blob.readUInt32LE(t + k * 4) - oldBase;
        if (rel < 0 || rel % 24 !== 0 || rel / 24 >= vertexCount) throw Error('COLD_BAD_VERTEX_POINTER');
        indices[i * 3 + k] = rel / 24;
      }
      for (let k = 0; k < 4; k++) planes[i * 4 + k] = f(t + 12 + k * 4);
    }
    out.mesh = {vertexCount, triangleCount: triCount, positions, normals, indices, planes, spatialListCount: listCount, spatialListOffset: listAt};
  }
  if (o !== blob.length) throw Error('COLD_SIZE_MISMATCH ' + o + '!=' + blob.length);
  return out;
}

export function decodeSourceModel(buffer, {collectVertices = false} = {}) {
  if (!Buffer.isBuffer(buffer) || buffer.length < 32) throw Error('TRUNCATED_HEADER');
  const magic = buffer.toString('latin1', 0, 4);
  if (!['MDL0', 'MDL1', 'MDL2'].includes(magic)) throw Error('UNSUPPORTED_MAGIC:' + magic);
  const v1 = magic >= 'MDL1', v2 = magic >= 'MDL2';
  let o = 4;
  const need = n => { if (n < 0 || o + n > buffer.length) throw Error('TRUNCATED_AT_0x' + o.toString(16)); };
  const u32 = () => { need(4); const v = buffer.readUInt32LE(o); o += 4; return v; };
  const i32 = () => { need(4); const v = buffer.readInt32LE(o); o += 4; return v; };
  const f32 = () => { need(4); const v = buffer.readFloatLE(o); o += 4; return v; };

  const model = {magic, version: magic[3] | 0};
  if (v1) model.field_04 = u32();
  model.vec_08 = [f32(), f32(), f32()];
  model.f_14 = f32();
  if (v1) model.field_18 = u32();

  // Versionsabhaengiger Kopf (aus den Kopfbytes aller 18 Alt-Dateien belegt):
  //   MDL0: vec, f14, dann sofort Texturzahl - keine Bounds, kein 0x40-Block.
  //   MDL1: + f04, f18, Bounds, 0x40-Block; Texturzahl direkt danach.
  //   MDL2: + das 4-Byte-Feld `gap` vor der Texturzahl.
  // Bis 2026-11-17 las der Decoder Bounds/Block/gap fuer alle Versionen; damit
  // scheiterten alle 18 MDL0/MDL1 (z.B. CPPOST.MD2: gap=2 war die Texturzahl).
  model.boundsCount = 0;
  model.bounds = [];
  if (v1) {
    model.boundsCount = u32();
    for (let i = 0; i < model.boundsCount; i++) {
      need(36);
      const g = k => buffer.readFloatLE(o + k * 4);
      model.bounds.push({min: [g(0), g(1), g(2)], max: [g(3), g(4), g(5)], tail: [g(6), g(7), g(8)]});
      o += 36;
    }
    need(0x40); model.block_40 = o; o += 0x40;
  }
  if (v2) model.gap = u32();              // nur MDL2; bisher unerklaerte 4 Bytes

  model.textures = [];
  const textureCount = u32();
  for (let i = 0; i < textureCount; i++) {
    need(TEXTURE_RECORD_BYTES);
    const rec = buffer.subarray(o, o + TEXTURE_RECORD_BYTES); o += TEXTURE_RECORD_BYTES;
    const z = rec.indexOf(0);
    model.textures.push({
      name: rec.toString('latin1', 0, z < 0 ? 256 : z),
      field_100: rec.readUInt32LE(0x100),
      field_104: rec.readUInt32LE(0x104)
    });
  }

  model.materialCount = u32();
  model.materialBytes = MATERIAL_BYTES[magic];
  need(model.materialCount * model.materialBytes);
  model.materialOffset = o;
  model.materials = [];
  for (let i = 0; i < model.materialCount; i++) {
    const rec = buffer.subarray(o + i * model.materialBytes, o + (i + 1) * model.materialBytes);
    if (v2 && rec.length >= 0x58) {
      // D3DMATERIAL8: vier RGBA-Faben + Power, danach ein optionaler Name.
      const rgba = at => [rec.readFloatLE(at), rec.readFloatLE(at + 4), rec.readFloatLE(at + 8), rec.readFloatLE(at + 12)];
      const z = rec.indexOf(0, 0x4c);
      model.materials.push({
        diffuse: rgba(0x00), ambient: rgba(0x10), specular: rgba(0x20), emissive: rgba(0x30),
        power: rec.readFloatLE(0x40),
        name: rec.toString('latin1', 0x4c, z < 0 ? rec.length : z)
      });
    } else model.materials.push({raw: true});
  }
  o += model.materialCount * model.materialBytes;

  // Getaggter Abschnitt. MDL0 hat keinen Kopf und ist implizit GEO0.
  model.skippedChunks = [];
  let geoTag = GEO0;
  if (v1) {
    geoTag = u32(); let size = u32();
    while (geoTag === P2G0) {           // PS2-Geometrie: vom PC-Pfad uebersprungen
      model.skippedChunks.push({tag: 'P2G0', bytes: size});
      need(size); o += size;
      geoTag = u32(); size = u32();
    }
    if (geoTag !== GEO0 && geoTag !== GEO1) throw Error('UNSUPPORTED_GEOMETRY_TAG:' + tagText(geoTag));
    model.geometrySize = size;
  }
  model.geometryTag = tagText(geoTag);

  model.groups = [];
  const groupCount = u32();
  for (let g = 0; g < groupCount; g++) {
    const group = {};
    if (geoTag === GEO1) {
      need(0x14);
      const head = buffer.subarray(o, o + 0x14); o += 0x14;
      group.head = [0, 1, 2, 3, 4].map(k => head.readUInt32LE(k * 4));
      group.primCount = head.readUInt32LE(8);
      if (head.readUInt32LE(0xc) !== 0) { need(group.primCount * 0xc); group.extraOffset = o; o += group.primCount * 0xc; }
    } else {
      group.primCount = u32();
    }
    group.prims = [];
    for (let i = 0; i < group.primCount; i++) {
      need(PRIM_RECORD_BYTES);
      const rec = buffer.subarray(o, o + PRIM_RECORD_BYTES); o += PRIM_RECORD_BYTES;
      need(VERTEX_DESC_BYTES);
      const desc = buffer.subarray(o, o + VERTEX_DESC_BYTES); o += VERTEX_DESC_BYTES;
      // ACHTUNG: Stride steht bei +0x10, Vertexzahl bei +0x1a. Das Produkt ist
      // die Blockgroesse, daher faellt ein Vertauschen beim blossen Durchlaufen
      // NICHT auf - nur die Wertebereiche verraten es (Stride ist 32/36/40).
      const stride = desc.readInt32LE(0x10);
      const vertexCount = desc.readUInt16LE(0x1a);
      if (stride < 4 || stride > 128 || vertexCount < 0) throw Error('UNSUPPORTED_VERTEX_DESC stride=' + stride + ' count=' + vertexCount);
      need(vertexCount * stride);
      const vertexOffset = o; o += vertexCount * stride;
      let primType, indexCount;
      if (v1) { need(0xc); o += 4; primType = buffer.readUInt32LE(o); o += 4; indexCount = buffer.readUInt32LE(o); o += 4; }
      else { primType = u32(); indexCount = indexCountForTriangles(primType, rec.readUInt16LE(0)); }
      if (primType !== 0 && primType !== 1) throw Error('UNSUPPORTED_PRIM_TYPE ' + primType);
      need(indexCount * 2);
      const indexOffset = o; o += indexCount * 2;
      // Wertebereichspruefung statt "laeuft durch": jeder Index muss auf einen
      // Vertex dieses Primitivs zeigen. Faengt Fehlzuordnungen ab, die das
      // Durchlaufen bis zum Dateiende nicht verraten (7 MDL0-Strassenpatches).
      for (let k = 0; k < indexCount; k++)
        if (buffer.readUInt16LE(indexOffset + k * 2) >= vertexCount) throw Error('INDEX_OUT_OF_RANGE prim=' + group.prims.length + ' vertices=' + vertexCount);
      const uvSets = desc.readUInt16LE(0x14);
      const formatFlags = desc.readUInt16LE(0x18);
      const layout = vertexLayout(stride, uvSets, formatFlags);
      if (!layout.exact) throw Error('VERTEX_LAYOUT_MISMATCH stride=' + stride + ' belegt=' + layout.consumed);
      // Texturlayer: bis zu vier Eintraege zu 8 Byte ab +28; `0xffff` = unbenutzt.
      // Der Loader iteriert genau `layerCount` davon.
      const layerCount = rec.readInt16LE(0x18);
      const layers = [];
      for (let k = 0; k < Math.min(Math.max(layerCount, 0), MAX_TEXTURE_LAYERS); k++) {
        const at = LAYER_OFFSET + k * LAYER_BYTES;
        const textureIndex = rec.readUInt16LE(at + 4);
        layers.push({
          textureIndex: textureIndex === LAYER_UNUSED ? null : textureIndex,
          stage: rec.readUInt16LE(at + 6) & 0xf
        });
      }
      // Materialindex bei +0x04: in allen 1003 Modellen gueltig (< materialCount) und
      // jedes Material wird mindestens einmal benutzt. Loader: FUN_004a97f0(rec[+4]).
      const materialIndex = rec.readInt16LE(0x04);
      const prim = {
        materialIndex,
        layerCount, layers, uvSets, formatFlags, layout,
        stride, vertexCount, vertexOffset,
        primType, indexCount, indexOffset,
        triangles: triangleCount(primType, indexCount)
      };
      if (collectVertices) {
        prim.positions = [];
        prim.normals = [];
        prim.uv = layout.uv.map(() => []);
        prim.colors = layout.color === null ? null : [];
        for (let k = 0; k < vertexCount; k++) {
          const at = vertexOffset + k * stride;
          prim.positions.push([buffer.readFloatLE(at + layout.position), buffer.readFloatLE(at + layout.position + 4), buffer.readFloatLE(at + layout.position + 8)]);
          prim.normals.push([buffer.readFloatLE(at + layout.normal), buffer.readFloatLE(at + layout.normal + 4), buffer.readFloatLE(at + layout.normal + 8)]);
          layout.uv.forEach((off, s) => prim.uv[s].push([buffer.readFloatLE(at + off), buffer.readFloatLE(at + off + 4)]));
          if (layout.color !== null) {
            const c = buffer.readUInt32LE(at + layout.color);   // D3DCOLOR: A R G B
            prim.colors.push([(c >>> 16) & 255, (c >>> 8) & 255, c & 255, (c >>> 24) & 255]);
          }
        }
        prim.indices = Array.from({length: indexCount}, (_, k) => buffer.readUInt16LE(indexOffset + k * 2));
        // Immer als Dreiecksliste fuer Exporteure; Rohfolge bleibt in prim.indices.
        prim.listIndices = primType === 1 ? stripToList(prim.indices) : prim.indices;
      }
      group.prims.push(prim);
    }
    model.groups.push(group);
  }

  // Nachgelagerte Chunks: COLD (Kollision), SKN0, SHA0.
  model.tailChunks = [];
  while (o + 8 <= buffer.length) {
    const text = buffer.toString('latin1', o, o + 4);
    if (!/^[A-Z0-9]{4}$/.test(text)) break;
    const size = buffer.readUInt32LE(o + 4);
    if (o + 8 + size > buffer.length) break;
    model.tailChunks.push({tag: text, bytes: size, offset: o + 8});
    if (text === 'COLD') model.collision = decodeCollision(buffer.subarray(o + 8, o + 8 + size));
    o += 8 + size;
  }

  model.endOffset = o;
  model.trailingBytes = buffer.length - o;
  // Beobachtet: genau 4 Nullbytes am Dateiende, in allen 1021 Dateien.
  model.terminatorOk = model.trailingBytes === 4 && buffer.readUInt32LE(buffer.length - 4) === 0;
  model.totals = {
    textures: model.textures.length,
    groups: model.groups.length,
    prims: model.groups.reduce((s, g) => s + g.prims.length, 0),
    vertices: model.groups.reduce((s, g) => s + g.prims.reduce((t, p) => t + p.vertexCount, 0), 0),
    indices: model.groups.reduce((s, g) => s + g.prims.reduce((t, p) => t + p.indexCount, 0), 0),
    triangles: model.groups.reduce((s, g) => s + g.prims.reduce((t, p) => t + (p.triangles || 0), 0), 0)
  };
  return model;
}

export function discoverSourceModels(root) {
  const out = [];
  const walk = dir => {
    for (const entry of fs.readdirSync(dir, {withFileTypes: true})) {
      const p = path.join(dir, entry.name);
      if (entry.isDirectory()) walk(p);
      else if (/\.MD2$/i.test(entry.name)) out.push(p);
    }
  };
  walk(root);
  return out.sort();
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2), opts = {};
  for (let i = 0; i < args.length; i += 2) opts[args[i].replace(/^--/, '')] = args[i + 1];
  if (!opts.root && !opts.file) throw Error('Usage: --root EXTRACT_DIR | --file MODEL.MD2');
  if (opts.file) {
    const m = decodeSourceModel(fs.readFileSync(opts.file));
    console.log(JSON.stringify({
      magic: m.magic, geometryTag: m.geometryTag, totals: m.totals,
      terminatorOk: m.terminatorOk, tailChunks: m.tailChunks.map(c => c.tag + ':' + c.bytes),
      textures: m.textures.slice(0, 8).map(t => t.name)
    }, null, 1));
  } else {
    const files = discoverSourceModels(opts.root);
    const byMagic = new Map(), byTag = new Map(), byTail = new Map(), byStride = new Map(), errors = new Map();
    let ok = 0, terminators = 0;
    const totals = {vertices: 0, indices: 0, triangles: 0, prims: 0};
    for (const f of files) {
      const magic = fs.readFileSync(f).toString('latin1', 0, 4);
      byMagic.set(magic, (byMagic.get(magic) || 0) + 1);
      try {
        const m = decodeSourceModel(fs.readFileSync(f));
        ok++;
        if (m.terminatorOk) terminators++;
        byTag.set(m.geometryTag, (byTag.get(m.geometryTag) || 0) + 1);
        for (const c of m.tailChunks) byTail.set(c.tag, (byTail.get(c.tag) || 0) + 1);
        for (const g of m.groups) for (const p of g.prims) byStride.set(p.stride, (byStride.get(p.stride) || 0) + 1);
        for (const k of Object.keys(totals)) totals[k] += m.totals[k];
      } catch (error) {
        const key = String(error.message).replace(/0x[0-9a-f]+|-?\d+/g, '#');
        errors.set(key, (errors.get(key) || 0) + 1);
      }
    }
    console.log(JSON.stringify({
      files: files.length, decoded: ok, terminator_ok: terminators,
      magic: Object.fromEntries(byMagic), geometry_tag: Object.fromEntries(byTag),
      tail_chunks: Object.fromEntries(byTail), vertex_stride: Object.fromEntries([...byStride].sort((a, b) => b[1] - a[1])),
      totals, errors: Object.fromEntries(errors)
    }, null, 1));
  }
}

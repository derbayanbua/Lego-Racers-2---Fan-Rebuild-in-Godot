// Exportiert Originalmodelle (.MD2 = MDL2) nach glTF 2.0.
//
// Grundlage: tools/importers/decode_source_model.mjs, hergeleitet aus dem Loader
// FUN_004a8140; Belege in own notes und own notes.
//
// BEWUSST OHNE TRANSFORMATION. Positionen, Normalen und UVs werden so
// geschrieben, wie sie in der Datei stehen. Die Achsenkonvention, die
// Wicklungsrichtung und der UV-Ursprung des Originals sind NICHT belegt; ein
// hier erfundener Umbau waere eine Behauptung, keine Rekonstruktion. Wer eine
// Konvention braucht, setzt sie bewusst nachgelagert.
//
// PRIVAT: Das Ergebnis ist Originalgeometrie. Ziel ist assets/imported_private
// (gitignoriert). Nicht committen, nicht exportieren, nicht veroeffentlichen.
import fs from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {decodeSourceModel, discoverSourceModels} from './decode_source_model.mjs';
import {createHash} from 'node:crypto';

const sha256Hex = buffer => createHash('sha256').update(buffer).digest('hex');

const COMPONENT = {FLOAT: 5126, UNSIGNED_INT: 5125, UNSIGNED_SHORT: 5123, UNSIGNED_BYTE: 5121};
const TARGET = {ARRAY_BUFFER: 34962, ELEMENT_ARRAY_BUFFER: 34963};
const align4 = n => (n + 3) & ~3;

// Texturnamen der Modelle nennen .TGA. Im Archiv liegen fast alle als .MIP,
// einige wenige aber tatsaechlich als .TGA - deshalb beide Schreibweisen
// probieren und nicht blind umschreiben.
export const corpusCandidates = name => {
  const upper = name.replace(/\\/g, '/').toUpperCase();
  return upper.endsWith('.TGA') ? [upper.replace(/\.TGA$/, '.MIP'), upper] : [upper];
};
export const resolveCorpusPath = (name, index) => {
  for (const candidate of corpusCandidates(name)) if (!index || index.has(candidate)) return candidate;
  return corpusCandidates(name)[0];
};

// Manche Modelle verweisen nicht auf ein Bild, sondern auf eine `.IFL` -
// eine Image File List: Textdatei mit einer Bildfolge, also eine ANIMIERTE
// Textur. Aufbau je Zeile `datei.tga <haltedauer>`, `;` leitet Kommentare ein,
// Dateinamen sind relativ zum Verzeichnis der IFL.
export function parseIfl(text) {
  const frames = [];
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.split(';')[0].trim();
    if (!line) continue;
    const match = line.match(/^(\S+)(?:\s+(\d+))?$/);
    if (!match) continue;
    frames.push({file: match[1], hold: match[2] ? Number(match[2]) : 1});
  }
  return frames;
}

export async function loadIflIndex(extractRoot) {
  if (!extractRoot) return null;
  const root = path.resolve(extractRoot);
  const index = new Map();
  const walk = async dir => {
    for (const entry of await fs.readdir(dir, {withFileTypes: true})) {
      const p = path.join(dir, entry.name);
      if (entry.isDirectory()) await walk(p);
      else if (/\.IFL$/i.test(entry.name)) {
        const key = path.relative(root, p).replace(/\\/g, '/').toUpperCase();
        const frames = parseIfl(await fs.readFile(p, 'utf8'));
        const dir2 = path.posix.dirname(key);
        index.set(key, {
          frames,
          resolved: frames.map(f => (dir2 + '/' + f.file).toUpperCase().replace(/\.TGA$/, '.MIP'))
        });
      }
    }
  };
  await walk(root);
  return index;
}

// Welche Texturen nutzen ihren Alphakanal? Gemessen an den verlustfreien
// .rgba8-Rastern des Migrationsbundles. Beobachtung: Alpha ist dort strikt
// binaer (0 oder 255, keine Zwischenwerte) - das ist Alphatest, nicht Blending,
// und entspricht in glTF `alphaMode: "MASK"`.
export async function loadAlphaIndex(corpusRoot) {
  if (!corpusRoot) return null;
  const root = path.resolve(corpusRoot);
  const manifest = JSON.parse(await fs.readFile(path.join(root, 'manifest.json'), 'utf8'));
  const cutout = new Set();
  let scanned = 0, partial = 0;
  const seen = new Map();
  for (const entry of manifest.entries) {
    const level0 = entry.levels && entry.levels[0];
    if (!level0 || !level0.rgba8) continue;
    const key = String(entry.source.path).replace(/\\/g, '/').toUpperCase();
    const sha = level0.rgba8.sha256;
    if (!seen.has(sha)) {
      const raw = await fs.readFile(path.join(root, level0.rgba8.file));
      let hasZero = false, hasPartial = false;
      for (let i = 3; i < raw.length; i += 4) {
        if (raw[i] === 0) hasZero = true;
        else if (raw[i] !== 255) hasPartial = true;
      }
      seen.set(sha, hasZero);
      if (hasPartial) partial++;
      scanned++;
    }
    if (seen.get(sha)) cutout.add(key);
  }
  return {cutout, scanned, partial};
}

export async function loadTextureIndex(bundleRoot) {
  if (!bundleRoot) return null;
  const manifest = JSON.parse(await fs.readFile(path.join(bundleRoot, 'manifest.json'), 'utf8'));
  const index = new Map();
  for (const entry of manifest.entries) {
    const level0 = entry.levels && entry.levels[0];
    if (!level0) continue;
    index.set(String(entry.source.path).replace(/\\/g, '/').toUpperCase(), level0.png.file);
  }
  return {root: bundleRoot, index, status: manifest.status};
}

export function buildGltf(model, {name, textures = null, bundleRelative = null, alpha = null, ifl = null}) {
  const chunks = [];           // {data, target}
  let byteLength = 0;
  const pushView = (data, target) => {
    const byteOffset = align4(byteLength);
    chunks.push({padding: byteOffset - byteLength, data, target});
    byteLength = byteOffset + data.length;
    return {byteOffset, byteLength: data.length, target};
  };

  const gltf = {
    asset: {version: '2.0', generator: 'lr2-rebuild decode_source_model'},
    buffers: [], bufferViews: [], accessors: [], meshes: [], nodes: [], scenes: [{nodes: [0]}], scene: 0,
    materials: [], images: [], textures: [], samplers: [{}]
  };
  const materialByTexture = new Map();
  const textureBySource = new Map();
  const materialStats = {total: 0};
  const primitives = [];

  // Bild einmal je Quelltextur anlegen; mehrere Materialien teilen es sich.
  const resolveTexture = source => {
    if (textureBySource.has(source)) return textureBySource.get(source);
    let corpusPath = resolveCorpusPath(source, textures && textures.index);
    // Animierte Textur: erstes Einzelbild wird zur Basisfarbe, die Folge bleibt
    // als Metadatum erhalten. glTF kennt keine Texturanimation.
    let animation = null;
    if (corpusPath.endsWith('.IFL') && ifl) {
      const key = source.replace(/\\/g, '/').toUpperCase();
      const list = ifl.get(key);
      if (list && list.resolved.length) {
        animation = {ifl: key, frames: list.frames.length, sequence: list.resolved};
        corpusPath = list.resolved[0];
      }
    }
    const png = textures && textures.index.get(corpusPath);
    let index = null;
    if (png && bundleRelative) {
      gltf.images.push({uri: (bundleRelative + '/' + png).replace(/\\/g, '/')});
      gltf.textures.push({sampler: 0, source: gltf.images.length - 1});
      index = gltf.textures.length - 1;
    }
    const result = {corpusPath, png, index, animation, cutout: Boolean(alpha && alpha.cutout.has(corpusPath))};
    textureBySource.set(source, result);
    return result;
  };

  const buildMaterial = ({source, tex, d3d, materialIndex}) => {
    const material = {
      name: (source ? path.posix.basename(source.replace(/\\/g, '/')) : 'untextured') + '#' + materialIndex,
      pbrMetallicRoughness: {metallicFactor: 0, roughnessFactor: 1},
      doubleSided: true,   // Wicklung belegt (CCW, 99,71 %), der Cull-Modus des Originals aber nicht
      extras: {materialIndex}
    };
    if (tex) {
      if (tex.index !== null) material.pbrMetallicRoughness.baseColorTexture = {index: tex.index};
      if (tex.cutout) { material.alphaMode = 'MASK'; material.alphaCutoff = 0.5; }
      Object.assign(material.extras, {sourceTexture: source, corpusPath: tex.corpusPath, resolved: Boolean(tex.png), cutout: tex.cutout,
        ...(tex.animation ? {animation: tex.animation} : {})});
    }
    if (d3d && !d3d.raw) {
      // NICHT ueber baseColorFactor abgebildet: Diffuse ist in 96 % grau, erreicht
      // Werte bis 2,824 (glTF verlangt [0,1]) und hat in allen Materialien Alpha 0.
      // Das sind Lichtmultiplikatoren des Fixed-Function-Pfads, keine Albedo.
      const clamp = v => Math.min(1, Math.max(0, v));
      const emissive = d3d.emissive.slice(0, 3).map(clamp);
      if (emissive.some(v => v > 0)) material.emissiveFactor = emissive;
      // Blinn-Phong-Exponent -> GGX-Rauheit, gaengige Naeherung sqrt(2/(n+2)).
      if (d3d.power > 0) material.pbrMetallicRoughness.roughnessFactor = Number(Math.sqrt(2 / (d3d.power + 2)).toFixed(4));
      material.extras.d3dmaterial = {
        diffuse: d3d.diffuse, ambient: d3d.ambient, specular: d3d.specular, emissive: d3d.emissive,
        power: d3d.power, ...(d3d.name ? {name: d3d.name} : {}),
        mapping: 'emissive->emissiveFactor (geklemmt), power->roughness sqrt(2/(n+2)); diffuse/ambient/specular nur hier'
      };
    }
    return material;
  };

  for (const group of model.groups) {
    for (const prim of group.prims) {
      if (prim.vertexCount === 0 || prim.indexCount === 0) continue;
      const attributes = {};
      const n = prim.vertexCount;

      const position = Buffer.alloc(n * 12), normal = Buffer.alloc(n * 12);
      const min = [Infinity, Infinity, Infinity], max = [-Infinity, -Infinity, -Infinity];
      for (let i = 0; i < n; i++) {
        const p = prim.positions[i], q = prim.normals[i];
        for (let c = 0; c < 3; c++) {
          position.writeFloatLE(p[c], i * 12 + c * 4);
          normal.writeFloatLE(q[c], i * 12 + c * 4);
          if (p[c] < min[c]) min[c] = p[c];
          if (p[c] > max[c]) max[c] = p[c];
        }
      }
      const addAccessor = (data, target, componentType, type, count, extra = {}) => {
        gltf.bufferViews.push(pushView(data, target));
        gltf.accessors.push({bufferView: gltf.bufferViews.length - 1, componentType, count, type, ...extra});
        return gltf.accessors.length - 1;
      };
      attributes.POSITION = addAccessor(position, TARGET.ARRAY_BUFFER, COMPONENT.FLOAT, 'VEC3', n, {min, max});
      attributes.NORMAL = addAccessor(normal, TARGET.ARRAY_BUFFER, COMPONENT.FLOAT, 'VEC3', n);

      prim.uv.forEach((set, s) => {
        const data = Buffer.alloc(n * 8);
        for (let i = 0; i < n; i++) { data.writeFloatLE(set[i][0], i * 8); data.writeFloatLE(set[i][1], i * 8 + 4); }
        attributes['TEXCOORD_' + s] = addAccessor(data, TARGET.ARRAY_BUFFER, COMPONENT.FLOAT, 'VEC2', n);
      });
      if (prim.colors) {
        const data = Buffer.alloc(n * 4);
        for (let i = 0; i < n; i++) data.set(prim.colors[i], i * 4);
        attributes.COLOR_0 = addAccessor(data, TARGET.ARRAY_BUFFER, COMPONENT.UNSIGNED_BYTE, 'VEC4', n, {normalized: true});
      }

      // Streifen (Typ 1, nur MDL0-Strassenpatches) kommen als Liste: alle glTF bleiben TRIANGLES.
      const list = prim.listIndices || prim.indices;
      const indexData = Buffer.alloc(list.length * 2);
      for (let i = 0; i < list.length; i++) indexData.writeUInt16LE(list[i], i * 2);
      const indices = addAccessor(indexData, TARGET.ELEMENT_ARRAY_BUFFER, COMPONENT.UNSIGNED_SHORT, 'SCALAR', list.length);

      // Material = Texturlayer 0 x D3DMATERIAL8 (Index bei rec+0x04).
      const layer = prim.layers.find(l => l.textureIndex !== null) || null;
      const source = layer && model.textures[layer.textureIndex] ? model.textures[layer.textureIndex].name : null;
      const d3d = Number.isInteger(prim.materialIndex) ? model.materials[prim.materialIndex] : null;
      const materialKey = (source || '') + '|' + (d3d && !d3d.raw ? prim.materialIndex : '-');
      if (!materialByTexture.has(materialKey)) {
        const tex = source ? resolveTexture(source) : null;
        materialStats.total++;
        gltf.materials.push(buildMaterial({source, tex, d3d, materialIndex: prim.materialIndex}));
        materialByTexture.set(materialKey, gltf.materials.length - 1);
      }
      const material = materialByTexture.get(materialKey);
      primitives.push({attributes, indices, mode: 4, material});
    }
  }

  gltf.meshes.push({name, primitives});
  gltf.nodes.push({name, mesh: 0});

  // Kollision (COLD) als eigener Knoten. Die Endung `-colonly` ist die
  // Godot-Importkonvention: daraus wird ein statischer Kollisionskoerper ohne
  // Sichtbarkeit. Gleicher Koordinatenraum wie das Rendernetz (190/190 Huellen
  // liegen innerhalb), Wicklung gegen den Uhrzeigersinn (135809/135809).
  const col = model.collision;
  if (col && !col.empty) {
    const extras = {
      collision: true, source: 'COLD v0x82', radius: col.radius, aabb: col.aabb,
      spheres: col.spheres, boxes: col.boxes,
      ...(col.mesh ? {triangles: col.mesh.triangleCount, vertices: col.mesh.vertexCount, spatialListCount: col.mesh.spatialListCount} : {})
    };
    const node = {name: name + '-colonly', extras};
    if (col.mesh && col.mesh.triangleCount > 0) {
      const {positions, indices, vertexCount} = col.mesh;
      const min = [Infinity, Infinity, Infinity], max = [-Infinity, -Infinity, -Infinity];
      for (let i = 0; i < vertexCount; i++) for (let k = 0; k < 3; k++) {
        const v = positions[i * 3 + k]; if (v < min[k]) min[k] = v; if (v > max[k]) max[k] = v;
      }
      const posData = Buffer.from(positions.buffer, positions.byteOffset, positions.byteLength);
      gltf.bufferViews.push(pushView(Buffer.from(posData), TARGET.ARRAY_BUFFER));
      gltf.accessors.push({bufferView: gltf.bufferViews.length - 1, componentType: COMPONENT.FLOAT, count: vertexCount, type: 'VEC3', min, max});
      const posAccessor = gltf.accessors.length - 1;
      const wide = vertexCount > 0xffff;
      const idxData = wide ? Buffer.from(indices.buffer, indices.byteOffset, indices.byteLength)
                           : Buffer.from(Uint16Array.from(indices).buffer);
      gltf.bufferViews.push(pushView(Buffer.from(idxData), TARGET.ELEMENT_ARRAY_BUFFER));
      gltf.accessors.push({bufferView: gltf.bufferViews.length - 1, componentType: wide ? COMPONENT.UNSIGNED_INT : COMPONENT.UNSIGNED_SHORT, count: indices.length, type: 'SCALAR'});
      gltf.meshes.push({name: name + '-colonly', primitives: [{attributes: {POSITION: posAccessor}, indices: gltf.accessors.length - 1, mode: 4}]});
      node.mesh = gltf.meshes.length - 1;
    }
    gltf.nodes.push(node);
    gltf.scenes[0].nodes.push(gltf.nodes.length - 1);
  }

  const buffer = Buffer.concat(chunks.flatMap(c => c.padding ? [Buffer.alloc(c.padding), c.data] : [c.data]));
  gltf.buffers.push({uri: name + '.bin', byteLength: buffer.length});
  for (const view of gltf.bufferViews) view.buffer = 0;
  if (!gltf.images.length) { delete gltf.images; delete gltf.textures; delete gltf.samplers; }
  return {gltf, buffer};
}

export async function exportSourceModels({extractRoot, output, textureBundle = null, alphaSource = null, limit = 0, progress = () => {}}) {
  const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const privateRoot = path.join(project, 'assets/imported_private');
  const destination = path.resolve(output);
  if (path.dirname(destination) !== privateRoot) throw Error('Ziel muss ein direktes Bundle unter assets/imported_private sein');

  const textures = textureBundle ? await loadTextureIndex(path.resolve(textureBundle)) : null;
  const textureRoot = textureBundle ? path.resolve(textureBundle) : null;
  const alpha = await loadAlphaIndex(alphaSource);
  const ifl = await loadIflIndex(extractRoot);

  await fs.mkdir(destination, {recursive: false});
  await fs.writeFile(path.join(destination, '.gdignore'), '');

  let files = discoverSourceModels(extractRoot);
  if (limit > 0) files = files.slice(0, limit);
  const entries = [], failures = [];
  let done = 0, resolvedTextures = 0, unresolvedTextures = 0, absentTextures = 0;
  // Alle Dateinamen (ohne Endung) im Extrakt: unterscheidet "Textur fehlt in den
  // Spieldaten selbst" (Originalluecke, z.B. brick_smll der Editor-Testpatches)
  // von "Textur vorhanden, aber nicht aufgeloest" (Exporterfehler, muss 0 sein).
  const extractStems = new Set();
  const walkStems = async d => { for (const e of await fs.readdir(d, {withFileTypes: true})) e.isDirectory() ? await walkStems(path.join(d, e.name)) : extractStems.add(e.name.replace(/\.[^.]+$/, '').toUpperCase()); };
  await walkStems(extractRoot);
  // Belege an der ROHQUELLE, beim Export erhoben und im Manifest festgehalten. Die
  // Tests lesen nur noch das exportierte Bundle und pruefen diese Werte.
  const originals = [], originalsSeen = new Set();
  const sourceChecks = {models_read: 0, terminator_ok: 0, strides: {}, normals_checked: 0, normals_unit: 0,
    indices_checked: 0, indices_in_range: 0, texture_names: 0, texture_names_printable: 0, failed_magic: {}};

  for (const file of files) {
    const relative = path.relative(extractRoot, file).replace(/\\/g, '/');
    let model;
    const raw = await fs.readFile(file);
    // Rohdatei byteidentisch im Bundle aufbewahren (auch die nicht lesbaren MDL0/MDL1),
    // damit Pruefungen gegen die Rohquelle nur exportierte Daten brauchen.
    const rawSha = sha256Hex(raw), originalName = 'originals/' + rawSha + '.md2';
    if (!originalsSeen.has(rawSha)) {
      await fs.mkdir(path.join(destination, 'originals'), {recursive: true});
      await fs.writeFile(path.join(destination, originalName), raw, {flag: 'wx'});
      if (!(await fs.readFile(path.join(destination, originalName))).equals(raw)) throw Error('ORIGINAL_COPY_MISMATCH ' + relative);
      originalsSeen.add(rawSha);
    }
    originals.push({source: relative, bytes: raw.length, sha256: rawSha, file: originalName});
    try {
      model = decodeSourceModel(raw, {collectVertices: true});
    } catch (error) {
      const magic = raw.toString('latin1', 0, 4);
      sourceChecks.failed_magic[magic] = (sourceChecks.failed_magic[magic] || 0) + 1;
      failures.push({source: relative, magic, error: error.message}); continue;
    }
    sourceChecks.models_read++;
    if (model.terminatorOk) sourceChecks.terminator_ok++;
    for (const t of model.textures) { sourceChecks.texture_names++; if (/^[\x20-\x7e]+$/.test(t.name)) sourceChecks.texture_names_printable++; }
    for (const g of model.groups) for (const p of g.prims) {
      sourceChecks.strides[p.stride] = (sourceChecks.strides[p.stride] || 0) + 1;
      for (const n of p.normals) { sourceChecks.normals_checked++; if (Math.abs(Math.hypot(...n) - 1) < 0.02) sourceChecks.normals_unit++; }
      for (const i of p.indices) { sourceChecks.indices_checked++; if (i < p.vertexCount) sourceChecks.indices_in_range++; }
    }

    const name = relative.replace(/\.MD2$/i, '').replace(/[^A-Za-z0-9._/-]+/g, '_');
    const outBase = path.join(destination, 'models', name);
    // Bild-URIs muessen relativ zum VERZEICHNIS DER GLTF-DATEI stehen, nicht zur
    // Bundlewurzel - die Modelle liegen in verschachtelten Unterordnern.
    const bundleRelative = textureRoot ? path.relative(path.dirname(outBase), textureRoot).replace(/\\/g, '/') : null;
    const {gltf, buffer} = buildGltf(model, {name: path.posix.basename(name), textures, bundleRelative, alpha, ifl});
    for (const m of gltf.materials) {
      if (m.extras.resolved) { resolvedTextures++; continue; }
      unresolvedTextures++;
      const stem = String(m.extras.sourceTexture || '').replace(/\\/g, '/').split('/').pop().replace(/\.[^.]+$/, '').toUpperCase();
      if (stem && !extractStems.has(stem)) { m.extras.texture_absent_from_game_data = true; absentTextures++; }
    }
    await fs.mkdir(path.dirname(outBase), {recursive: true});
    await fs.writeFile(outBase + '.bin', buffer);
    await fs.writeFile(outBase + '.gltf', JSON.stringify(gltf));

    entries.push({
      source: relative,
      gltf: 'models/' + name + '.gltf',
      bin: 'models/' + name + '.bin',
      bytes: buffer.length,
      meshes: gltf.meshes[0].primitives.length,
      materials: gltf.materials.length,
      totals: model.totals,
      collision: model.collision ? (model.collision.empty ? 'EMPTY_REGENERATE' : {triangles: model.collision.mesh ? model.collision.mesh.triangleCount : 0, spheres: model.collision.spheres.length, boxes: model.collision.boxes.length}) : null
    });
    progress({done: ++done, total: files.length});
  }

  const manifest = {
    schema_version: 1,
    status: 'SOURCE_MODEL_GLTF_EXPORT',
    source: {extract: path.basename(extractRoot), decoder: 'tools/importers/decode_source_model.mjs'},
    texture_bundle: textureBundle ? {path: path.basename(textureRoot), status: textures.status} : null,
    counts: {
      models: entries.length, failed: failures.length,
      primitives: entries.reduce((s, e) => s + e.meshes, 0),
      vertices: entries.reduce((s, e) => s + e.totals.vertices, 0),
      triangles: entries.reduce((s, e) => s + e.totals.triangles, 0),
      bytes: entries.reduce((s, e) => s + e.bytes, 0),
      materials_with_texture: resolvedTextures, materials_without_texture: unresolvedTextures,
      materials_texture_absent_from_game_data: absentTextures,
      alpha_rasters_scanned: alpha ? alpha.scanned : 0,
      alpha_rasters_partial: alpha ? alpha.partial : 0,
      cutout_textures: alpha ? alpha.cutout.size : 0,
      ifl_lists: ifl ? ifl.size : 0,
      collision_models: entries.filter(e => e.collision && e.collision !== 'EMPTY_REGENERATE').length,
      collision_empty: entries.filter(e => e.collision === 'EMPTY_REGENERATE').length,
      collision_triangles: entries.reduce((s, e) => s + (e.collision && e.collision.triangles || 0), 0),
      collision_spheres: entries.reduce((s, e) => s + (e.collision && e.collision.spheres || 0), 0),
      collision_boxes: entries.reduce((s, e) => s + (e.collision && e.collision.boxes || 0), 0)
    },
    conventions: {
      transform: 'NONE - Rohkoordinaten aus der Datei, kein Achsentausch, keine Skalierung',
      axis_convention_verified: false,
      winding_verified: true,
      winding: 'CCW zur Normalen: Render 339851/340829 (99,71 %), Kollision 135809/135809; entspricht glTF ohne Umdrehen',
      cull_mode_verified: false,
      uv_origin_verified: false,
      primitive_mode: 'TRIANGLES (Quelle: Typ 0 Liste; Typ 1 Streifen nur bei den MDL0-Strassenpatches, beim Export in Listen gewandelt)'
    },
    limitations: [
      'Originalgeometrie: privat, nicht committen/exportieren/veroeffentlichen',
      'Keine Achsen-, Einheiten- oder UV-Ursprungsaussage; bewusst untransformiert. Wicklung belegt, Cull-Modus nicht',
      'Material ist D3DMATERIAL8 aus der Datei; PBR-Zuordnung ist eine Rebuild-Naeherung',
      'Nur Layer 0 wird als Basistextur gesetzt; weitere Layer stehen im Decoder bereit',
      'MDL0/MDL1 werden nicht exportiert (eigener Pfad noetig)',
      'Kollision als Knoten <name>-colonly (Godot-Konvention); Kugeln/Boxen nur in extras, das Raumgitter (u16-Liste) wird nicht exportiert',
      '227 Modelle haben einen leeren COLD-Block: das Original regeneriert dort die Kollision zur Laufzeit; hier fehlt sie'
    ],
    source_checks: sourceChecks,
    // Rohdateien byteidentisch unter originals/<sha256>.md2, je Quelle ein Eintrag.
    originals,
    failures, entries
  };
  await fs.writeFile(path.join(destination, 'manifest.json'), JSON.stringify(manifest, null, 1) + '\n', {flag: 'wx'});
  return manifest;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2), opts = {};
  for (let i = 0; i < args.length; i += 2) opts[args[i].replace(/^--/, '')] = args[i + 1];
  if (!opts.extract || !opts.output) throw Error('Usage: --extract DIR --output PRIVATE_BUNDLE [--textures BUNDLE] [--alpha-source BUNDLE] [--limit N]');
  const manifest = await exportSourceModels({
    extractRoot: path.resolve(opts.extract),
    output: opts.output,
    textureBundle: opts.textures || null,
    alphaSource: opts['alpha-source'] || null,
    limit: opts.limit ? Number(opts.limit) : 0,
    progress: p => { if (p.done % 200 === 0) process.stderr.write('  ' + p.done + '/' + p.total + '\n'); }
  });
  console.log(JSON.stringify({counts: manifest.counts, conventions: manifest.conventions, failures: manifest.failures.length}, null, 1));
}

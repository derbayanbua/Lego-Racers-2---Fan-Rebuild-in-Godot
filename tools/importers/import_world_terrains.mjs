// Gelaende ALLER Welten (SAVED WORLDS/*.WRL) in ein gemeinsames Bundle
// assets/imported_private/world-terrains-v1/<welt>-<terrainordner>/.
//
// Je Gelaende: Hoehen (alle 32x32 TDF-Datensaetze), Vorschaunetz, gepackte
// Punktdatensaetze - dasselbe Format wie sandy-island-terrain-v1 -, dazu die
// Materialslots je Datensatz und die Gelaendetexturen aus dem 4x-Korpus.
//
// Gelaendesatz im WRL: Klasse cLegoTerrain, Nutzlast 356 B. Translation +52,
// Quaternion +64 (in allen 12 Saetzen Identitaet), Skalierung +224, Ordner +92.
// Der Ordner enthaelt TERRDATA.TDF und TEXTURE<n>.MIP.
//
// Texturbindung (REA, FUN_004c84c0 @0x4c8626/0x4c8741): der Lader formatiert
// "Texture%i.tga" mit i = 1..N fortlaufend und legt die Handles in ein Array
// (+0x4a18). Lokaler Materialindex L (Slotbyte im Datensatz bei +0x118) ist
// damit TEXTURE<L+1>. Die Oberflaechennamen ueber terrain+0x124 -> cSurfaceManager
// sind Physikoberflaechen ("snow", "dusty"), KEINE Texturnamen; dass sie bei Sandy
// "textureN" heissen, ist Benennung, keine Bindung.
import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {inspectWorld} from './inspect_world.mjs';
import {inspectTdfSections} from './inspect_tdf_sections.mjs';
import {terrainPreviewMesh} from './terrain_preview_mesh.mjs';
import {snapshotTerrainRegion, buildPackedTerrainRecordOutputs} from './import_sandy_region.mjs';
import {terrainSurfaceReferences} from './import_sandy_material_references.mjs';

const hash = b => crypto.createHash('sha256').update(b).digest('hex');
export const WORLDS = ['SANDY', 'ARCTIC', 'CARCRAZE', 'DINO', 'MARS'];
export const TERRAIN_PAYLOAD = {bytes: 356, translation: 52, quaternion: 64, scale: 224, directory: 92, material_map: 0x124};
const RECORD = {base: 0x366020, stride: 0x120, count: 1024, slot_offset: 0x118};
const WHOLE = {startRecordRow: 0, startRecordColumn: 0, recordWidth: 32, recordHeight: 32};
const CORPUS = 'original-textures-upscaled-v1';

const cstr = (b, at) => b.toString('latin1', at, b.indexOf(0, at));
export const slug = s => s.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');

async function ciEntry(dir, name) {
  const hit = (await fs.readdir(dir)).filter(n => n.toUpperCase() === name.toUpperCase());
  if (hit.length !== 1) return null;
  return hit[0];
}
// Pfad aus dem WRL (gemischte Schreibweise, Backslashes) case-insensitiv im Extrakt aufloesen.
export async function resolveExtractPath(root, rel) {
  let cur = root; const parts = [];
  for (const p of rel.replaceAll('\\', '/').split('/').filter(Boolean)) {
    if (p === '.' || p === '..') throw Error('Unsafe path ' + rel);
    const h = await ciEntry(cur, p); if (!h) return null;
    cur = path.join(cur, h); parts.push(h);
  }
  return {abs: cur, rel: parts.join('/')};
}

// Lokale Indizes -> Texturnummer, Physikoberflaeche; reine Funktion fuer Tests.
export function recordSlots(tdf, terrainPayload, surfacePayload, index) {
  const at = RECORD.base + index * RECORD.stride;
  const refs = terrainSurfaceReferences(terrainPayload, surfacePayload, tdf.subarray(at, at + RECORD.stride));
  return refs.map(r => ({slot: r.slot, local: r.local_material_index, texture: r.local_material_index + 1, surface: r.surface_name}));
}

export async function importWorldTerrains(extractRoot, output) {
  const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const privateRoot = path.join(project, 'assets/imported_private');
  const out = path.resolve(output);
  if (path.dirname(out) !== privateRoot) throw Error('Output must be a direct child of assets/imported_private');
  const extract = await fs.realpath(extractRoot);
  const corpus = JSON.parse(await fs.readFile(path.join(privateRoot, CORPUS, 'manifest.json'), 'utf8'));
  const corpusBy = new Map(corpus.entries.map(e => [e.source.path.toUpperCase(), e]));
  await fs.mkdir(out);

  const index = {schema_version: 1, status: 'ORIGINAL_STORED_HEIGHTS_ALL_WORLDS', texture_corpus: CORPUS, worlds: [], terrains: []};
  const terrains = new Map();   // Schluessel: Ordner + Transformation -> Bundleeintrag

  for (const w of WORLDS) {
    const wrlRel = 'GAME DATA/SAVED WORLDS/' + w + '.WRL';
    const wrl = await fs.readFile(path.join(extract, wrlRel));
    const recs = inspectWorld(wrl).records;
    const sm = recs.filter(r => r.className === 'cSurfaceManager');
    if (sm.length !== 1) throw Error(w + ': cSurfaceManager count ' + sm.length);
    const sp = wrl.subarray(sm[0].payloadOffset, sm[0].payloadOffset + sm[0].payloadLength);
    const world = {world: w, source: {path: wrlRel, bytes: wrl.length, sha256: hash(wrl)}, terrain_records: []};

    for (const t of recs.filter(r => r.className === 'cLegoTerrain')) {
      const tp = wrl.subarray(t.payloadOffset, t.payloadOffset + t.payloadLength);
      if (tp.length !== TERRAIN_PAYLOAD.bytes) throw Error(w + ': terrain payload ' + tp.length);
      const f = o => tp.readFloatLE(o);
      const translation = [0, 4, 8].map(k => f(TERRAIN_PAYLOAD.translation + k));
      const quaternion = [0, 4, 8, 12].map(k => f(TERRAIN_PAYLOAD.quaternion + k));
      const rawScale = [0, 4, 8].map(k => f(TERRAIN_PAYLOAD.scale + k));
      if (quaternion.some((v, i) => v !== [0, 0, 0, 1][i])) throw Error(w + ': nonidentity terrain rotation');
      const dirRaw = cstr(tp, TERRAIN_PAYLOAD.directory);
      const dir = await resolveExtractPath(extract, dirRaw);
      if (!dir) throw Error(w + ': terrain directory missing ' + dirRaw);
      const recordName = cstr(tp, 4);   // Satzname bei Nutzlast +4, wie im Weltobjekt-Import
      const key = dir.rel.toUpperCase() + '|' + translation.join(',') + '|' + rawScale.join(',') + '|' + hash(tp.subarray(TERRAIN_PAYLOAD.material_map, TERRAIN_PAYLOAD.material_map + 64));
      const ref = {record_name: recordName, record_offset: t.offset, payload_offset: t.payloadOffset, directory: dirRaw, translation, scale: rawScale};
      if (terrains.has(key)) { terrains.get(key).wrl_records.push({world: w, ...ref}); world.terrain_records.push({...ref, bundle: terrains.get(key).id}); continue; }

      const tdfName = await ciEntry(dir.abs, 'TERRDATA.TDF');
      const tdf = await fs.readFile(path.join(dir.abs, tdfName));
      const layout = inspectTdfSections(tdf, {splitX: 32, splitZ: 32});
      const recSec = layout.sections.find(s => s.kind === 'records');
      if (recSec.offset !== RECORD.base || recSec.stride !== RECORD.stride) throw Error(w + ': TDF record layout differs');
      const chunk = snapshotTerrainRegion(tdf, layout, WHOLE);
      const heightFactor = tdf.readFloatLE(16);
      const scale = [rawScale[0], Math.fround(rawScale[1] * heightFactor), rawScale[2]];
      const mesh = terrainPreviewMesh({heights: chunk.heights, width: chunk.metadata.width, depth: chunk.metadata.depth, origin: chunk.metadata.origin, grid: [layout.header.width_raw, layout.header.depth_raw], scale, translation, diagonal: 'original'});
      const bounds = mesh.vertices.reduce((b, v) => ({min: v.map((n, i) => Math.min(n, b.min[i])), max: v.map((n, i) => Math.max(n, b.max[i]))}), {min: [Infinity, Infinity, Infinity], max: [-Infinity, -Infinity, -Infinity]});

      // Materialslots aller Datensaetze.
      const records = [], usage = {};
      for (let i = 0; i < RECORD.count; i++) {
        const s = recordSlots(tdf, tp, sp, i);
        for (const x of s) usage[x.texture] = (usage[x.texture] || 0) + 1;
        records.push({index: i, slots: s.map(x => [x.texture, x.surface])});
      }
      // Gleicher Ordner mit anderer Transformation/Materialtabelle (CARCRAZE track01
      // zweimal) bekommt einen Satznamen-Zusatz statt still zu kollidieren.
      let id = slug(w) + '-' + slug(path.basename(dir.rel));
      if ([...terrains.values()].some(e => e.id === id)) id += '-' + slug(recordName);
      const dest = path.join(out, id);
      await fs.mkdir(path.join(dest, 'textures'), {recursive: true});

      // Texturen: TEXTURE1..N (N wie im Lader: fortlaufend vorhandene Dateien).
      const textures = {}, files = {};
      for (let n = 1; ; n++) {
        const mipName = await ciEntry(dir.abs, 'TEXTURE' + n + '.MIP');
        if (!mipName) break;
        const mip = await fs.readFile(path.join(dir.abs, mipName));
        const srcPath = 'GAME DATA/' + path.relative(path.join(extract, 'GAME DATA'), path.join(dir.abs, mipName)).replaceAll('\\', '/');
        const e = corpusBy.get(srcPath.toUpperCase());
        if (!e || e.source.sha256 !== hash(mip)) throw Error('Texture not in corpus by path+sha: ' + srcPath);
        const l0 = e.levels.find(l => l.level === 0);
        const png = await fs.readFile(path.join(privateRoot, CORPUS, l0.png.file));
        if (hash(png) !== l0.png.sha256) throw Error('Corpus PNG hash mismatch ' + srcPath);
        files['textures/texture' + n + '.png'] = png;
        textures[n] = {file: 'textures/texture' + n + '.png', width: l0.width, height: l0.height,
          original_width: e.metadata.original_width ?? l0.width, original_height: e.metadata.original_height ?? l0.height,
          source: e.source, corpus_png_sha256: l0.png.sha256, used_by_records: usage[n] || 0};
      }
      // Gesamtbilder des Gelaendes (TerrainMipped 512x512, Terrain Layers 513x513), Rolle aus dem Code.
      const overview = {};
      for (const [file, key, role, evidence] of [
        ['TERRAINMIPPED.MIP', 'terrain-mipped', 'Gesamttextur der Fernstufe (Grobnetz 16x16, "Mip4Accel"); Handle +0x4A10', 'FUN_004c9fa0 laedt "TerrainMipped.tga"; FUN_004c8fe0 gibt +0x4A10 frei'],
        ['TERRAIN LAYERS.MIP', 'terrain-layers', 'Editor-Kontrollbild der Lagenzuordnung; vom Programm geschrieben, im Spiel nicht gelesen', 'FUN_004c95b0 -> FUN_004f5a10("terrain layers.tga") Schreibmodus 1, Kopf "AIF1"; Meldung "Too many layers in a grid"']]) {
        const mipName = await ciEntry(dir.abs, file);
        if (!mipName) continue;
        const mip = await fs.readFile(path.join(dir.abs, mipName));
        const srcPath = 'GAME DATA/' + path.relative(path.join(extract, 'GAME DATA'), path.join(dir.abs, mipName)).replaceAll('\\', '/');
        const e = corpusBy.get(srcPath.toUpperCase());
        if (!e || e.source.sha256 !== hash(mip)) throw Error('Overview not in corpus by path+sha: ' + srcPath);
        const l0 = e.levels.find(l => l.level === 0);
        const png = await fs.readFile(path.join(privateRoot, CORPUS, l0.png.file));
        if (hash(png) !== l0.png.sha256) throw Error('Corpus PNG hash mismatch ' + srcPath);
        files['textures/' + key + '.png'] = png;
        overview[key] = {file: 'textures/' + key + '.png', width: l0.width, height: l0.height, original_width: e.metadata.original_width ?? l0.width,
          original_height: e.metadata.original_height ?? l0.height, role, evidence, source: e.source};
      }
      const maxUsed = Math.max(...Object.keys(usage).map(Number));
      if (maxUsed > Object.keys(textures).length) throw Error(id + ': slot references TEXTURE' + maxUsed + ' beyond loaded set');

      const metadata = {...chunk.metadata, source_transform: {formula: 'preview=( (sampleX-256)*scale.x+translation.x, storedU16*scale.y+translation.y, (sampleZ-256)*scale.z+translation.z )', scale, translation, quaternion, wrl_scale: rawScale, tdf_height_factor: heightFactor, physical_units: 'UNRESOLVED'}, preview_aabb: bounds, mesh_summary: {vertices: mesh.vertices.length, triangles: mesh.indices.length / 3, winding: mesh.winding, topology: mesh.topology}};
      files['terrain-region.json'] = Buffer.from(JSON.stringify(metadata, null, 2) + '\n');
      files['terrain-heights.u16le'] = chunk.heights;
      files['mesh-data.json'] = Buffer.from(JSON.stringify(mesh) + '\n');
      files['record-slots.json'] = Buffer.from(JSON.stringify({schema_version: 1, record_count: RECORD.count, slot_format: '[texture number n -> textures/texture<n>.png, physics surface name]', index_convention: 'TDF record order, identical to terrain-record-<index>', records}) + '\n');
      Object.assign(files, buildPackedTerrainRecordOutputs(chunk.packed_records).files);
      // Rohes TDF aufbewahren: unabhaengige Pruefungen ohne work/extracted.
      files['originals/' + hash(tdf) + '.tdf'] = tdf;

      const manifestFiles = [];
      for (const [n, b] of Object.entries(files)) {
        await fs.mkdir(path.dirname(path.join(dest, n)), {recursive: true});
        await fs.writeFile(path.join(dest, n), b, {flag: 'wx'});
        manifestFiles.push({name: n, bytes: b.length, sha256: hash(b)});
      }
      const entry = {
        id, schema_version: 1, status: 'ORIGINAL_STORED_HEIGHTS_PROVISIONAL_MESH',
        world: w, directory: dir.rel,
        tdf: {path: 'GAME DATA/' + path.relative(path.join(extract, 'GAME DATA'), path.join(dir.abs, tdfName)).replaceAll('\\', '/'), bytes: tdf.length, sha256: hash(tdf), original_file: 'originals/' + hash(tdf) + '.tdf'},
        wrl_records: [{world: w, ...ref}],
        transform: metadata.source_transform, preview_aabb: bounds,
        grid: {width: chunk.metadata.width, depth: chunk.metadata.depth, height_range: [chunk.metadata.min, chunk.metadata.max]},
        texture_binding: {rule: 'local material index L -> TEXTURE<L+1>.MIP', evidence: 'REA FUN_004c84c0: sprintf("Texture%i.tga", i) for i=1..N into handle array +0x4a18', texture_corpus: CORPUS},
        textures, texture_usage: usage, overview_images: overview,
        uv_range: {u0: tp.readFloatLE(0xf4), v0: tp.readFloatLE(0xf8), u1: tp.readFloatLE(0xfc), v1: tp.readFloatLE(0x100),
          rule: 'Textur-UV laeuft linear von (u0,v0) bis (u1,v1) ueber das Gelaenderaster; Schritt je Vertex = (u1-u0)/(Breite-1) bzw. (v1-v0)/(Tiefe-1)',
          evidence: 'FUN_004c81e0: Nutzlast +0xF4..+0x100 -> Objekt +0x49F8..+0x4A04; FUN_004ea690: (+0x4A00 - +0x49F8) / (+0x1C8 - 1)'},
        records: {...RECORD},
        blend_weights: {rule: 'point u16 at +6: slot i (0..3) weight = (w >> (4*i)) & 0xF; slots from record +0x118, -1 ends; normalise by sum of weights',
          evidence: 'Ghidra FUN_004cb780: per slot nibble weight, weighted average of per-material data over the cell area, sum < threshold -> default material',
          scope: 'physics/surface mixing (normalised) per FUN_004cb780; rendering see render_rule'},
        render_rule: {passes: 'pass 0: texture of slot 0 opaque; pass i=1..count-1 (count = record byte +0x11F): texture of slot i drawn over it',
          vertex_factor: 'weight nibble i * 16 (0..240): vertex alpha = w<<4, or with the other vertex format grey colour table 0x54B07C[w] = 0xFF000000 | (w*16)*0x010101',
          normalised: false, slot0_weight_used_for_drawing: false,
          evidence: 'Ghidra FUN_004ea690 (terrain renderer, texture handles from +0x4A18 via slot byte +0x118+i)'},
        point_format: {bytes: 8, fields: '+0 u16 height, +2 i8 normal x, +3 i8 normal y, +4 i8 normal z, +5 flags (bit0 hole), +6 u16 four 4-bit slot weights',
          evidence: 'Ghidra FUN_004cace0 (LOD averaging of points), FUN_004c3f40, FUN_004cb780'},
        cell_topology: {diagonal: '(x,z)-(x+1,z+1)', triangles: ['(x,z),(x,z+1),(x+1,z+1)', '(x,z),(x+1,z+1),(x+1,z)'],
          hole_flag: 'point byte +5 bit 0 set -> no ground in the cell (height query returns none)',
          evidence: 'Ghidra FUN_004c4200: slope test against corner (x+1,z+1) picks the triangle; FUN_004c3f40 returns ~byte5&1'},
        original_topology_verified: true, original_blend_verified: true,
        files: manifestFiles
      };
      await fs.writeFile(path.join(dest, 'manifest.json'), JSON.stringify(entry, null, 2) + '\n', {flag: 'wx'});
      terrains.set(key, entry);
      world.terrain_records.push({...ref, bundle: id});
    }
    index.worlds.push(world);
  }
  // wrl_records der Mehrfachverwendungen ins jeweilige Manifest nachtragen.
  for (const e of terrains.values()) {
    if (e.wrl_records.length > 1) {
      const p = path.join(out, e.id, 'manifest.json');
      await fs.writeFile(p, JSON.stringify(e, null, 2) + '\n');
    }
    index.terrains.push({id: e.id, world: e.world, directory: e.directory, wrl_record_count: e.wrl_records.length, textures: Object.keys(e.textures).length, preview_aabb: e.preview_aabb});
  }
  // Rohquellbeleg beim Export: Startgitter ("Track N Pos M") gegen jedes Gelaende
  // der Welt. Ein Gitter "steht" auf einem Gelaende, wenn alle Plaetze innerhalb
  // liegen und -0,5 .. 4 Einheiten darueber.
  const {makeSampler} = await import('./import_sandy_island_terrain.mjs');
  index.checks = {start_grids: []};
  for (const w of index.worlds) {
    const wrl = await fs.readFile(path.join(extract, w.source.path));
    const starts = inspectWorld(wrl).records.filter(r => r.className === 'cRaceStartPos')
      .map(r => ({name: cstr(wrl, r.payloadOffset + 4), p: [52, 56, 60].map(o => wrl.readFloatLE(r.payloadOffset + o))}));
    const grids = {};
    for (const s of starts) { const m = s.name.match(/^Track (\d+) /); if (m) (grids[m[1]] ||= []).push(s.p); }
    for (const id of [...new Set(w.terrain_records.map(r => r.bundle))]) {
      const meta = JSON.parse(await fs.readFile(path.join(out, id, 'terrain-region.json'), 'utf8'));
      const sample = makeSampler(await fs.readFile(path.join(out, id, 'terrain-heights.u16le')), meta);
      for (const [track, pts] of Object.entries(grids)) {
        const d = pts.map(p => { const h = sample(p); return h === null ? null : p[1] - h; });
        const inside = d.filter(v => v !== null);
        index.checks.start_grids.push({world: w.world, track: Number(track), terrain: id, slots: pts.length,
          inside: inside.length, on_surface: inside.filter(v => v > -0.5 && v < 4).length,
          clearance_range: inside.length ? [Math.min(...inside), Math.max(...inside)] : null});
      }
    }
  }
  index.notes = [
    'CARCRAZE hat mehrere cLegoTerrain-Saetze (je Strecke einer); welcher je Rennen aktiv ist, steht nicht im Gelaendesatz.',
    'CARCRAZE Zuordnung aus KI-Linien (Median-Abstand ~1 Einheit): Strecke 1-4 -> track01-04, Bonus -> track05. Strecke 3 startet auf cc_bridge (Laserbruecke, y 94,5). Strecke 5 faehrt vollstaendig auf Objektstrassen (CC_ROAD_QUARTER01-04, CC_ROAD_RAMPS; 608/608 KI-Punkte) ueber track05.',
    'Gleiche Gelaende (Ordner + Transformation + Materialtabelle) sind einmal exportiert und in wrl_records mehrfach referenziert.'
  ];
  index.axes_units = {
    up_axis: {value: '+Y', status: 'VERIFIED', evidence: 'alle 40+ Startplaetze up=[0,1,0]; Gelaendehoehe auf Y (FUN_004c3f40: Argument 4[1] = Hoehe*Skalierung)'},
    rotation: {value: 'k*90 Grad um +Y: (x,z)->(z,-x)', status: 'VERIFIED', evidence: 'FUN_00404ff0 (Autolader)'},
    handedness_for_rendering: {value: 'LINKSHAENDIG (x rechts, y oben, z vorwaerts in die Szene)', status: 'VERIFIED',
      evidence: [
        'FUN_004de2e0: Projektion _11=cot(fovx/2), _22=cot(fovy/2), _33=f/(f-n), _34=+1, _43=-n*f/(f-n) = D3DXMatrixPerspectiveLH; SetTransform(D3DTS_PROJECTION=3)',
        'FUN_004de080/FUN_004de110: einzige Weltmatrix (SetTransform 0x100) = Rotation (3x3) + Translation, keine Spiegelung; Rotationen aus Quaternionen (det +1)',
        'Culling: Render-State 0x16 (CULLMODE) = 3 (CCW) -> Vorderseiten im Bild im Uhrzeigersinn',
        'Spiegelmodus (Flag +0x80C == 1): _11 *= -1 (Konstante 0x52F2D4 = -1.0) und CULLMODE 2 (CW); im Normalbetrieb aus'],
      godot_conversion: 'z spiegeln: Position (x,y,z)->(x,y,-z); Quaternion (x,y,z,w)->(-x,-y,z,w); Euler-Drehung um Y negieren; Dreiecksreihenfolge umkehren, damit die Vorderseiten erhalten bleiben'},
    length_unit: {value: 'Meter (Entwicklerkonvention)', status: 'ANALYZED',
      evidence: 'Editor-Markermodell "Game Data\\\\Editor Only\\\\Control Point\\\\Models\\\\1 meter white diamond.MD2" (EXE 0x54A1B0; Modell nicht ausgeliefert, Groesse ungeprueft); plausibel: Radspur 1,6, Radstand 2,4 (Radtabelle Chassis 0)'},
    gravity: {value: -19, note: 'Weltgravitation Sandy (sandy-world-gravity-v1); Zeitbasis der Integration ungeklaert, daher kein Beleg fuer die Einheit'}
  };
  await fs.writeFile(path.join(out, 'index.json'), JSON.stringify(index, null, 2) + '\n', {flag: 'wx'});
  return index;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const a = process.argv.slice(2), o = {};
  for (let i = 0; i < a.length; i += 2) o[a[i].replace(/^--/, '')] = a[i + 1];
  if (!o['extract-root'] || !o.output) throw Error('Usage: --extract-root PATH --output assets/imported_private/world-terrains-v1');
  const r = await importWorldTerrains(o['extract-root'], o.output);
  console.log(JSON.stringify(r.terrains, null, 1));
}

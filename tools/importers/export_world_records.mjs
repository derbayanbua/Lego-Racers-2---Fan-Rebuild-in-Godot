// Vollstaendiger, verlustfreier Export ALLER Saetze aller Welten:
// world-objects-v1/<welt>/records.json - je Satz Klasse, Name, Elternname,
// Versaetze, Rohnutzlast (Base64), belegte Felder nach Klassenschema und
// alle in der Nutzlast stehenden Dateiverweise, aufgeloest auf die Bundles.
//
// Was hier "belegt" heisst, steht je Feld in FIELD_EVIDENCE. Alles andere bleibt
// in der Rohnutzlast erhalten und ist damit spaeter ohne Rueckgriff auf das
// Original nachlesbar.
import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {readWorldObjects} from './import_sandy_world_objects.mjs';
import {quaternionToOriginalMatrix} from './inspect_object_bases.mjs';
import {WORLDS} from './import_world_terrains.mjs';

const hash = b => crypto.createHash('sha256').update(b).digest('hex');
export const FILE_EXT = /\.(md2|tga|ifl|bsb|bsa|skn|txt|aif|wav|vag)$/i;

// Gemeinsame Basis: Position +52, Quaternion +64. Belegt je Klasse dadurch, dass
// das Quaternion bei ALLEN Saetzen der Klasse in allen fuenf Welten Einheitslaenge
// hat (Inventur 17.11.2026).
export const BASE52 = ['cGeneralStatic', 'cGeneralMobile', 'cWeaponPickup', 'cCinematicCamera', 'cFoyerStartPos', 'cRaceStartPos',
  'cCheckPoint', 'cThePits', 'cThrusterMobile', 'cBonusPickup', 'cReverbGateway', 'cAwardDisplay', 'cSkeleton', 'cBonusVortex',
  'cGoldenBrick', 'cLegoTerrain', 'cLegoStomperMech', 'cSteamPoint', 'cPatch', 'cWheel'];
// Um 4 B verschoben (Position +56, Quaternion +68): cMiniFig (81/81, auf dem Gelaende).
// cCamera war hier bis 17.11. falsch eingeordnet: +52..+64 ist ein Bildausschnitt.
export const BASE56 = ['cMiniFig'];
// Abweichende Lage von Position/Quaternion (Quaternion Einheit bei allen Saetzen).
export const BASE_OTHER = {cCamera: [84, 68], cSunFlare: [68, 52], cWaterSheet: [308, 320]};

// Feldschemata aus der Inventur aller Saetze aller Welten (17.11.2026). Jedes Feld
// traegt seinen Beleg; "DATEN" = aus Wertebereichen/Einheitslaenge ueber alle
// Saetze, nicht am Lader nachgelesen. Typen: f, f3, f4, rgba, u32, i32, d3dcolor, text24, text128.
const D = 'DATEN';
export const CLASS_FIELDS = {
  cDirectionalLight: [[52, 'rgba', 'colour_0', D + ': RGBA 0..0,43 (wie D3DLIGHT8-Farbblock, Reihenfolge Diffus/Spekular/Umgebung nicht belegt)'],
    [68, 'rgba', 'colour_1', D], [84, 'rgba', 'colour_2', D], [100, 'f3', 'direction', D + ': Richtungsvektor']],
  cPointLight: [[52, 'rgba', 'colour_0', D], [68, 'rgba', 'colour_1', D], [84, 'rgba', 'colour_2', D], [100, 'f3', 'position', D + ': Weltkoordinaten'],
    [112, 'f', 'range', D + ': 25..2000'], [116, 'f', 'attenuation_0', D], [120, 'f', 'attenuation_1', D], [124, 'f', 'attenuation_2', D + ': immer 0']],
  cAmbientLight: [[52, 'd3dcolor', 'colour', D + ': gepackte ARGB-Farbe (als Float winzig)']],
  cKillBox: [[52, 'f3', 'centre', D], [64, 'f3', 'size', D + ': 15..2000 / 1..270 / 5..2000']],
  cKillSphere: [[52, 'f3', 'centre', D], [64, 'f', 'radius', D + ': 5..80']],
  // Lader/Laufzeit REA (Ghidra-Headless, Funktionen aus der Vtable 0x536b2c angelegt):
  // FUN_004d7510 Aufbau, FUN_004d7680 je Bild.
  cSpinner: [[52, 'f3', 'axis', 'CODE FUN_004d7680: Drehachse des Elternobjekts'],
    [64, 'f', 'speed', 'CODE FUN_004d7680: Drehtempo in Grad/s (im Code nach Bogenmass umgerechnet)'],
    [68, 'f3', 'move_dir', 'CODE FUN_004d7510/FUN_004d7680: Richtung einer linearen Hin-und-her-Fahrt'],
    [80, 'f', 'move_range', 'CODE: Fahrstrecke; an 0 und move_range kehrt die Richtung um'],
    [84, 'f', 'move_speed', 'CODE: Fahrtempo (Einheiten/s)'],
    [88, 'f', 'move_start', 'CODE: Startposition auf der Strecke, auf move_range begrenzt. Fahrt aktiv nur wenn Strecke, Tempo und Richtung ueber Schwellwert']],
  cMapMarker: [[52, 'f3', 'position', D], [64, 'u32', 'group', D + ': 1..5 (Sandy 1..4); mit slot bildet es ein Raster - jede Kombination genau einmal je Welt, keine Streckennummer'],
    [68, 'u32', 'slot', D + ': 1..3']],
  // CODE FUN_004b9e40 (Konstruktor), FUN_004ba280/FUN_004ba3b0 (Projektion). Die vier
  // Kameras sind die Editor-Vier-Ansichten (1 perspektivisch + 3 orthografisch), KEIN
  // Splitscreen - korrigiert am 17.11.
  cCamera: [[52, 'u32', 'viewport_x', 'CODE: Bildausschnitt'], [56, 'u32', 'viewport_y', 'CODE'],
    [60, 'u32', 'viewport_w', 'CODE'], [64, 'u32', 'viewport_h', 'CODE'],
    [96, 'u32', 'flags_96', 'CODE: nur Bit 7 gelesen (>>7 &1) = perspektivisch (1) / orthografisch (0); uebrige Bits Speicherreste'],
    [100, 'f', 'ortho_scale', 'CODE: Massstab der orthografischen Projektion (statt Sichtfeld an die Projektion uebergeben)']],
  cSunFlare: [],
  cWaterSheet: [[52, 'text128', 'texture_a', D], [180, 'text128', 'texture_b', D], [336, 'u32', 'value_336', 'ungedeutet 1..2'], [340, 'u32', 'value_340', 'ungedeutet 1..2'],
    [344, 'f', 'size_x', D + ': 3..370'], [348, 'f', 'size_z', D + ': 10..390'],
    [352, 'f', 'texture_repeat_x', 'BEOBACHTET: 1..5, kachelartig'], [356, 'f', 'texture_repeat_z', 'BEOBACHTET'],
    [360, 'f', 'scroll_speed', 'BEOBACHTET: 0,009..0,05'], [364, 'u32', 'value_364', 'ungedeutet 1..100'],
    [372, 'rgba', 'colour_0', D + ': wie Licht-/Materialfarbbloecke'], [388, 'rgba', 'colour_1', D], [404, 'rgba', 'colour_2', D + ': Werte bis 2 (Faktor)']],
  cSkyBox: [[52, 'text128', 'model', D]],
  cSea: [[52, 'text24', 'text_52', 'ungedeutet'], [76, 'text128', 'texture_list', D + ': IFL']],
  Sound: [[52, 'text24', 'sound_a', D + ': Name'], [76, 'text24', 'sound_b', D], [100, 'text128', 'directory', D], [252, 'f', 'volume_a', D + ': 0,6..1'], [256, 'f', 'volume_b', D],
    [260, 'f', 'pitch', D + ': 0,75..1,25'], [228, 'text24', 'text_228', 'BEOBACHTET: meist "Empty"'],
    [280, 'f', 'distance_min', D + ': -1..300; -1 = keine Grenze'], [284, 'f', 'distance_max', D + ': -1..500; -1 = keine Grenze (auch bei gesetztem min, z. B. 60/-1), sonst >= min'],
    [276, 'u32', 'value_276', 'CODE: nicht gelesen (siehe unten)']],
  // CODE FUN_004ff930: Der Sound-Satz erzeugt KEIN Objekt; der Lader reicht nur den Text
  // bei +52 an den Sound-Manager (Methode +0x34) weiter. Lautstaerke, Tonhoehe, Hoerweiten
  // und Flags liest die PC-Fassung nicht - die Werte oben sind Editordaten.
  cWorldProperties: [[52, 'f', 'gravity', D + ': -19 in allen Welten (Schwerkraftwert, von der Spielcodeseite belegt)']],
  // CODE FUN_004b5ff0 (Konstruktor): +52 -> Objekt+0x864, +56 -> +0x460, +60 -> +0x45c,
  // +64 -> +0x58. Fuer +52 und +60 gibt es im ganzen Programm keinen lesenden Zugriff
  // (Volltextsuche ueber alle dekompilierten Funktionen) - nur Laden und Rueckschreiben.
  cAISupervisor: [[52, 'u32', 'value_52', 'CODE: geladen und gespeichert, im Spiel nie gelesen (Editorwert); meist 1'],
    [60, 'u32', 'value_60', 'CODE: geladen und gespeichert, im Spiel nie gelesen; immer 1'],
    [56, 'u32', 'quad_count', D + ': == Zahl der cAIQuad-Saetze der Linie, alle Strecken'], [64, 'u32', 'section_count', D + ': == Zahl der cAISection-Saetze der Linie, alle Strecken']],
  cCheckPointSupervisor: [[52, 'u32', 'start_checkpoint', D + ': 1-basierter Index des Checkpoints am Startgitter, 23/24 (Ausnahme Car Craze Track 3, Start auf Bauten)'],
    [56, 'u32', 'checkpoint_count', D + ': == Zahl der Checkpoints mit diesem Elternnamen, alle Strecken']]
};
export function readFields(payload, cls) {
  const out = {};
  for (const [o, t, name, evidence] of CLASS_FIELDS[cls] || []) {
    if (o + 4 > payload.length) continue;
    const f = k => payload.readFloatLE(o + k);
    const txt = n => { const e = payload.indexOf(0, o); return payload.toString('latin1', o, e < 0 || e > o + n ? o + n : e); };
    const v = t === 'f' ? f(0) : t === 'f3' ? [f(0), f(4), f(8)] : t === 'f4' || t === 'rgba' ? [f(0), f(4), f(8), f(12)]
      : t === 'u32' ? payload.readUInt32LE(o) : t === 'i32' ? payload.readInt32LE(o)
      : t === 'd3dcolor' ? (c => ({a: c >>> 24, r: (c >>> 16) & 255, g: (c >>> 8) & 255, b: c & 255}))(payload.readUInt32LE(o))
      : t === 'text24' ? txt(24) : txt(128);
    out[name] = {offset: o, value: v, evidence};
  }
  return out;
}

// Dateipfade: nullterminierte Zeichenkette, die mit "game data\" beginnt und auf
// eine bekannte Endung endet. Danach stehen teils Reste alter Eingaben (" body.md2"),
// die NICHT als Verweis zaehlen - nur der Text bis zur ersten Null.
export function findFileRefs(payload) {
  const refs = [];
  const text = payload.toString('latin1');
  for (const m of text.matchAll(/game data\\/gi)) {
    const at = m.index;
    // Mitte eines anderen PFADES ausschliessen - nur Buchstabe, Ziffer, Unterstrich,
    // Leerzeichen oder Backslash davor. Andere druckbare Bytes sind Teil eines Floats
    // davor (z. B. 0x3e '>' vor dem Modellpfad bei +108 in cSkeleton); die frueher
    // strengere Regel verlor genau diese Verweise.
    if (at > 0 && /[A-Za-z0-9_ \\]/.test(String.fromCharCode(payload[at - 1]))) continue;
    const end = payload.indexOf(0, at);
    const s = payload.toString('latin1', at, end < 0 ? payload.length : end);
    if (FILE_EXT.test(s) || /\\$|[^.\\]+$/.test(s)) refs.push({offset: at, path: s});
  }
  return refs;
}

export async function exportWorldRecords(extractRoot, objectsBundle, {modelsBundle, texturesBundle}) {
  const gm = JSON.parse(await fs.readFile(path.join(modelsBundle, 'manifest.json'), 'utf8'));
  const gltfOf = new Map(gm.entries.map(e => [e.source.toUpperCase(), e.gltf]));
  const tm = JSON.parse(await fs.readFile(path.join(texturesBundle, 'manifest.json'), 'utf8'));
  const texOf = new Map(tm.entries.map(e => [e.source.path.toUpperCase(), e]));
  const skinPath = path.join(path.dirname(modelsBundle), 'skinned-models-v1', 'manifest.json');
  const wavOf = new Map();
  try { for (const f of JSON.parse(await fs.readFile(path.join(path.dirname(modelsBundle), 'sounds-v1', 'conversion-manifest.json'), 'utf8')).files)
    wavOf.set(f.sourceRelative.toUpperCase(), 'sounds-v1/' + f.outputRelative); } catch {}
  const skinOf = new Map();
  try { for (const m of JSON.parse(await fs.readFile(skinPath, 'utf8')).models) if (m.gltf) skinOf.set(m.model.toUpperCase(), 'skinned-models-v1/' + m.gltf); } catch {}
  // Alle Dateien im Extrakt (Gross/klein egal) fuer Existenz und Rohkopien.
  const files = new Map();
  const walk = async (d, rel) => { for (const e of await fs.readdir(d, {withFileTypes: true})) {
    const r = rel ? rel + '/' + e.name : e.name;
    e.isDirectory() ? await walk(path.join(d, e.name), r) : files.set(r.toUpperCase(), r);
  } };
  await walk(extractRoot, '');

  const summary = [];
  for (const w of WORLDS) {
    const dir = path.join(objectsBundle, w.toLowerCase());
    const manifest = JSON.parse(await fs.readFile(path.join(dir, 'manifest.json'), 'utf8'));
    const data = await fs.readFile(path.join(dir, manifest.original.file));   // aufbewahrte Roh-WRL
    if (hash(data) !== manifest.original.sha256) throw Error('ORIGINAL_HASH ' + w);
    const {records, text, f, u} = readWorldObjects(data);
    const out = [], unresolved = {}, kinds = {};
    const keepRaw = new Map();
    for (const r of records) {
      const payload = data.subarray(r.payloadOffset, r.payloadOffset + r.payloadLength);
      const rec = {class: r.className, name: r.name, parent: r.parent, record_offset: r.offset, payload_offset: r.payloadOffset,
        payload_bytes: r.payloadLength, payload_base64: payload.toString('base64')};
      const p = r.payloadOffset;
      const base = (po, qo) => {
        const q = [f(p + qo), f(p + qo + 4), f(p + qo + 8), f(p + qo + 12)], m = quaternionToOriginalMatrix(q);
        return {position: [f(p + po), f(p + po + 4), f(p + po + 8)], quaternion: q, forward: [m[2], m[5], m[8]], up: [m[1], m[4], m[7]]};
      };
      if (BASE52.includes(r.className)) rec.transform = base(52, 64);
      else if (BASE56.includes(r.className)) rec.transform = base(56, 68);
      else if (BASE_OTHER[r.className]) rec.transform = base(...BASE_OTHER[r.className]);
      if (CLASS_FIELDS[r.className]) rec.fields = readFields(payload, r.className);
      rec.files = findFileRefs(payload).map(ref => {
        const norm = ref.path.replace(/\\/g, '/').replace(/^game data\//i, 'GAME DATA/');
        const ext = (norm.match(FILE_EXT) || [, ''])[1].toUpperCase();
        kinds[ext || 'DIR'] = (kinds[ext || 'DIR'] || 0) + 1;
        const o = {offset: ref.offset, path: ref.path, kind: ext || 'DIRECTORY'};
        if (ext === 'MD2') o.gltf = gltfOf.get(norm.toUpperCase()) || null;
        else if (ext === 'SKN') {
          // .skn = MD2 gleichen Namens mit SKN0-Chunk (nur die 19 Hautmodelle tragen ihn;
          // .skn-Dateien gibt es im Spiel nicht). Aufgeloest auf skinned-models-v1.
          const md2 = norm.replace(/\.skn$/i, '.MD2').toUpperCase();
          o.skin_model = files.get(md2) || null;
          o.skinned_gltf = o.skin_model ? (skinOf.get(md2) || null) : null;
          o.gltf = gltfOf.get(md2) || null;
        }
        else if (ext === 'VAG') {
          // PS2-Endung; der PC-Lader schreibt sie auf .aif um (FUN_004b09b0, belegt von
          // der Spielcodeseite fuer native-item-audio-v2). Aufgeloest auf sounds-v1.
          const aif = norm.replace(/\.vag$/i, '.AIF').toUpperCase();
          o.sound_source = files.get(aif) || null;
          o.wav = o.sound_source ? (wavOf.get(o.sound_source.replace(/^GAME DATA\/SOUNDS\//i, '').toUpperCase()) || null) : null;
        }
        else if (ext === 'TGA') { const e = texOf.get(norm.replace(/\.tga$/i, '.MIP').toUpperCase()) || texOf.get(norm.toUpperCase()); o.texture = e ? e.id : null; }
        else if (ext) { const real = files.get(norm.toUpperCase()); o.exists = Boolean(real); if (real) keepRaw.set(real.toUpperCase(), real); }
        const resolved = ext === 'MD2' ? o.gltf : ext === 'SKN' ? o.skinned_gltf : ext === 'VAG' ? o.wav : ext === 'TGA' ? o.texture : ext ? o.exists : true;
        if (!resolved) unresolved[r.className + ' ' + ext] = (unresolved[r.className + ' ' + ext] || 0) + 1;
        return o;
      });
      out.push(rec);
    }
    // Nicht-Modell-Dateien (BSB, SKN, IFL, ...) byteidentisch mitnehmen.
    const rawFiles = [];
    for (const real of keepRaw.values()) {
      const b = await fs.readFile(path.join(extractRoot, real));
      const name = 'originals/' + hash(b) + path.extname(real).toLowerCase();
      await fs.writeFile(path.join(dir, name), b).catch(() => {});
      rawFiles.push({source: real, bytes: b.length, sha256: hash(b), file: name});
    }
    const body = Buffer.from(JSON.stringify({schema_version: 1, world: w,
      field_evidence: {
        name: '+4, 24 B, alle Klassen', parent: '+28, 24 B, alle Klassen',
        transform_base52: 'Position +52, Quaternion +64 - Einheitsquaternion bei allen Saetzen der Klassen in BASE52',
        transform_base56: 'Position +56, Quaternion +68 - cMiniFig, cCamera',
        files: 'nullterminierte "game data\\..."-Pfade in der Nutzlast; Reste hinter der Null zaehlen nicht',
        payload_base64: 'vollstaendige Rohnutzlast, nichts weggelassen'},
      base52_classes: BASE52, base56_classes: BASE56, raw_files: rawFiles, records: out}) + '\n');
    await fs.writeFile(path.join(dir, 'records.json'), body);
    manifest.records = {file: 'records.json', bytes: body.length, sha256: hash(body), count: out.length,
      classes: new Set(out.map(r => r.class)).size, file_refs: kinds, unresolved, raw_files: rawFiles.length};
    manifest.files = manifest.files.filter(x => x.name !== 'records.json').concat([{name: 'records.json', bytes: body.length, sha256: hash(body)}],
      rawFiles.filter(x => !manifest.files.some(y => y.name === x.file)).map(x => ({name: x.file, bytes: x.bytes, sha256: x.sha256})));
    await fs.writeFile(path.join(dir, 'manifest.json'), JSON.stringify(manifest, null, 1) + '\n');
    summary.push({world: w, ...manifest.records});
  }
  return summary;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const priv = path.join(project, 'assets/imported_private');
  const s = await exportWorldRecords(path.join(project, 'work/extracted'), path.join(priv, 'world-objects-v1'),
    {modelsBundle: path.join(priv, 'source-models-gltf-v1'), texturesBundle: path.join(priv, 'original-textures-upscaled-v1')});
  console.log(JSON.stringify(s, null, 1));
}

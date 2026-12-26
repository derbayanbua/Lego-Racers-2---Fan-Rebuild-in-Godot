// Skelette (.BSB "SKELBIN") und Animationen (.BSA "ANIMBIN") nach
// assets/imported_private/animations-v1 als JSON, Rohdateien byteidentisch.
//
// BSB (20/20 belegt): +0 "SKELBIN\0", +8 u32 Version (2), +0x0C u32 Dateigroesse,
// +0x10 u32 Knochenzahl n, +0x14 u32 0x30 (Beginn Knochen), +0x18 u32 m,
// +0x1C u32 Beginn Abschnitt 2 (== 0x30 + n*32), +0x20 u32 ungedeutet,
// +0x24 3 x f32 ungedeutet. Knochen je 32 B: u16 Index (== laufende Nummer),
// u16 Eltern (0xffff = Wurzel, sonst < Index), 4 x f32 Quaternion, 3 x f32 Position.
// Abschnitt 2: m Saetze zu 32 B, ungedeutet (Rohwerte exportiert).
//
// BSA (150/150 belegt): +0 "ANIMBIN\0", +8 u32 Version (2), +0x0C u32 Dateigroesse,
// +0x10 u16 Bildzahl f, +0x12 u16 Flag (deckt sich NICHT sauber mit "LOOP" im
// Namen - ungedeutet), +0x14 f32 Bilder/s, +0x18 u32 Knochenzahl k, +0x1C f32
// ungedeutet (== -fps/30 beobachtet). Je Bild 24 B (zwei Vektoren, ungedeutet)
// + k Quaternionen zu 16 B. Groesse == 32 + f*(24+16k) bei 150/150, alle 89.331
// Quaternionen Einheitslaenge.
// Quaternionfolge (x,y,z,w) angenommen wie in den WRL-Saetzen; nicht am Loader belegt.
import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';

const hash = b => crypto.createHash('sha256').update(b).digest('hex');
const f3 = (b, o) => [b.readFloatLE(o), b.readFloatLE(o + 4), b.readFloatLE(o + 8)];
const f4 = (b, o) => [b.readFloatLE(o), b.readFloatLE(o + 4), b.readFloatLE(o + 8), b.readFloatLE(o + 12)];

export function parseBsb(b) {
  if (b.toString('latin1', 0, 8) !== 'SKELBIN\0') throw Error('BSB_MAGIC');
  const size = b.readUInt32LE(12), n = b.readUInt32LE(16), start = b.readUInt32LE(20), m = b.readUInt32LE(24), sec2 = b.readUInt32LE(28);
  if (size !== b.length || start !== 0x30 || sec2 !== 0x30 + n * 32 || sec2 + m * 32 !== b.length) throw Error('BSB_LAYOUT');
  const bones = [];
  for (let i = 0; i < n; i++) {
    const o = 0x30 + i * 32, index = b.readUInt16LE(o), parent = b.readUInt16LE(o + 2);
    if (index !== i || !(parent === 0xffff || parent < i)) throw Error('BSB_BONE ' + i);
    bones.push({index, parent: parent === 0xffff ? -1 : parent, rotation: f4(b, o + 4), translation: f3(b, o + 20)});
  }
  const section2 = Array.from({length: m}, (_, i) => b.subarray(sec2 + i * 32, sec2 + i * 32 + 32).toString('hex'));
  // Abschnitt 2 = Animationstabelle: je Satz ein nullterminierter Name (32 B, dahinter
  // alte Pufferreste). Belegt: alle 139 Namen haben eine BSA gleichen Namens im Ordner.
  const animation_table = Array.from({length: m}, (_, i) => { const r = b.subarray(sec2 + i * 32, sec2 + i * 32 + 32), e = r.indexOf(0); return r.toString('latin1', 0, e < 0 ? 32 : e); });
  // +0x20 Kopf-/Blickknochen (-1 = keiner; DATEN: Ende der Wirbelkette, Minifigur Knochen 13 =
  // hoechster, bewegt sich beim Umschauen am zweitstaerksten), +0x24 Blickrichtung im
  // Knochenraum - nur bei der Minifigur gefuellt (Laenge 0,987), sonst Speicherreste.
  const head = b.readUInt32LE(32);
  return {version: b.readUInt32LE(8), head_bone: head === 0xffffffff ? -1 : head, look_direction: f3(b, 36), header_u32_20: head, header_f32_24: f3(b, 36), bones, animation_table, section2_hex: section2};
}

export function parseBsa(b) {
  if (b.toString('latin1', 0, 8) !== 'ANIMBIN\0') throw Error('BSA_MAGIC');
  const size = b.readUInt32LE(12), frames = b.readUInt16LE(16), flag = b.readUInt16LE(18), fps = b.readFloatLE(20), k = b.readUInt32LE(24);
  const per = 24 + 16 * k;
  if (size !== b.length || b.length !== 32 + frames * per) throw Error('BSA_LAYOUT');
  return {version: b.readUInt32LE(8), frame_count: frames, flag_u16_12: flag,
    root_motion_as_velocity: (flag & 1) === 1,   // CODE FUN_004f68f0
    fps, bone_count: k, header_f32_1c: b.readFloatLE(28),
    frames: Array.from({length: frames}, (_, fr) => {
      const o = 32 + fr * per;
      // vec_a = Wurzelverschiebung, vec_b = Wurzelgeschwindigkeit
      // (DATEN: vec_b == (vec_a[i+1]-vec_a[i])*fps bei 3589/3697 Bildpaaren).
      return {vec_a: f3(b, o), vec_b: f3(b, o + 12), root_translation: f3(b, o), root_velocity: f3(b, o + 12), rotations: Array.from({length: k}, (_, j) => f4(b, o + 24 + j * 16))};
    })};
}

export async function importAnimations(extractRoot, outDir) {
  const out = path.resolve(outDir);
  await fs.mkdir(path.join(out, 'originals'), {recursive: true});
  const found = [];
  const walk = async (d, rel) => { for (const e of await fs.readdir(d, {withFileTypes: true})) {
    const r = rel + '/' + e.name;
    if (e.isDirectory()) await walk(path.join(d, e.name), r); else if (/\.(bsa|bsb)$/i.test(e.name)) found.push(r.slice(1));
  } };
  await walk(extractRoot, '');
  const skeletons = [], animations = [], files = [];
  for (const rel of found.sort()) {
    const b = await fs.readFile(path.join(extractRoot, rel));
    const orig = 'originals/' + hash(b) + path.extname(rel).toLowerCase();
    await fs.writeFile(path.join(out, orig), b);
    if (!files.some(f => f.name === orig)) files.push({name: orig, bytes: b.length, sha256: hash(b)});
    const source = {path: rel, bytes: b.length, sha256: hash(b), file: orig};
    if (/\.bsb$/i.test(rel)) skeletons.push({source, directory: path.posix.dirname(rel), ...parseBsb(b)});
    else animations.push({source, directory: path.posix.dirname(rel), name: path.posix.basename(rel).replace(/\.bsa$/i, ''), ...parseBsa(b)});
  }
  // Zuordnung Animation -> Skelett: gleicher Ordner und gleiche Knochenzahl,
  // sonst gleiche Knochenzahl im naechsthoeheren Ordner. Mehrdeutiges bleibt null.
  // Nicht in Tabelle/Skripten, aber vom Programm direkt geladen (REA-String 0x548618).
  const PROGRAM_LOADED = ['CB_IDLE'];
  for (const a of animations) {
    const listed = skeletons.find(s => s.directory === a.directory && s.animation_table.some(n => n.toUpperCase() === a.name.toUpperCase()));
    a.in_skeleton_table = Boolean(listed);
    a.loaded_by_program_string = PROGRAM_LOADED.includes(a.name.toUpperCase());
    if (listed) { a.skeleton = listed.source.path; a.skeleton_match = 'ANIMATIONSTABELLE (BSB Abschnitt 2)'; continue; }
    let cand = skeletons.filter(s => s.directory === a.directory && s.bones.length === a.bone_count);
    if (cand.length !== 1) cand = skeletons.filter(s => path.posix.dirname(s.directory) === path.posix.dirname(a.directory) && s.bones.length === a.bone_count);
    a.skeleton = cand.length === 1 ? cand[0].source.path : null;
    a.skeleton_match = cand.length === 1 ? 'Ordner + Knochenzahl' : cand.length ? 'MEHRDEUTIG' : 'KEIN_SKELETT_MIT_GLEICHER_KNOCHENZAHL';
  }
  const write = async (name, obj) => { const body = Buffer.from(JSON.stringify(obj) + '\n'); await fs.writeFile(path.join(out, name), body); files.push({name, bytes: body.length, sha256: hash(body)}); };
  await write('skeletons.json', {schema_version: 1, skeletons});
  await write('animations.json', {schema_version: 1, animations});
  const checks = {skeletons: skeletons.length, animations: animations.length,
    rotations: animations.reduce((s, a) => s + a.frame_count * a.bone_count, 0),
    rotations_unit: animations.reduce((s, a) => s + a.frames.reduce((t, f) => t + f.rotations.filter(q => Math.abs(Math.hypot(...q) - 1) < 1e-3).length, 0), 0),
    animations_with_skeleton: animations.filter(a => a.skeleton).length,
    animations_in_skeleton_table: animations.filter(a => a.in_skeleton_table).length,
    animations_unused: animations.filter(a => !a.in_skeleton_table && !a.loaded_by_program_string).map(a => a.directory.split('/').pop() + '/' + a.name)};
  const manifest = {schema_version: 1, status: 'ORIGINAL_SKELETONS_ANIMATIONS_LAYOUT_PROVEN_SEMANTICS_PARTIAL', checks, files,
    code_evidence: {
      skeleton_loader: 'FUN_004c53a0: Kopf +0x18 Animationszahl, +0x1C Tabellenversatz, je 32-B-Name FUN_004f64d0 (Cache) -> FUN_004f6610',
      animation_reader: 'FUN_004f6610: Kopf 32 B, Bildzahl i16 +0x10, Flag i16 +0x12, fps +0x14, Knochen +0x18, +0x1C nur gespeichert',
      root_motion: 'FUN_004f68f0: Flag Bit 0 = 0 -> vec_a als Wurzelposition; Bit 0 = 1 -> vec_b x Abspieltempo als Wurzelgeschwindigkeit; Bild modulo Bildzahl (Wiederholung)'},
    unknowns: [
      'BSA-Kopf +0x1C: geladen, aber im Animationscode nie gelesen (== -runde(fps)/30 bei 139/150)',
      'WORKING_CRANE: Skelett und 2 Animationen ungenutzt - der Kran steht in SANDY.WRL als cGeneralStatic (statisch)',
      'animations_unused: in keiner Skeletttabelle, keinem Skript und keinem Programmtext', 'Bindung Knochen -> Mesh (SKN0-Chunk der MD2) nicht exportiert', '.skn-Dateien fehlen im Spiel ganz']};
  await fs.writeFile(path.join(out, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');
  return manifest;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const m = await importAnimations(path.join(project, 'work/extracted'), path.join(project, 'assets/imported_private/animations-v1'));
  console.log(JSON.stringify(m.checks));
}

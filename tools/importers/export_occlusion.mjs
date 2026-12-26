// Gelaende-Sichtbarkeitsdaten ("OCCLUSION DATA") je Gelaende in world-terrains-v1/<id>/.
// Lader REA: FUN_004d2cb0 (Aufbau) + FUN_004d5f30 (Datei):
//   u32 Version (== 3), u32 Breite, u32 Hoehe (32 x 32 Zellen),
//   Sichtbarkeitsblock: (Breite*Hoehe + 1) Betrachtungspunkte, je Punkt fuer jede
//     Quadtree-Stufe l = 0..log2(32) ((B>>l)*(H>>l)+3)>>2 Bytes, 2 Bit je Zelle
//     (Groessen 256, 64, 16, 4, 1, 1 = 342 B),
//   danach je Stufe (B>>l)*(H>>l) Saetze zu 32 B "Occlusion grid info".
//   12 + 1025*342 + 32*(1024+256+64+16+4+1) == 394.242 B = Dateigroesse (9/9).
// Grid-Info aus Daten: f32 Mittelpunkt xyz, f32 Radius (halbe Diagonale),
//   f32 Halbmasse xyz, f32 Fuellung. 2-Bit-Werte 0..3: Bedeutung nicht belegt.
import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';

const hash = b => crypto.createHash('sha256').update(b).digest('hex');

export function parseOcclusion(b) {
  const version = b.readUInt32LE(0), w = b.readUInt32LE(4), h = b.readUInt32LE(8);
  if (version !== 3) throw Error('OCCLUSION_VERSION ' + version);
  const levels = Math.log2(Math.min(w, h)) + 1;
  if (!Number.isInteger(levels)) throw Error('OCCLUSION_GRID');
  const perLevel = Array.from({length: levels}, (_, l) => (((w >> l) * (h >> l)) + 3) >> 2);
  const perPoint = perLevel.reduce((a, b) => a + b, 0), points = w * h + 1;
  const visBytes = perPoint * points;
  let o = 12 + visBytes;
  const grids = [];
  for (let l = 0; l < levels; l++) {
    const n = (w >> l) * (h >> l), cells = [];
    for (let i = 0; i < n; i++, o += 32) cells.push({centre: [b.readFloatLE(o), b.readFloatLE(o + 4), b.readFloatLE(o + 8)], radius: b.readFloatLE(o + 12),
      half_size: [b.readFloatLE(o + 16), b.readFloatLE(o + 20), b.readFloatLE(o + 24)], pad: b.readUInt32LE(o + 28)});
    grids.push({level: l, width: w >> l, height: h >> l, cells});
  }
  if (o !== b.length) throw Error('OCCLUSION_SIZE ' + (b.length - o));
  return {version, width: w, height: h, levels, viewpoints: points, bytes_per_viewpoint: perPoint, level_bytes: perLevel,
    visibility: b.subarray(12, 12 + visBytes), grids};
}
// 2-Bit-Code einer Zelle (Stufe l, Spalte x, Zeile y) fuer Betrachtungspunkt p.
export function visibilityCode(occ, p, l, x, y) {
  let at = p * occ.bytes_per_viewpoint; for (let k = 0; k < l; k++) at += occ.level_bytes[k];
  const i = y * (occ.width >> l) + x;
  return (occ.visibility[at + (i >> 2)] >> ((i & 3) * 2)) & 3;
}

export async function exportOcclusion(extractRoot, terrainsBundle) {
  const index = JSON.parse(await fs.readFile(path.join(terrainsBundle, 'index.json'), 'utf8'));
  const out = [];
  for (const t of index.terrains) {
    const dir = path.join(terrainsBundle, t.id), m = JSON.parse(await fs.readFile(path.join(dir, 'manifest.json'), 'utf8'));
    const real = (await fs.readdir(path.join(extractRoot, m.directory))).find(n => n.toUpperCase() === 'OCCLUSION DATA');
    if (!real) { out.push({id: t.id, occlusion: null}); continue; }
    const raw = await fs.readFile(path.join(extractRoot, m.directory, real));
    const occ = parseOcclusion(raw);
    const codes = [0, 0, 0, 0]; for (const byte of occ.visibility) for (let s = 0; s < 8; s += 2) codes[(byte >> s) & 3]++;
    const body = Buffer.from(JSON.stringify({schema_version: 1, version: occ.version, width: occ.width, height: occ.height, levels: occ.levels,
      viewpoints: occ.viewpoints, bytes_per_viewpoint: occ.bytes_per_viewpoint, level_bytes: occ.level_bytes, code_histogram: codes,
      visibility_file: 'occlusion-visibility.bin', visibility_layout: 'je Betrachtungspunkt p: Stufen 0..n hintereinander, 2 Bit je Zelle, Zelle i = y*breite+x, Bits (i&3)*2',
      grids: occ.grids, source: {path: m.directory + '/' + real, bytes: raw.length, sha256: hash(raw)},
      // Belegt im Erzeuger (Editorpfad): FUN_004d4a50 -> FUN_004d4f40 -> FUN_004d5310.
      codes: {
        0: 'sichtbar: eine Sichtlinie zwischen den oberen Eckpunkten von Betrachter- und Zielzelle ist frei und von keinem Objekt verdeckt (FUN_004d5310 -> 0; eigene Zelle immer 0)',
        1: 'Grenzfall: nur mit enger Toleranz (0,001) frei, oder frei aber durch Objekte verdeckt (FUN_004d5310 -> 1)',
        2: 'sicher verdeckt: alle Sichtlinien vom Gelaende blockiert (FUN_004d5310 -> 2)',
        3: 'nur auf groeberen Stufen: die vier Kinder tragen verschiedene Codes (FUN_004d4a50), sonst traegt der Elternknoten den gemeinsamen Code'},
      extra_viewpoint: 'Punkt w*h (=1024) sieht jede Zelle mit Code 0 - Rueckfall "alles zeichnen" (DATEN)',
      unknowns: []}) + '\n');
    await fs.writeFile(path.join(dir, 'occlusion.json'), body);
    await fs.writeFile(path.join(dir, 'occlusion-visibility.bin'), occ.visibility);
    for (const [n, b] of [['occlusion.json', body], ['occlusion-visibility.bin', occ.visibility]]) {
      m.files = m.files.filter(f => f.name !== n); m.files.push({name: n, bytes: b.length, sha256: hash(b)});
    }
    m.occlusion = {file: 'occlusion.json', evidence: 'FUN_004d2cb0 + FUN_004d5f30', source_sha256: hash(raw)};
    await fs.writeFile(path.join(dir, 'manifest.json'), JSON.stringify(m, null, 2) + '\n');
    out.push({id: t.id, bytes: raw.length, codes});
  }
  return out;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  console.log(JSON.stringify(await exportOcclusion(path.join(project, 'work/extracted'), path.join(project, 'assets/imported_private/world-terrains-v1'))));
}

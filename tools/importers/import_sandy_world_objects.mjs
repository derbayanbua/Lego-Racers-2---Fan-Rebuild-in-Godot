// Weltobjekte aus GAME DATA/SAVED WORLDS/SANDY.WRL: Startplaetze, KI-Fahrlinien,
// Objektplatzierungen mit Modellverknuepfung und benannte Skriptpositionen.
//
// Rahmen: inspect_world.mjs (RC2W v11, OBMG-Saetze). Gemeinsame Objektbasis:
//   +4 Name (24 B), +28 Elternname (24 B), +52 Position (3 f32), +64 Quaternion
//   (4 f32), Matrix ueber quaternionToOriginalMatrix (Port FUN_004a4d30).
// Basis nur fuer Klassen verwendet, deren Quaternion im ganzen Bestand Einheitslaenge
// hat. Belege und Grenzen in own notes.
//
// Keine Achsen-/Einheitenaussage gegenueber Godot. Rohkoordinaten im selben
// Quellsystem wie Checkpoints und Inselgelaende.
import fs from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {inspectWorld} from './inspect_world.mjs';
import {quaternionToOriginalMatrix} from './inspect_object_bases.mjs';
import {readContained} from './import_sandy_material_references.mjs';
import {sha256, verifySource} from './snapshot_terrain_record.mjs';
import {makeSampler} from './import_sandy_island_terrain.mjs';
import {discoverSourceModels} from './decode_source_model.mjs';

const WRL = {path: 'GAME DATA/SAVED WORLDS/SANDY.WRL', bytes: 496908, sha256: '5e70965dbdb61ea968949b5693a73643c934b20e6ee8e98c5f17f7e968102420'};
// Klassen mit belegter Basis (Quaternion = 1 bei allen Saetzen der Klasse).
export const BASE_CLASSES = ['cGeneralStatic', 'cGeneralMobile', 'cFoyerStartPos', 'cWeaponPickup', 'cCinematicCamera',
  'cRaceStartPos', 'cCheckPoint', 'cThePits', 'cGoldenBrick', 'cReverbGateway', 'cBonusVortex', 'cSteamPoint'];
// Klassen mit Modellpfad bei +92 (128 B), aufloesbar auf .MD2.
export const MODEL_CLASSES = ['cGeneralStatic', 'cWeaponPickup', 'cThePits', 'cGoldenBrick', 'cBonusVortex', 'cCheckPoint'];
const AI_POINTS = 8, AI_POINT_BYTES = 36, AI_POINT_OFFSET = 0x80;

const sanitize = rel => rel.replace(/\.MD2$/i, '').replace(/[^A-Za-z0-9._/-]+/g, '_');

export function readWorldObjects(data) {
  const world = inspectWorld(data);
  const text = (o, n) => { const b = data.subarray(o, o + n), z = b.indexOf(0); return b.toString('latin1', 0, z < 0 ? n : z); };
  const f = o => data.readFloatLE(o), u = o => data.readUInt32LE(o);
  const records = world.records.map(r => ({...r, name: text(r.payloadOffset + 4, 24), parent: r.payloadLength >= 52 ? text(r.payloadOffset + 28, 24) : ''}));
  const base = r => {
    const p = r.payloadOffset, q = [f(p + 64), f(p + 68), f(p + 72), f(p + 76)], m = quaternionToOriginalMatrix(q);
    return {position: [f(p + 52), f(p + 56), f(p + 60)], quaternion: q, matrix: m,
      forward: [m[2], m[5], m[8]], up: [m[1], m[4], m[7]]};
  };
  return {world, records, base, text, f, u};
}

export function readAiLines(ctx) {
  const {records, f, u} = ctx;
  const bySup = new Map();
  for (const r of records.filter(r => r.className === 'cAISection')) {
    if (!bySup.has(r.parent)) bySup.set(r.parent, []);
    bySup.get(r.parent).push(r);
  }
  const lines = [];
  for (const [supervisor, recs] of bySup) {
    const sections = recs.map((r, i) => {
      const p = r.payloadOffset;
      return {
        index: i + 1, name: r.name, record_offset: r.offset,
        predecessors: [u(p + 0x58), u(p + 0x5c)].filter(v => v !== 0),
        alternate: u(p + 0x78) === 1,
        header_f32_7c: f(p + 0x7c),
        points: Array.from({length: AI_POINTS}, (_, k) => {
          const b = p + AI_POINT_OFFSET + k * AI_POINT_BYTES;
          return {position: [f(b), f(b + 4), f(b + 8)], direction: [f(b + 12), f(b + 16), f(b + 20)], width_a: f(b + 24), width_b: f(b + 28), tag_u32: u(b + 32)};
        })
      };
    });
    // Nachfolger aus den Vorgaengern ableiten; Hauptrunde = vorwaerts ab #1 ueber
    // Nicht-Alternativabschnitte bis zurueck zu #1.
    const successors = new Map(sections.map(s => [s.index, []]));
    for (const s of sections) for (const pv of s.predecessors) if (successors.has(pv)) successors.get(pv).push(s.index);
    // Abschnitt ohne Nachfolger, dessen Endpunkt exakt (<0,01) auf dem Endpunkt eines
    // anderen Abschnitts liegt, erbt dessen Nachfolger (Arctic Strecke 3: 109 endet wie
    // 36/105, in der Datei fehlt 109 nur in der Vorgaengerliste von 37). Aus Geometrie
    // abgeleitet, getrennt ausgewiesen; Rohnachfolger bleiben unveraendert.
    const implied = {};
    for (const s of sections) {
      if (successors.get(s.index).length) continue;
      const e = s.points.at(-1)?.position; if (!e) continue;
      const twin = sections.find(o => o !== s && successors.get(o.index).length && Math.hypot(...o.points.at(-1).position.map((v, k) => v - e[k])) < 0.01);
      if (twin) implied[s.index] = {successors: [...successors.get(twin.index)], same_endpoint_as: twin.index};
    }
    const succ = i => successors.get(i).length ? successors.get(i) : (implied[i]?.successors || []);
    const loop = [];
    let cur = 1, guard = 0, closed = false;
    while (sections.length && guard++ <= sections.length) {
      loop.push(cur);
      const next = succ(cur).map(i => sections[i - 1]).sort((a, b) => a.alternate - b.alternate)[0];
      if (!next || next.index === 1) { closed = Boolean(next); break; }
      cur = next.index;
    }
    const branches = sections.filter(s => s.alternate).map(s => s.index);
    lines.push({supervisor, sections, successors: Object.fromEntries(successors), implied_successors: implied, main_loop: loop, main_loop_closed: closed, alternate_sections: branches});
  }
  return lines;
}

export async function importSandyWorldObjects(extractRoot, output, {terrainBundle = null, terrainBundles = null, gltfBundle = null, wrlSpec = WRL} = {}) {
  const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const privateRoot = path.join(project, 'assets/imported_private'), out = path.resolve(output);
  // Direktes Bundle oder eine Ebene darunter (world-objects-v1/<welt>).
  if (path.dirname(out) !== privateRoot && path.dirname(path.dirname(out)) !== privateRoot) throw Error('Ziel muss unter assets/imported_private liegen');
  // wrlSpec: Standard SANDY.WRL mit festem Hash; fuer weitere Welten nur der Pfad,
  // der Hash wird dann gemessen und im Manifest festgehalten.
  const wrl = await readContained(extractRoot, wrlSpec.path);
  if (wrlSpec.sha256) verifySource(wrl.data, wrlSpec);
  const worldName = path.basename(wrlSpec.path);
  const ctx = readWorldObjects(wrl.data), {records, base, text} = ctx;

  // Mehrere Gelaende (CARCRAZE: eins je Strecke): Abstand zum naechstgelegenen.
  const samplers = [];
  for (const tb of terrainBundles || (terrainBundle ? [terrainBundle] : [])) {
    const meta = JSON.parse(await fs.readFile(path.join(tb, 'terrain-region.json'), 'utf8'));
    samplers.push(makeSampler(await fs.readFile(path.join(tb, 'terrain-heights.u16le')), meta));
  }
  const sample = samplers.length ? samplers[0] : null;
  const clearance = p => {
    let best = null;
    for (const s of samplers) { const h = s(p); if (h !== null && (best === null || Math.abs(p[1] - h) < Math.abs(best))) best = p[1] - h; }
    return best;
  };

  // Modellpfade -> vorhandene MD2 -> glTF im Exportbundle
  const md2 = new Map(discoverSourceModels(extractRoot).map(abs => {
    const rel = path.relative(extractRoot, abs).replace(/\\/g, '/');
    return [rel.toUpperCase(), rel];
  }));
  const resolveModel = ref => {
    const rel = md2.get(ref.replace(/\\/g, '/').toUpperCase());
    if (!rel) return {md2: null, gltf: null};
    const gltf = 'models/' + sanitize(rel) + '.gltf';
    return {md2: rel, gltf};
  };

  const startPositions = records.filter(r => r.className === 'cRaceStartPos').map(r => {
    const m = r.name.match(/^Track (\d+) Pos (\d+)$/), b = base(r);
    return {name: r.name, track: m ? +m[1] : null, slot: m ? +m[2] : null, record_offset: r.offset, ...b, terrain_clearance: clearance(b.position)};
  });

  const aiLines = readAiLines(ctx);
  // Startgitter gegen KI-Richtung: belegt "vorn" = Matrixspalte 2.
  const forwardCheck = [];
  for (const s of startPositions.filter(s => s.track)) {
    const line = aiLines.find(l => l.supervisor === 'AI Supervisor Track ' + s.track);
    if (!line) continue;
    let best = null, bd = Infinity;
    for (const sec of line.sections) for (const pt of sec.points) {
      const d = Math.hypot(pt.position[0] - s.position[0], pt.position[2] - s.position[2]);
      if (d < bd) { bd = d; best = pt; }
    }
    forwardCheck.push(s.forward[0] * best.direction[0] + s.forward[1] * best.direction[1] + s.forward[2] * best.direction[2]);
  }

  const placements = [];
  let gltfMissing = 0;
  for (const r of records.filter(r => MODEL_CLASSES.includes(r.className))) {
    const ref = text(r.payloadOffset + 92, 128), b = base(r), model = resolveModel(ref);
    let gltfExists = null;
    if (gltfBundle && model.gltf) {
      gltfExists = await fs.access(path.join(gltfBundle, model.gltf)).then(() => true, () => false);
      if (!gltfExists) gltfMissing++;
    }
    placements.push({class: r.className, name: r.name, parent: r.parent, record_offset: r.offset, model_reference: ref, model_md2: model.md2,
      model_gltf: model.gltf, model_gltf_exists: gltfExists, ...b, scale: 'NONE_IN_RECORD',
      ...(r.className === 'cGeneralStatic' ? {params_f32_80_84: [ctx.f(r.payloadOffset + 80), ctx.f(r.payloadOffset + 84)], param_u32_88: ctx.u(r.payloadOffset + 88)} : {})});
  }

  const named = cls => records.filter(r => r.className === cls).map(r => ({name: r.name, parent: r.parent, record_offset: r.offset, ...base(r)}));

  // Splines: +0x34 u32, +0x38 Punktzahl n, +0x3c u32, +0x40 f32, ab +0x44 n x 32 B
  // (Position 3 f32, Aufwaertsvektor 3 f32, u32, f32). Belegt: Groesse == 0x44 + n*32
  // bei 48/48, Aufwaertsvektor Einheit bei 231/231. Interpolationsart unbelegt.
  const linkers = records.filter(r => r.className === 'cSplineLinker').map(r => ({
    name: r.name, spline: text(r.payloadOffset + 0x34, 24), object: text(r.payloadOffset + 0x4c, 24),
    speed_f32_64: ctx.f(r.payloadOffset + 0x64), flag_u32_68: ctx.u(r.payloadOffset + 0x68)}));
  const splines = records.filter(r => r.className === 'cSpline').map(r => {
    const p = r.payloadOffset, n = ctx.u(p + 0x38);
    if (r.payloadLength !== 0x44 + n * 32) throw Error('SPLINE_SIZE_MISMATCH ' + r.name);
    const link = linkers.find(l => l.spline === r.name) || null;
    return {name: r.name, record_offset: r.offset, flag_u32_34: ctx.u(p + 0x34), value_u32_3c: ctx.u(p + 0x3c), param_f32_40: ctx.f(p + 0x40),
      points: Array.from({length: n}, (_, k) => {
        const b = p + 0x44 + k * 32;
        return {position: [ctx.f(b), ctx.f(b + 4), ctx.f(b + 8)], up: [ctx.f(b + 12), ctx.f(b + 16), ctx.f(b + 20)], word_u32: ctx.u(b + 24), value_f32: ctx.f(b + 28)};
      }),
      linked_object: link ? link.object : null, linked_speed: link ? link.speed_f32_64 : null};
  });

  // Minifiguren: gemeinsame Basis um 4 B verschoben. +0x34 u32 (Figurart, ungedeutet),
  // Position +0x38, Quaternion +0x44. Belegt: Quaternion Einheit bei 47/47.
  const minifigs = records.filter(r => r.className === 'cMiniFig').map(r => {
    const p = r.payloadOffset, f = ctx.f, q = [f(p + 0x44), f(p + 0x48), f(p + 0x4c), f(p + 0x50)], m = quaternionToOriginalMatrix(q);
    const position = [f(p + 0x38), f(p + 0x3c), f(p + 0x40)];
    return {name: r.name, record_offset: r.offset, kind_u32_34: ctx.u(p + 0x34), position, quaternion: q, matrix: m,
      forward: [m[2], m[5], m[8]], up: [m[1], m[4], m[7]], terrain_clearance: clearance(position)};
  });
  const scriptTriggers = records.filter(r => r.className === 'cScriptTrigger').map(r => ({name: r.name, parent: r.parent, record_offset: r.offset,
    script: text(r.payloadOffset + 92, 128), position_unverified: [ctx.f(r.payloadOffset + 52), ctx.f(r.payloadOffset + 56), ctx.f(r.payloadOffset + 60)]}));
  const unverifiedNamed = cls => records.filter(r => r.className === cls).map(r => ({name: r.name, parent: r.parent, record_offset: r.offset, payload_bytes: r.payloadLength}));

  const classes = Object.fromEntries(Object.entries(ctx.world.classes).sort((a, b) => b[1] - a[1]));
  const objects = {
    schema_version: 1,
    status: wrlSpec === WRL ? 'ORIGINAL_SANDY_WORLD_OBJECTS' : 'ORIGINAL_WORLD_OBJECTS',
    world: worldName,
    source: {...wrl.source, format: 'RC2W', version: ctx.world.version, records: ctx.world.recordCount},
    classes,
    coordinate_system: 'Rohe WRL-Weltkoordinaten, identisch zu sandy-checkpoints-v1 und sandy-island-terrain-v1; keine Achsen-/Einheitenumrechnung',
    orientation: {matrix: 'quaternionToOriginalMatrix (Port FUN_004a4d30), zeilenweise flach', forward: 'Spalte 2 (m[2],m[5],m[8])', up: 'Spalte 1 (m[1],m[4],m[7])'},
    race_manager: {present_in_sandy_wrl: wrlSpec === WRL ? false : null, present_in_wrl: records.some(r => r.name === 'Race Manager'), note: 'Rundenzahl/Teilnehmer stehen nicht im Weltsatz'},
    start_positions: startPositions,
    ai_lines: aiLines,
    placements,
    foyer_positions: named('cFoyerStartPos'),
    cinematic_cameras: named('cCinematicCamera'),
    mobile_objects: named('cGeneralMobile'),
    script_triggers: scriptTriggers,
    splines,
    spline_linkers: linkers,
    minifigs,
    unverified_layout: {ai_quads: unverifiedNamed('cAIQuad'), sounds: unverifiedNamed('Sound')}
  };

  const trackStarts = startPositions.filter(s => s.track);
  const checks = {
    start_positions_tracks_1_4: trackStarts.filter(s => s.track <= 4).length,
    start_positions_tracks: trackStarts.length,
    start_slots_per_track: Object.fromEntries([...new Set(trackStarts.map(s => s.track))].sort((a, b) => a - b).map(t => [t, trackStarts.filter(s => s.track === t).length])),
    start_positions_above_terrain: sample ? trackStarts.filter(s => s.terrain_clearance !== null && s.terrain_clearance > -0.5).length : null,
    start_clearance_range: sample ? [Math.min(...trackStarts.map(s => s.terrain_clearance)), Math.max(...trackStarts.map(s => s.terrain_clearance))] : null,
    start_forward_dot_ai_direction_gt_0_9: forwardCheck.filter(d => d > 0.9).length,
    start_forward_dot_min: Math.min(...forwardCheck),
    start_up_is_world_up: trackStarts.filter(s => s.up[1] > 0.95).length,
    ai_lines: aiLines.map(l => {
      // Anschluss: Ende des Vorgaengers grenzt an den Anfang des Abschnitts.
      const gaps = l.sections.flatMap(s => s.predecessors.map(pv => {
        const a = l.sections[pv - 1]?.points.at(-1)?.position, b = s.points[0].position;
        return a ? Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]) : Infinity;
      }));
      return {supervisor: l.supervisor, sections: l.sections.length, main_loop: l.main_loop.length, closed: l.main_loop_closed,
        alternate: l.alternate_sections.length, predecessor_links: gaps.length, predecessor_gap_max: Math.max(...gaps),
        directions_unit: l.sections.every(s => s.points.every(p => Math.abs(Math.hypot(...p.direction) - 1) < 1e-3))};
    }),
    placements: placements.length,
    placements_with_md2: placements.filter(p => p.model_md2).length,
    placements_gltf_missing: gltfBundle ? gltfMissing : null,
    unit_quaternions_in_base_classes: records.filter(r => BASE_CLASSES.includes(r.className)).filter(r => Math.abs(base(r).quaternion.reduce((a, v) => a + v * v, 0) - 1) < 1e-3).length,
    base_class_records: records.filter(r => BASE_CLASSES.includes(r.className)).length,
    splines: splines.length,
    spline_points: splines.reduce((s, x) => s + x.points.length, 0),
    spline_up_unit: splines.reduce((s, x) => s + x.points.filter(p => Math.abs(Math.hypot(...p.up) - 1) < 1e-3).length, 0),
    spline_linkers: linkers.length,
    spline_linkers_resolved: linkers.filter(l => splines.some(s => s.name === l.spline) && records.some(r => r.name === l.object)).length,
    splines_flag34_equals_linked: splines.every(s => (s.flag_u32_34 === 1) === (s.linked_object !== null)),
    named_script_splines: ['fireman_spline', 'workman2_cha', 'policemanwalk1', 'policemanwalk2', 'policecarspline'].filter(n => splines.some(s => s.name === n)),
    minifigs: minifigs.length,
    minifig_unit_quaternions: minifigs.filter(m => Math.abs(m.quaternion.reduce((a, v) => a + v * v, 0) - 1) < 1e-3).length,
    minifigs_within_3_of_terrain: sample ? minifigs.filter(m => m.terrain_clearance !== null && Math.abs(m.terrain_clearance) < 3).length : null
  };

  const body = Buffer.from(JSON.stringify(objects, null, 1) + '\n');
  const manifest = {schema_version: 1, status: objects.status, source: objects.source, checks,
    files: [{name: 'objects.json', bytes: body.length, sha256: sha256(body)}],
    limitations: [
      'Keine Achsen-/Einheitenparitaet zu Godot; Rohkoordinaten im Quellsystem',
      'Statische Objekte haben im Satz kein Skalierungsfeld (220 B = Basis 92 + Modellpfad 128)',
      'KI-Abschnitte: Breiten width_a/width_b sind zwei Halbbreiten, Seitenzuordnung unbelegt; header_f32_7c und tag_u32 uninterpretiert',
      'cSpline: nur Kontrollpunkte; Interpolationsart, param_f32_40, word_u32/value_f32 je Punkt ungedeutet',
      'cMiniFig: kind_u32_34 ungedeutet; nicht alle Figuren stehen auf dem Gelaende (Gebaeude, Boote)',
      'cAIQuad, Sound: Layout weicht ab, nur Name/Elternname exportiert',
      'cGeneralMobile ohne Modellpfad bei +92 (anderes Layout); Bewegungsdaten nicht gelesen',
      'Race Manager nicht in SANDY.WRL'
    ]};
  await fs.mkdir(out);
  // Rohe SANDY.WRL byteidentisch aufbewahren: Pruefungen, die Floats an
  // Nutzlastversaetzen gegen die Rohquelle vergleichen, brauchen dann nur das Bundle.
  const originalName = 'originals/' + wrl.source.sha256 + '.wrl';
  await fs.mkdir(path.join(out, 'originals'));
  await fs.writeFile(path.join(out, originalName), wrl.data, {flag: 'wx'});
  if (!(await fs.readFile(path.join(out, originalName))).equals(wrl.data)) throw Error('ORIGINAL_COPY_MISMATCH ' + worldName);
  manifest.original = {source: wrlSpec.path, bytes: wrl.data.length, sha256: wrl.source.sha256, file: originalName};
  manifest.files.push({name: originalName, bytes: wrl.data.length, sha256: wrl.source.sha256});
  await fs.writeFile(path.join(out, 'objects.json'), body, {flag: 'wx'});
  await fs.writeFile(path.join(out, 'manifest.json'), JSON.stringify(manifest, null, 1) + '\n', {flag: 'wx'});
  return manifest;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const a = process.argv.slice(2), opts = {};
  for (let i = 0; i < a.length; i += 2) opts[a[i].replace(/^--/, '')] = a[i + 1];
  if (!opts['extract-root'] || !opts.output) throw Error('Usage: --extract-root PATH --output PRIVATE_BUNDLE [--terrain BUNDLE] [--gltf BUNDLE]');
  const m = await importSandyWorldObjects(path.resolve(opts['extract-root']), opts.output, {terrainBundle: opts.terrain || null, gltfBundle: opts.gltf || null});
  console.log(JSON.stringify(m.checks, null, 1));
}

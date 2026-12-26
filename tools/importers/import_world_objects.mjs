// Weltobjekte ALLER Welten: je WRL ein Unterbundle world-objects-v1/<welt>/ mit
// demselben Format wie sandy-world-objects-v1 (gleicher Leser, gleiche Pruefwerte).
// Gelaendeabstaende gegen alle Gelaende der Welt aus world-terrains-v1.
import fs from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {importSandyWorldObjects} from './import_sandy_world_objects.mjs';
import {WORLDS} from './import_world_terrains.mjs';

export async function importWorldObjects(extractRoot, output, {terrains, gltf}) {
  const out = path.resolve(output);
  await fs.mkdir(out);
  const tIndex = JSON.parse(await fs.readFile(path.join(terrains, 'index.json'), 'utf8'));
  const index = {schema_version: 1, status: 'ORIGINAL_WORLD_OBJECTS_ALL_WORLDS', worlds: []};
  for (const w of WORLDS) {
    const ids = [...new Set(tIndex.worlds.find(x => x.world === w).terrain_records.map(r => r.bundle))];
    const m = await importSandyWorldObjects(extractRoot, path.join(out, w.toLowerCase()), {
      wrlSpec: {path: 'GAME DATA/SAVED WORLDS/' + w + '.WRL'},
      terrainBundles: ids.map(id => path.join(terrains, id)), gltfBundle: gltf});
    index.worlds.push({world: w, dir: w.toLowerCase(), terrains: ids, source: m.source, checks: m.checks});
  }
  await fs.writeFile(path.join(out, 'index.json'), JSON.stringify(index, null, 1) + '\n', {flag: 'wx'});
  return index;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const a = process.argv.slice(2), o = {};
  for (let i = 0; i < a.length; i += 2) o[a[i].replace(/^--/, '')] = a[i + 1];
  if (!o['extract-root'] || !o.output || !o.terrains || !o.gltf) throw Error('Usage: --extract-root P --output P --terrains world-terrains-v1 --gltf source-models-gltf-v1');
  const r = await importWorldObjects(path.resolve(o['extract-root']), o.output, {terrains: path.resolve(o.terrains), gltf: path.resolve(o.gltf)});
  for (const w of r.worlds) {
    const c = w.checks;
    console.log(w.world.padEnd(9), 'Startplaetze', c.start_positions_tracks, JSON.stringify(c.start_slots_per_track), 'ueberGelaende', c.start_positions_above_terrain,
      '| Platzierungen', c.placements, 'mitMD2', c.placements_with_md2, 'glTFfehlt', c.placements_gltf_missing,
      '| Quat', c.unit_quaternions_in_base_classes + '/' + c.base_class_records, '| KI', c.ai_lines.map(l => l.supervisor.replace('AI Supervisor ', '') + ':' + l.sections + (l.closed ? '' : '!offen')).join(','),
      '| Splines', c.splines, 'Up', c.spline_up_unit + '/' + c.spline_points, 'Minifig', c.minifigs, 'Quat', c.minifig_unit_quaternions);
  }
}

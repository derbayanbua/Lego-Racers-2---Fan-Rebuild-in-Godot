// Gelaende der GANZEN Sandy-Insel (alle 32x32 physischen TDF-Datensaetze) im
// selben Bundleformat wie sandy-track2-region-v1, plus Abdeckungs- und
// Ausrichtungsnachweis fuer alle vier Rennstrecken.
//
// Herleitung des Formats und der Abbildung: import_sandy_region.mjs und
// analyze_sandy_track2_alignment.mjs (WRL-Gelaendesatz bei 182232: Translation
// +52, Quaternion +64 (muss Einheit sein), Skalierung +224; TDF-Hoehenfaktor +16).
// Gelaende = [(spalte-256)*sx, u16*sy, (zeile-256)*sz] + translation.
// Checkpoints stehen roh im Weltraum der WRL und werden NICHT umgerechnet.
//
// Keine Achsen-/Einheitenaussage; Dreieckstopologie bleibt die vorlaeufige
// regelmaessige Triangulierung (Originaldiagonale unbelegt).
import fs from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {importSandyRegion} from './import_sandy_region.mjs';
import {sha256, verifySource} from './snapshot_terrain_record.mjs';
import {interpolateHeightCell} from './analyze_sandy_track2_alignment.mjs';

export const ISLAND_SELECTION = {startRecordRow: 0, startRecordColumn: 0, recordWidth: 32, recordHeight: 32};
const CATALOG = {path: 'assets/imported_private/sandy-checkpoints-v1/checkpoints.json', bytes: 206966, sha256: '2686c268b8acd8ccd54ad019a4d25832e6ea453061d9715ee1cc0a5fcd435d41'};

// Hoehe an einer Weltposition, gleiche Zellinterpolation wie die Track-2-Messung.
export function makeSampler(heights, metadata) {
  const {scale, translation} = metadata.source_transform;
  const [ox, oz] = metadata.origin, width = metadata.width, depth = metadata.depth;
  const at = (col, row) => heights.readUInt16LE(((row - oz) * width + (col - ox)) * 2) * scale[1] + translation[1];
  return p => {
    const x = (p[0] - translation[0]) / scale[0] + 256, z = (p[2] - translation[2]) / scale[2] + 256;
    const col = Math.floor(x), row = Math.floor(z);
    if (col < ox || row < oz || col + 1 >= ox + width || row + 1 >= oz + depth) return null;
    return interpolateHeightCell([at(col, row), at(col + 1, row), at(col, row + 1), at(col + 1, row + 1)], x - col, z - row);
  };
}

export function measureTrack(group, sample) {
  const centres = [], lower = [], upper = [], positions = [];
  let outside = 0;
  for (const node of group.nodes) {
    const g = node.crossing_geometry;
    const h = sample(g.plane_point), hp = sample(node.source_position);
    const corners = g.vertices.map(v => { const s = sample(v); return s === null ? null : v[1] - s; });
    if (h === null || hp === null || corners.some(c => c === null)) { outside++; continue; }
    centres.push(g.plane_point[1] - h);
    positions.push(node.source_position[1] - hp);
    lower.push(corners[0], corners[3]);
    upper.push(corners[1], corners[2]);
  }
  const range = a => a.length ? [Math.min(...a), Math.max(...a)] : null;
  return {
    supervisor_name: group.supervisor_name,
    supervisor_record_offset: group.supervisor_record_offset,
    nodes: group.nodes.length,
    nodes_outside_terrain: outside,
    plane_centres_above_terrain: centres.filter(v => v > 0).length,
    plane_centre_clearance_range: range(centres),
    source_position_clearance_range: range(positions),
    lower_corners_below_terrain: lower.filter(v => v <= 0).length,
    upper_corners_above_terrain: upper.filter(v => v > 0).length,
    corner_count: lower.length + upper.length
  };
}

export async function importSandyIslandTerrain(extractRoot, output, {track2Bundle = null} = {}) {
  const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const catalogBytes = await fs.readFile(path.join(project, CATALOG.path));
  verifySource(catalogBytes, CATALOG);
  const catalog = JSON.parse(catalogBytes);

  const result = await importSandyRegion(extractRoot, output, ISLAND_SELECTION);
  const out = path.resolve(output);
  const heights = await fs.readFile(path.join(out, 'terrain-heights.u16le'));
  const sample = makeSampler(heights, result.metadata);

  const tracks = catalog.groups
    .slice().sort((a, b) => a.supervisor_name.localeCompare(b.supervisor_name))
    .map(g => measureTrack(g, sample));

  // Regression gegen das bestehende Track-2-Bundle: Ueberlappung muss bitgleich sein.
  let track2Overlap = null;
  if (track2Bundle) {
    const t2 = JSON.parse(await fs.readFile(path.join(track2Bundle, 'terrain-region.json'), 'utf8'));
    const t2h = await fs.readFile(path.join(track2Bundle, 'terrain-heights.u16le'));
    let compared = 0, different = 0;
    for (let z = 0; z < t2.depth; z++) for (let x = 0; x < t2.width; x++) {
      const gx = t2.origin[0] + x, gz = t2.origin[1] + z;
      const a = t2h.readUInt16LE((z * t2.width + x) * 2);
      const b = heights.readUInt16LE(((gz - result.metadata.origin[1]) * result.metadata.width + (gx - result.metadata.origin[0])) * 2);
      compared++; if (a !== b) different++;
    }
    const sameTransform = JSON.stringify(t2.source_transform.scale) === JSON.stringify(result.metadata.source_transform.scale) &&
      JSON.stringify(t2.source_transform.translation) === JSON.stringify(result.metadata.source_transform.translation);
    track2Overlap = {compared_samples: compared, different_samples: different, same_scale_and_translation: sameTransform};
  }

  const coverage = {
    status: 'ISLAND_TERRAIN_ALL_FOUR_TRACKS_MEASURED',
    selection: ISLAND_SELECTION,
    checkpoint_catalog: {path: CATALOG.path, bytes: catalogBytes.length, sha256: sha256(catalogBytes)},
    tracks,
    all_nodes_inside_terrain: tracks.every(t => t.nodes_outside_terrain === 0),
    track2_region_overlap: track2Overlap,
    profile: 'PREVIEW_IDENTITY_SOURCE_AXES_PHYSICAL_UNITS_UNRESOLVED',
    checkpoint_coordinates_retransformed: false,
    terrain_bounds_include_world_translation: true,
    topology: 'provisional regular-grid triangulation',
    original_topology_verified: false,
    original_material_verified: false,
    interpretation: 'Gemessen wie bei Track 2: Torzentren ueber dem Gelaende, untere Torecken an oder unter der Oberflaeche. Das belegt eine gemeinsame Hoehen- und Lagebasis von Gelaende und Checkpoints, keine Achsen- oder Einheitenparitaet.'
  };
  const body = Buffer.from(JSON.stringify(coverage, null, 2) + '\n'), name = 'island-coverage.json';
  await fs.writeFile(path.join(out, name), body, {flag: 'wx'});
  result.manifest.files.push({name, bytes: body.length, sha256: sha256(body)});
  result.manifest.status = 'ORIGINAL_STORED_HEIGHTS_PROVISIONAL_ISLAND_MESH';
  result.manifest.complete_world = true;   // vollstaendiges TDF-Raster; Objekte/Wasser liegen anderswo
  result.manifest.island_coverage = coverage;
  await fs.writeFile(path.join(out, 'manifest.island.tmp'), JSON.stringify(result.manifest, null, 2) + '\n', {flag: 'wx'});
  await fs.rm(path.join(out, 'manifest.json'));
  await fs.rename(path.join(out, 'manifest.island.tmp'), path.join(out, 'manifest.json'));
  return {...result, coverage};
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const a = process.argv.slice(2), opts = {};
  for (let i = 0; i < a.length; i += 2) opts[a[i].replace(/^--/, '')] = a[i + 1];
  if (!opts['extract-root'] || !opts.output) throw Error('Usage: --extract-root PATH --output PRIVATE_BUNDLE [--track2-bundle PATH]');
  const r = await importSandyIslandTerrain(opts['extract-root'], opts.output, {track2Bundle: opts['track2-bundle'] || null});
  console.log(JSON.stringify({points: r.metadata.unique_points, ...r.metadata.mesh_summary, aabb: r.metadata.preview_aabb,
    all_nodes_inside: r.coverage.all_nodes_inside_terrain, track2_overlap: r.coverage.track2_region_overlap, tracks: r.coverage.tracks}, null, 1));
}

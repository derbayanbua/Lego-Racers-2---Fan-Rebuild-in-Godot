// Kleines Frontend-Manifest aus original-textures-upscaled-v1: nur Eintraege unter
// GAME DATA/FRONTEND, gleiches Schema (Drop-in fuer Leser des grossen Manifests),
// aber ohne Bildkopie - jede png.file zeigt per "../original-textures-upscaled-v1/..."
// auf die Datei im 4x-Bundle. Bundlewurzel + file ergibt damit denselben Pfad.
// Grund: ui/original_menu_assets.gd las sonst das 13-MB-Gesamtmanifest.
import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';

const hash = b => crypto.createHash('sha256').update(b).digest('hex');
export const SOURCE_BUNDLE = 'original-textures-upscaled-v1';
export const PREFIX = /^GAME DATA\/FRONTEND\//i;

export function frontendSubset(manifest) {
  const entries = manifest.entries.filter(e => PREFIX.test(e.source.path)).map(e => ({...e,
    levels: (e.levels || []).map(l => l.png ? {...l, png: {...l.png, file: '../' + SOURCE_BUNDLE + '/' + l.png.file}} : l)}));
  const head = Object.fromEntries(Object.entries(manifest).filter(([k]) => k !== 'entries' && k !== 'counts'));
  return {...head, status: manifest.status, subset_of: SOURCE_BUNDLE, subset_filter: 'source.path beginnt mit GAME DATA/FRONTEND/',
    counts: {entries: entries.length, png_files: new Set(entries.flatMap(e => e.levels.filter(l => l.png).map(l => l.png.file))).size}, entries};
}

export async function buildFrontendSubset(privateRoot, out) {
  const src = path.join(privateRoot, SOURCE_BUNDLE, 'manifest.json');
  const raw = await fs.readFile(src);
  const subset = frontendSubset(JSON.parse(raw));
  subset.source_manifest_sha256 = hash(raw);
  await fs.mkdir(out, {recursive: true});
  await fs.writeFile(path.join(out, 'manifest.json'), JSON.stringify(subset) + '\n');
  return subset.counts;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const priv = path.join(project, 'assets/imported_private');
  console.log(JSON.stringify(await buildFrontendSubset(priv, path.join(priv, 'frontend-textures-v1'))));
}

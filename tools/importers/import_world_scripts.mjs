// Verpackt die in sandy-scripts-v1 fehlenden Original-Skriptbaeume byteidentisch als privates Bundle.
// Layout: scripts/<BAUM>/<NAME.TXT> mit Unterordnern wie im Original, lose Dateien unter scripts/.
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {SCRIPT_TREES} from './import_sandy_scripts.mjs';
import {sha256} from './snapshot_terrain_record.mjs';

const PROJECT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');

export function importWorldScripts(extractRoot, output) {
  const out = path.resolve(output);
  if (path.dirname(out) !== path.join(PROJECT, 'assets/imported_private')) throw Error('Ziel muss ein direktes Bundle unter assets/imported_private sein');
  const base = path.join(extractRoot, 'GAME DATA', 'SCRIPTS');
  const sources = fs.readdirSync(base, {recursive: true, withFileTypes: true}).filter(e => e.isFile())
    .map(e => path.relative(base, path.join(e.parentPath, e.name)).split(path.sep))
    .filter(p => !SCRIPT_TREES.includes(p[0])).sort((a, b) => a.join('/') < b.join('/') ? -1 : 1);
  fs.mkdirSync(out);
  const files = sources.map(parts => {
    const data = fs.readFileSync(path.join(base, ...parts));
    const name = ['scripts', ...parts].join('/'), dest = path.join(out, name);
    fs.mkdirSync(path.dirname(dest), {recursive: true});
    fs.writeFileSync(dest, data, {flag: 'wx'});
    if (!fs.readFileSync(dest).equals(data)) throw Error('SCRIPT_COPY_MISMATCH ' + name);
    return {name, source: ['GAME DATA/SCRIPTS', ...parts].join('/'), tree: parts.length > 1 ? parts[0] : null, bytes: data.length, sha256: sha256(data)};
  });
  const trees = [...new Set(files.map(f => f.tree))].map(tree => ({tree, files: files.filter(f => f.tree === tree).length}));
  const manifest = {
    schema_version: 1, status: 'ORIGINAL_WORLD_SCRIPTS_VERBATIM', trees, parsed: false, byte_identity_checked_at_export: true,
    trees_in_sandy_scripts_v1: SCRIPT_TREES, files,
    limitations: ['Byteidentische Kopie, nicht geparst und nicht normalisiert', 'Privates Originalmaterial: nicht committen/veroeffentlichen']
  };
  fs.writeFileSync(path.join(out, 'manifest.json'), JSON.stringify(manifest, null, 1) + '\n', {flag: 'wx'});
  return manifest;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [extractRoot, output] = process.argv.slice(2);
  if (!output) throw Error('Usage: import_world_scripts.mjs EXTRACT_ROOT PRIVATE_BUNDLE');
  console.log(JSON.stringify(importWorldScripts(path.resolve(extractRoot), output).trees));
}

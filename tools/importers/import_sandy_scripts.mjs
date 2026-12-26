// Verpackt die Original-Skripte der Insel byteidentisch als privates Bundle.
// Nicht geparst - der Interpreter liest den Originalwortlaut zur Laufzeit.
//
// Layout :
//   scripts/<NAME.TXT>                 direkte Dateien aus SCRIPTS/SANDY ISLAND und
//                                      SCRIPTS/ADVENTURERS (flach; keine Namenskollision)
//   scripts/jump point/<ORDNER>/<NAME> Unterordner JUMP POINT, getrennt gehalten
import fs from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {sha256} from './snapshot_terrain_record.mjs';

export const SCRIPT_TREES = ['SANDY ISLAND', 'ADVENTURERS'];

export async function collectScripts(extractRoot) {
  const base = path.join(extractRoot, 'GAME DATA', 'SCRIPTS');
  const items = [];
  for (const tree of SCRIPT_TREES) {
    const walk = async (dir, sub) => {
      for (const e of (await fs.readdir(dir, {withFileTypes: true})).sort((a, b) => a.name < b.name ? -1 : 1)) {
        const abs = path.join(dir, e.name);
        if (e.isDirectory()) await walk(abs, [...sub, e.name]);
        else if (e.isFile()) {
          const source = ['GAME DATA', 'SCRIPTS', tree, ...sub, e.name].join('/');
          const target = sub.length === 0 ? 'scripts/' + e.name : 'scripts/jump point/' + tree + '/' + [...sub.filter(s => s.toUpperCase() !== 'JUMP POINT'), e.name].join('/');
          items.push({tree, source, target, abs, nested: sub.length > 0});
        }
      }
    };
    await walk(path.join(base, tree), []);
  }
  const targets = new Set();
  for (const i of items) {
    const key = i.target.toUpperCase();
    if (targets.has(key)) throw Error('SCRIPT_NAME_COLLISION ' + i.target);
    targets.add(key);
  }
  return items;
}

export async function importSandyScripts(extractRoot, output) {
  const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const out = path.resolve(output);
  if (path.dirname(out) !== path.join(project, 'assets/imported_private')) throw Error('Ziel muss ein direktes Bundle unter assets/imported_private sein');
  const items = await collectScripts(extractRoot);
  await fs.mkdir(out);
  const files = [];
  for (const i of items) {
    const data = await fs.readFile(i.abs);
    const dest = path.join(out, ...i.target.split('/'));
    await fs.mkdir(path.dirname(dest), {recursive: true});
    await fs.writeFile(dest, data, {flag: 'wx'});
    const back = await fs.readFile(dest);
    if (!back.equals(data)) throw Error('SCRIPT_COPY_MISMATCH ' + i.target);
    files.push({name: i.target, source: i.source, tree: i.tree, nested: i.nested, bytes: data.length, sha256: sha256(data)});
  }
  const manifest = {
    schema_version: 1,
    status: 'ORIGINAL_SANDY_SCRIPTS_VERBATIM',
    trees: SCRIPT_TREES.map(t => ({tree: t, direct: files.filter(f => f.tree === t && !f.nested).length, jump_point: files.filter(f => f.tree === t && f.nested).length})),
    layout: 'scripts/<NAME.TXT> fuer direkte Dateien; scripts/jump point/<Baum>/<NAME.TXT> fuer JUMP POINT',
    parsed: false,
    // Der Importer liest jede Kopie zurueck und bricht bei der kleinsten Abweichung ab.
    byte_identity_checked_at_export: true,
    files,
    limitations: ['Byteidentische Kopie, nicht geparst und nicht normalisiert (Zeilenenden, Kodierung wie im Original)', 'Privates Originalmaterial: nicht committen/veroeffentlichen']
  };
  await fs.writeFile(path.join(out, 'manifest.json'), JSON.stringify(manifest, null, 1) + '\n', {flag: 'wx'});
  return manifest;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const a = process.argv.slice(2), opts = {};
  for (let i = 0; i < a.length; i += 2) opts[a[i].replace(/^--/, '')] = a[i + 1];
  if (!opts['extract-root'] || !opts.output) throw Error('Usage: --extract-root PATH --output PRIVATE_BUNDLE');
  const m = await importSandyScripts(path.resolve(opts['extract-root']), opts.output);
  console.log(JSON.stringify({trees: m.trees, files: m.files.length, bytes: m.files.reduce((s, f) => s + f.bytes, 0)}, null, 1));
}

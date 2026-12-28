// Console menu: turns your own LEGO Racers 2 installation into the data this
// project needs. Nothing is uploaded; the original folder is only read.
//   node tools/extract/extract.mjs                      menu
//   node tools/extract/extract.mjs --export "C:/path"   without questions
//   node tools/extract/extract.mjs --check
//   node tools/extract/extract.mjs --report             writes Fehlerbericht.txt, sends nothing
import fs from 'node:fs';
import path from 'node:path';
import readline from 'node:readline';
import os from 'node:os';
import {spawn, spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {extractArchive} from '../importers/decode_archive.mjs';
import {importMusic} from '../importers/import_music.mjs';

const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const data = path.join(project, 'assets/imported_private');
const raw = path.join(project, 'work/extracted');
const portable = path.join(project, 'tools/portable');
const stateFile = path.join(data, 'extract-state.json');
const logFile = path.join(project, 'work/extract.log');
const EXE = 'LEGO Racers 2.exe';
const GODOT = {
  exe: path.join(portable, 'godot/Godot_v4.7.2-stable_win64.exe'),
  url: 'https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_win64.exe.zip',
  sha256: '731980f9608d61333e5baf54a2ef17210acc7a538446c0cb9969f002aca1e953',
};

const TEXT = {
  de: {
    title: 'LEGO Racers 2 - Fan-Rebuild: Daten aus dem eigenen Originalspiel holen',
    source: 'Originalspiel', none: '(noch nicht gewählt)', state: 'Spieldaten', ready: 'vollständig', open: n => `${n} Schritte fehlen`,
    menu: ['Alles exportieren', 'Ordner des Originalspiels wählen', 'Spiel starten', 'Spieldaten prüfen', 'Zwischendateien löschen (spart Platz)', 'English', 'Spiel abgesichert starten (bei Abstürzen: einfachere Grafik über OpenGL)', 'Fehlerbericht erstellen (nach einem Absturz)', 'Beenden'],
    ask: 'Auswahl: ', path: 'Ordner, in dem "LEGO Racers 2.exe" und GAMEDATA.GTC liegen: ',
    bad: m => `Das ist kein vollständiger Originalordner, es fehlt: ${m}`, space: g => `Zu wenig Platz: 6 GB werden gebraucht, frei sind ${g} GB.`,
    done: 'Fertig. Alle Daten sind da, das Spiel kann starten.', fail: s => `Abgebrochen bei "${s}". Einzelheiten: work/extract.log. Ein neuer Start macht dort weiter.`,
    missing: 'Es fehlen noch:', load: 'Lade', hash: 'Prüfsumme stimmt nicht, Datei verworfen', first: 'Bitte zuerst die Daten exportieren.',
    prepare: 'Godot bereitet das Projekt vor (nur beim ersten Mal) ...', cleaned: 'Zwischendateien gelöscht.', report: f => `Geschrieben: ${f}\nEs wurde nichts verschickt. Bitte kurz ansehen und an die Fehlermeldung auf GitHub anhängen.`, busy: 'läuft',
  },
  en: {
    title: 'LEGO Racers 2 - fan rebuild: get the data from your own copy of the game',
    source: 'Original game', none: '(not chosen yet)', state: 'Game data', ready: 'complete', open: n => `${n} steps missing`,
    menu: ['Export everything', 'Choose the folder of the original game', 'Start the game', 'Check the game data', 'Delete temporary files (saves space)', 'Deutsch', 'Start the game in safe mode (if it crashes: simpler graphics with OpenGL)', 'Write a problem report (after a crash)', 'Quit'],
    ask: 'Choice: ', path: 'Folder that holds "LEGO Racers 2.exe" and GAMEDATA.GTC: ',
    bad: m => `This is not a complete original folder, missing: ${m}`, space: g => `Not enough space: 6 GB are needed, ${g} GB are free.`,
    done: 'Done. All data is there, the game can start.', fail: s => `Stopped at "${s}". Details: work/extract.log. Starting again continues there.`,
    missing: 'Still missing:', load: 'Downloading', hash: 'Checksum differs, file discarded', first: 'Please export the data first.',
    prepare: 'Godot prepares the project (only the first time) ...', cleaned: 'Temporary files deleted.', report: f => `Written: ${f}\nNothing was sent. Please have a look and attach it to your issue on GitHub.`, busy: 'running',
  },
};
let t = TEXT[Intl.DateTimeFormat().resolvedOptions().locale.startsWith('de') ? 'de' : 'en'];

const inData = name => path.join(data, name);
const tool = (name, ...args) => ({tool: name, args});
// id, folder it creates, what it needs, how it runs
const STEPS = [
  {id: 'archive', out: raw, needs: [], run: source => extractArchive({source, destination: raw})},
  {id: 'program', out: path.join(project, 'work/binary'), needs: [], run: copyProgram},
  {id: 'music', out: inData('music-v1'), needs: [], run: source => importMusic(path.join(source, 'game data/music'), inData('music-v1'))},
  {id: 'textures', out: inData('original-textures-v1'), needs: ['archive'], run: tool('migrate_original_textures', '--extract-root', raw, '--output', inData('original-textures-v1'))},
  {id: 'textures-4x', out: inData('original-textures-upscaled-v1'), needs: ['textures'], run: tool('upscale_original_textures', '--source', inData('original-textures-v1'), '--output', inData('original-textures-upscaled-v1'))},
  {id: 'menu-textures', out: inData('frontend-textures-v1'), needs: ['textures-4x'], run: tool('build_frontend_texture_subset')},
  {id: 'models', out: inData('source-models-gltf-v1'), needs: ['textures-4x'], run: tool('export_source_models_gltf', '--extract', raw, '--output', inData('source-models-gltf-v1'), '--textures', inData('original-textures-upscaled-v1'), '--alpha-source', inData('original-textures-v1'))},
  {id: 'animations', out: inData('animations-v1'), needs: ['archive'], run: tool('import_animations')},
  {id: 'figures', out: inData('skinned-models-v1'), needs: ['models', 'animations'], run: tool('export_skinned_gltf')},
  {id: 'sounds', out: inData('sounds-v1'), needs: ['archive'], run: tool('convert_aiff', '--source', path.join(raw, 'GAME DATA/SOUNDS'), '--output', inData('sounds-v1'))},
  {id: 'texts', out: inData('lego-strings-v1'), needs: ['archive'], run: tool('decode_lego_strings', '--extract-root', raw, '--output', inData('lego-strings-v1'))},
  {id: 'scripts', out: inData('sandy-scripts-v1'), needs: ['archive'], run: tool('import_sandy_scripts', '--extract-root', raw, '--output', inData('sandy-scripts-v1'))},
  {id: 'world-scripts', out: inData('world-scripts-v1'), needs: ['archive'], run: tool('import_world_scripts', raw, inData('world-scripts-v1'))},
  {id: 'gravity', out: inData('sandy-world-gravity-v1'), needs: ['archive', 'program'], run: tool('import_sandy_world_gravity')},
  {id: 'neighborhood', out: inData('sandy-neighborhood-v1'), needs: ['archive'], run: tool('import_sandy_neighborhood', '--extract-root', raw, '--output', inData('sandy-neighborhood-v1'))},
  {id: 'checkpoints', out: inData('sandy-checkpoints-v1'), needs: ['neighborhood'], run: tool('import_sandy_checkpoints', '--extract-root', raw, '--output', inData('sandy-checkpoints-v1'))},
  {id: 'island', out: inData('sandy-island-terrain-v1'), needs: ['checkpoints'], run: tool('import_sandy_island_terrain', '--extract-root', raw, '--output', inData('sandy-island-terrain-v1'))},
  {id: 'island-materials', out: inData('sandy-island-materials-v1'), needs: ['textures-4x'], run: tool('import_sandy_island_materials')},
  {id: 'island-objects', out: inData('sandy-world-objects-v1'), needs: ['island', 'models'], run: tool('import_sandy_world_objects', '--extract-root', raw, '--output', inData('sandy-world-objects-v1'), '--terrain', inData('sandy-island-terrain-v1'), '--gltf', inData('source-models-gltf-v1'))},
  {id: 'worlds', out: inData('world-terrains-v1'), needs: ['textures-4x'], run: tool('import_world_terrains', '--extract-root', raw, '--output', inData('world-terrains-v1'))},
  {id: 'visibility', needs: ['worlds'], run: tool('export_occlusion')},
  {id: 'world-objects', out: inData('world-objects-v1'), needs: ['worlds', 'models'], run: tool('import_world_objects', '--extract-root', raw, '--output', inData('world-objects-v1'), '--terrains', inData('world-terrains-v1'), '--gltf', inData('source-models-gltf-v1'))},
  {id: 'world-records', needs: ['world-objects', 'figures', 'sounds'], run: tool('export_world_records')},
  {id: 'cars', out: inData('cars-v1'), needs: ['models'], run: tool('import_cars')},
  {id: 'island-cars', out: inData('sandy-cars-v1'), needs: ['models'], run: tool('import_sandy_cars')},
];
const TEMPORARY = ['archive', 'program', 'neighborhood', 'animations'];

const readState = () => { try { return JSON.parse(fs.readFileSync(stateFile, 'utf8')); } catch { return {source: '', steps: {}}; } };
const writeState = s => { fs.mkdirSync(data, {recursive: true}); fs.writeFileSync(stateFile, JSON.stringify(s, null, 1) + '\n'); };
const log = line => { fs.mkdirSync(path.dirname(logFile), {recursive: true}); fs.appendFileSync(logFile, line + '\n'); };
// A folder this tool did not start is somebody's own work: it counts as done and is never deleted.
const isDone = (s, state) => state.steps[s.id] === 'done' || (s.out ? !state.steps[s.id] && fs.existsSync(s.out) : false);
const openSteps = state => STEPS.filter(s => !isDone(s, state) && !(state.cleaned && TEMPORARY.includes(s.id)));

function copyProgram(source) {
  fs.mkdirSync(path.join(project, 'work/binary'), {recursive: true});
  fs.copyFileSync(path.join(source, EXE), path.join(project, 'work/binary', EXE));
}

function missingIn(folder) {
  return ['GAMEDATA.GTC', 'FILELIST.INF', 'COMPRESS.INF', EXE, 'game data/music'].filter(n => !folder || !fs.existsSync(path.join(folder, n)));
}

function guess() {
  const places = [];
  for (const drive of 'CDEFGH') for (const dir of ['Program Files (x86)/LEGO Media/LEGO Racers 2', 'Program Files (x86)/LEGO Racers 2', 'Program Files/LEGO Racers 2', 'Games/LEGO Racers 2', 'LEGO Racers 2', '']) places.push(`${drive}:/${dir}`);
  return places.find(p => missingIn(p).length === 0) || '';
}

function start(step, source) {
  if (typeof step.run === 'function') return Promise.resolve().then(() => step.run(source));
  return new Promise((resolve, reject) => {
    const child = spawn(process.execPath, [path.join(project, 'tools/importers', step.run.tool + '.mjs'), ...step.run.args], {cwd: project});
    let tail = '';
    for (const pipe of [child.stdout, child.stderr]) pipe.on('data', b => { tail = (tail + b).slice(-4000); });
    child.on('error', reject);
    child.on('close', code => code === 0 ? resolve() : reject(Error(tail || 'exit ' + code)));
  });
}

async function exportAll(source) {
  const missing = missingIn(source);
  if (missing.length) { console.log(t.bad(missing.join(', '))); return false; }
  fs.mkdirSync(data, {recursive: true});
  fs.mkdirSync(path.join(project, 'work'), {recursive: true});
  const state = readState();
  const disk = fs.statfsSync(project), free = disk.bavail * disk.bsize / 2 ** 30;
  if (openSteps(state).length === STEPS.length) {
    if (free < 6) { console.log(t.space(free.toFixed(1))); return false; }
    fs.writeFileSync(path.join(data, '.gdignore'), ''); // the game reads these files itself, Godot need not import them
  }
  if (state.cleaned && openSteps(state).length) { delete state.cleaned; for (const id of TEMPORARY) delete state.steps[id]; }
  state.source = source;
  writeState(state);
  const running = new Map();
  let failed = '';
  const total = STEPS.length;
  while (true) {
    const waiting = openSteps(state).filter(s => !running.has(s.id));
    // Memory: at most three steps at a time.
    for (const step of failed ? [] : waiting) {
      if (running.size >= 3) break;
      if (!step.needs.every(n => isDone(STEPS.find(s => s.id === n), state))) continue;
      if (state.steps[step.id] === 'started' && step.out) fs.rmSync(step.out, {recursive: true, force: true}); // half finished by an earlier run
      state.steps[step.id] = 'started';
      writeState(state);
      const began = Date.now();
      console.log(`           ${step.id.padEnd(17)} ${t.busy} ...`);
      running.set(step.id, start(step, source).then(() => { state.steps[step.id] = 'done'; },
        e => { failed ||= step.id; log(`${new Date().toISOString()} ${step.id}\n${e.stack || e}`); }).then(() => {
        running.delete(step.id);
        writeState(state);
        console.log(`  [${String(total - openSteps(state).length).padStart(2)}/${total}] ${step.id.padEnd(17)} ${state.steps[step.id] === 'done' ? 'ok' : 'FEHLER / FAILED'}  ${((Date.now() - began) / 1000).toFixed(0)} s`);
      }));
    }
    if (!running.size) break;
    await Promise.race(running.values());
  }
  console.log(failed ? t.fail(failed) : t.done);
  return !failed;
}

function check() {
  const open = openSteps(readState());
  console.log(open.length ? `${t.missing} ${open.map(s => s.id).join(', ')}` : t.done);
  return !open.length;
}

function clean() {
  const state = readState();
  if (openSteps(state).length) return console.log(t.first);
  for (const s of STEPS.filter(s => TEMPORARY.includes(s.id) && state.steps[s.id] === 'done')) fs.rmSync(s.out, {recursive: true, force: true});
  state.cleaned = true;
  writeState(state);
  console.log(t.cleaned);
}

// After a crash: the game's own logs, graphics card and what Windows noted about it, without names of person and computer.
function report() {
  const logs = path.join(process.env.APPDATA || '', 'Godot/app_userdata/LEGO Racers 2 - Private Rebuild/logs');
  const ask = script => {
    const run = spawnSync(path.join(process.env.SystemRoot || 'C:/Windows', 'System32/WindowsPowerShell/v1.0/powershell.exe'),
      ['-NoProfile', '-NonInteractive', '-Command', `[Console]::OutputEncoding=[Text.Encoding]::UTF8; $ErrorActionPreference='SilentlyContinue'; ${script}`], {encoding: 'utf8', timeout: 60000});
    return (run.stdout || String(run.error || '')).trim() || '-';
  };
  const parts = [['Version', (/^config\/version="(.*)"/m.exec(fs.existsSync(path.join(project, 'project.godot')) ? fs.readFileSync(path.join(project, 'project.godot'), 'utf8') : '') || /^## (\S+)/m.exec(fs.readFileSync(path.join(project, 'CHANGELOG.md'), 'utf8')) || [])[1]],
    ['Windows', `${os.version()} ${os.release()}, ${Math.round(os.totalmem() / 2 ** 30)} GB RAM, ${os.cpus()[0]?.model}`],
    ['Grafik / graphics', ask("Get-CimInstance Win32_VideoController | ForEach-Object { $_.Name + ', ' + $_.DriverVersion + ', ' + $_.DriverDate }")],
    ['Windows-Ereignisse / events', ask("Get-WinEvent -FilterHashtable @{LogName='Application'; ProviderName='Application Error','Application Hang','Windows Error Reporting'; StartTime=(Get-Date).AddDays(-14)} | Where-Object { $_.Message -match 'LEGO-Racers-2|Godot' } | Select-Object -First 8 | ForEach-Object { '' + $_.TimeCreated + ' ' + $_.Message }")],
    ['Treiber-Neustarts / driver resets', ask("Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Display'; StartTime=(Get-Date).AddDays(-14)} | Select-Object -First 5 | ForEach-Object { '' + $_.TimeCreated + ' ' + $_.Message }")]];
  const files = fs.existsSync(logs) ? fs.readdirSync(logs).filter(f => f.endsWith('.log')).map(f => ({f, at: fs.statSync(path.join(logs, f)).mtimeMs})).sort((a, b) => b.at - a.at).slice(0, 4) : [];
  for (const {f} of files) {
    const lines = fs.readFileSync(path.join(logs, f), 'utf8').split(/\r?\n/);
    parts.push([f, (lines.length > 260 ? [...lines.slice(0, 60), '...', ...lines.slice(-200)] : lines).join('\n')]);
  }
  const file = path.join(project, 'Fehlerbericht.txt');
  fs.writeFileSync(file, '\ufeff' + anonymous(parts.map(([name, text]) => `=== ${name} ===\n${text}`).join('\n\n')) + '\n');
  console.log(t.report(file));
}

function anonymous(text, home = os.homedir(), user = os.userInfo().username, host = os.hostname()) {
  const hide = (all, word, by) => word.length < 2 ? all : all.replace(new RegExp(word.replace(/[.*+?^${}()|[\]\\]/g, '\\$&').replace(/\\\\|\//g, '[\\\\/]'), 'gi'), by);
  return hide(hide(hide(text, home, '~'), user, '<user>'), host, '<pc>').replace(/([\\/]Users[\\/])[^\\/\s]+/gi, '$1<user>');
}

const wait = (exe, args) => new Promise((resolve, reject) => spawn(exe, args, {cwd: project, stdio: 'ignore'}).on('error', reject).on('close', resolve));

async function play(...options) {
  if (openSteps(readState()).length) return console.log(t.first);
  const game = path.join(project, 'LEGO-Racers-2.exe'); // the finished package; otherwise Godot runs the source
  if (fs.existsSync(game)) return void spawn(game, options, {cwd: project, detached: true, stdio: 'ignore'}).unref();
  if (!fs.existsSync(GODOT.exe)) {
    console.log(`${t.load} ${GODOT.url} (80 MB)`);
    const answer = await fetch(GODOT.url);
    if (!answer.ok) throw Error(`${answer.status} ${GODOT.url}`);
    const zip = Buffer.from(await answer.arrayBuffer());
    if (createHash('sha256').update(zip).digest('hex') !== GODOT.sha256) throw Error(t.hash);
    const dir = path.dirname(GODOT.exe);
    fs.mkdirSync(dir, {recursive: true});
    fs.writeFileSync(path.join(dir, '_sc_'), ''); // Godot keeps its editor settings in this folder
    fs.writeFileSync(path.join(dir, 'godot.zip'), zip);
    await wait(path.join(process.env.SystemRoot || 'C:/Windows', 'System32/tar.exe'), ['-xf', path.join(dir, 'godot.zip'), '-C', dir]);
    fs.rmSync(path.join(dir, 'godot.zip'));
  }
  if (!fs.existsSync(path.join(project, '.godot/global_script_class_cache.cfg'))) {
    console.log(t.prepare);
    await wait(GODOT.exe, ['--headless', '--path', project, '--import']);
  }
  spawn(GODOT.exe, ['--path', project, ...options], {cwd: project, detached: true, stdio: 'ignore'}).unref();
}

async function menu() {
  const input = readline.createInterface({input: process.stdin}), lines = input[Symbol.asyncIterator]();
  const ask = async text => { process.stdout.write(text); const line = await lines.next(); return line.done ? '0' : line.value.trim(); };
  let source = readState().source || guess();
  while (true) {
    const open = openSteps(readState()).length;
    console.log(`\n${t.title}\n${'='.repeat(t.title.length)}\n${t.source}: ${source || t.none}\n${t.state}: ${open ? t.open(open) : t.ready}\n`);
    t.menu.forEach((line, i) => console.log(`  ${(i + 1) % t.menu.length}  ${line}`));
    const choice = await ask('\n' + t.ask);
    try {
      if (choice === '0') break;
      if (choice === '2' || (choice === '1' && !source)) {
        const given = path.resolve((await ask(t.path)).replace(/^"|"$/g, ''));
        const missing = missingIn(given);
        if (missing.length) { console.log(t.bad(missing.join(', '))); continue; }
        source = given;
      }
      if (choice === '1') await exportAll(source);
      if (choice === '3') await play();
      if (choice === '4') check();
      if (choice === '5') clean();
      if (choice === '7') await play('--rendering-method', 'gl_compatibility');
      if (choice === '8') report();
      if (choice === '6') t = t === TEXT.de ? TEXT.en : TEXT.de;
    } catch (e) {
      log(String(e.stack || e));
      console.log(e.message);
    }
  }
  input.close();
}

const [command, argument] = process.argv.slice(2);
if (command === '--export') process.exitCode = await exportAll(argument ? path.resolve(argument) : guess()) ? 0 : 1;
else if (command === '--report') report();
else if (command === '--check') process.exitCode = check() ? 0 : 1;
else await menu();

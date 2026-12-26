// Exports the terrain material slot assignment of ALL 1024 Sandy Island terrain
// records plus the referenced terrain textures (level-0 PNG copies from
// original-textures-upscaled-v1, the project default corpus; matched by source path + sha256) into assets/imported_private/sandy-island-materials-v1.
// Record index = TDF patch record order (0x366020 + index*0x120); the point
// records in sandy-island-terrain-v1 use the same TDF order (offset 32 + index*2312).
// Base found empirically: the only alignment where all 1024 records carry valid
// renderer slot bytes at +0x118 (FUN_004cb780 reads them there); the region has
// period 0x120 up to 0x3AE020 and the slots use exactly local indices 0..10.
// Same base as sandy-material-references-v1 (3563552 = 0x366020).
import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {inspectWorld} from './inspect_world.mjs';
import {terrainSurfaceReferences, readContained} from './import_sandy_material_references.mjs';

const hash = b => crypto.createHash('sha256').update(b).digest('hex');
const RECORD_BASE = 0x366020, RECORD_SIZE = 0x120, RECORD_COUNT = 1024;
const TEXTURE_DIR = 'GAME DATA/EDITOR GEN/TERRAIN/SANDY ISLAND/';
const TEXTURE_CORPUS = 'original-textures-upscaled-v1';

export async function importIslandMaterials(extractRoot, outDir) {
	const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
	const privateRoot = path.join(project, 'assets/imported_private');
	const out = path.resolve(outDir);
	if (path.dirname(out) !== privateRoot) throw Error('Output must be a direct child of assets/imported_private');
	const world = await readContained(extractRoot, 'GAME DATA/SAVED WORLDS/SANDY.WRL');
	const terrain = await readContained(extractRoot, TEXTURE_DIR + 'TERRDATA.TDF');
	if (world.source.sha256 !== '5e70965dbdb61ea968949b5693a73643c934b20e6ee8e98c5f17f7e968102420' || terrain.source.sha256 !== 'e91195a8d04cad58a9ba84e13f6b440d16cd3e89fef7f43b84fe1426b8dd08d2') throw Error('Unsupported Sandy source hash');
	if (RECORD_BASE + RECORD_COUNT * RECORD_SIZE > terrain.data.length) throw Error('TDF too small for 1024 records');
	const index = inspectWorld(world.data);
	const tr = index.records.filter(r => r.className === 'cLegoTerrain'), sr = index.records.filter(r => r.className === 'cSurfaceManager');
	if (tr.length !== 1 || sr.length !== 1) throw Error('Sandy object framing differs');
	const tp = world.data.subarray(tr[0].payloadOffset, tr[0].payloadOffset + tr[0].payloadLength);
	const sp = world.data.subarray(sr[0].payloadOffset, sr[0].payloadOffset + sr[0].payloadLength);

	const records = [], usage = {};
	for (let i = 0; i < RECORD_COUNT; i++) {
		const at = RECORD_BASE + i * RECORD_SIZE;
		const refs = terrainSurfaceReferences(tp, sp, terrain.data.subarray(at, at + RECORD_SIZE));
		const slots = [null, null, null, null];
		// Loader binding (FUN_004c84c0): local index L -> TEXTURE<L+1>.MIP; cSurfaceManager names are physics surfaces.
		for (const r of refs) { const n = 'texture' + (r.local_material_index + 1); slots[r.slot] = n; usage[n] = (usage[n] || 0) + 1; }
		records.push({index: i, slots});
	}
	const surfaces = Object.keys(usage).sort((a, b) => a.localeCompare(b, 'en', {numeric: true}));

	const corpusRoot = path.join(privateRoot, TEXTURE_CORPUS);
	const corpus = JSON.parse(await fs.readFile(path.join(corpusRoot, 'manifest.json'), 'utf8'));
	const entries = corpus.entries || corpus.sources || Object.values(corpus).find(v => Array.isArray(v) && v[0]?.source?.path);
	await fs.mkdir(path.join(out, 'textures'), {recursive: true});
	const files = [], textures = {};
	for (const name of surfaces) {
		const want = (TEXTURE_DIR + name + '.MIP').toUpperCase();
		const mip = await readContained(extractRoot, TEXTURE_DIR + name + '.MIP');
		const hits = entries.filter(e => e.source?.path?.toUpperCase() === want && e.source?.sha256 === mip.source.sha256);
		if (hits.length !== 1) throw Error('Texture not uniquely in corpus: ' + want);
		const level0 = hits[0].levels.find(l => l.level === 0);
		const png = await fs.readFile(path.join(corpusRoot, level0.png.file));
		if (hash(png) !== level0.png.sha256) throw Error('Corpus PNG hash mismatch: ' + name);
		const rel = 'textures/' + name + '.png';
		await fs.writeFile(path.join(out, rel), png);
		files.push({name: rel, bytes: png.length, sha256: hash(png)});
		textures[name] = {file: rel, width: level0.width, height: level0.height, original_width: level0.original_width ?? level0.width, original_height: level0.original_height ?? level0.height, source: hits[0].source, corpus_png_sha256: level0.png.sha256};
	}
	const slotsJson = Buffer.from(JSON.stringify({schema_version: 1, record_count: RECORD_COUNT, index_convention: 'TDF metadata record order, identical to sandy-island-terrain-v1 terrain-record-<index>', records, surfaces, usage}) + '\n');
	await fs.writeFile(path.join(out, 'record-slots.json'), slotsJson);
	files.unshift({name: 'record-slots.json', bytes: slotsJson.length, sha256: hash(slotsJson)});
	const manifest = {
		schema_version: 1,
		status: 'ORIGINAL_SLOT_ASSIGNMENT_RENDER_SEMANTICS_UNVERIFIED',
		sources: [world.source, terrain.source],
		terrain_payload: {offset: tr[0].payloadOffset, length: tr[0].payloadLength, sha256: hash(tp)},
		surface_payload: {offset: sr[0].payloadOffset, length: sr[0].payloadLength, sha256: hash(sp)},
		texture_corpus: TEXTURE_CORPUS,
		records: {base: RECORD_BASE, stride: RECORD_SIZE, count: RECORD_COUNT, slot_offset: 0x118},
		textures, files,
		unknowns: ['Blend operation between the four slots', 'Weight normalisation (4-bit weights at point +6)', 'Terrain UV generation and scale'],
	};
	await fs.writeFile(path.join(out, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');
	return {manifest, usage};
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
	const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
	const {usage} = await importIslandMaterials(path.join(project, 'work/extracted'), path.join(project, 'assets/imported_private/sandy-island-materials-v1'));
	console.log(JSON.stringify(usage));
}

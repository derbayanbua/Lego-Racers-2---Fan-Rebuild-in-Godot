// Exports the eight prebuilt Sandy Island cars (GAME DATA/CAR BUILDER/SANDY/*.CCD)
// into assets/imported_private/sandy-cars-v1/cars.json, resolved to the glTF
// models of source-models-gltf-v1.
// CCD layout (writer FUN_00403060, struct size 0x2f4): +0 int count, +4 int 0x13,
// +8 chassis id, +0x0C..+0x23 six floats (UNKNOWN, looks like min/max bounds),
// from +0x24 count records of 20 bytes: float x,y,z relative to the chassis
// (last record, at the origin), int unique-block id (FUN_00404830), int field16
// (brick object +0xd0, values 0..3, UNKNOWN; mirrored side panels differ by 2).
// id = 0-based index over UniqueBricks.txt lines that contain ".md2" and do not
// start with "#" (loader at 0x404300, line parser FUN_00404450).
import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';

const hash = b => crypto.createHash('sha256').update(b).digest('hex');
const CAR_DIR = 'GAME DATA/CAR BUILDER/SANDY';
const BRICKS = 'GAME DATA/OBJECTS/BRICKS/UNIQUEBRICKS.TXT';

async function findCI(root, rel) {
	let cur = root;
	for (const part of rel.split(/[\\/]/).filter(Boolean)) {
		const hit = (await fs.readdir(cur)).find(n => n.toUpperCase() === part.toUpperCase());
		if (!hit) return null;
		cur = path.join(cur, hit);
	}
	return cur;
}

export async function importSandyCars(extractRoot, outDir) {
	const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
	const privateRoot = path.join(project, 'assets/imported_private');
	const out = path.resolve(outDir);
	if (path.dirname(out) !== privateRoot) throw Error('Output must be a direct child of assets/imported_private');
	const listFile = await findCI(extractRoot, BRICKS);
	const listBytes = await fs.readFile(listFile);
	const table = [];
	for (const line of listBytes.toString('latin1').split('\n')) {
		if (line.startsWith('#')) continue;
		const m = line.match(/^(.*?\.md2)/i);
		if (!m) continue;
		const num = k => { const v = line.match(new RegExp(k + '=(-?[\\d.]+)', 'i')); return v ? Number(v[1]) : null; };
		table.push({path: m[1].trim().replace(/\\/g, '/'), scale: num('SCALE'), ori: num('ORI')});
	}
	const gm = JSON.parse(await fs.readFile(path.join(privateRoot, 'source-models-gltf-v1/manifest.json'), 'utf8'));
	const gltfOf = new Map(gm.entries.map(e => [e.source.toUpperCase(), e.gltf]));
	const carDir = await findCI(extractRoot, CAR_DIR);
	const sources = [{path: BRICKS, bytes: listBytes.length, sha256: hash(listBytes)}];
	const cars = [];
	for (const name of (await fs.readdir(carDir)).filter(n => /\.ccd$/i.test(n)).sort()) {
		const b = await fs.readFile(path.join(carDir, name));
		if (b.length !== 0x2f4 || b.readInt32LE(4) !== 0x13) throw Error('Unexpected CCD layout: ' + name);
		sources.push({path: CAR_DIR + '/' + name, bytes: b.length, sha256: hash(b)});
		const count = b.readInt32LE(0);
		const bricks = [];
		for (let i = 0; i < count; i++) {
			const o = 0x24 + i * 20;
			const id = b.readInt32LE(o + 12);
			const e = table[id];
			if (!e) throw Error(`${name}: brick id ${id} outside UniqueBricks.txt`);
			const md2 = e.path.toUpperCase();
			const gltf = gltfOf.get(md2);
			if (!gltf) throw Error(`${name}: no glTF for ${md2}`);
			bricks.push({id, md2, gltf, position: [b.readFloatLE(o), b.readFloatLE(o + 4), b.readFloatLE(o + 8)],
				field16: b.readInt32LE(o + 16), list_ori: e.ori, list_scale: e.scale});
		}
		cars.push({name: name.replace(/\.ccd$/i, ''), chassis_id: b.readInt32LE(8), bricks});
	}
	await fs.mkdir(out, {recursive: true});
	const carsJson = Buffer.from(JSON.stringify({schema_version: 1, cars}, null, 1) + '\n');
	await fs.writeFile(path.join(out, 'cars.json'), carsJson);
	const manifest = {
		schema_version: 1,
		status: 'ORIGINAL_PREBUILT_CARS_BRICK_ROTATION_UNVERIFIED',
		sources,
		model_bundle: 'source-models-gltf-v1',
		files: [{name: 'cars.json', bytes: carsJson.length, sha256: hash(carsJson)}],
		unknowns: ['field16 meaning (assumed quarter turns about Y in the rebuild)', 'UniqueBricks ORI/SCALE application', 'header floats +0x0C..+0x23'],
	};
	await fs.writeFile(path.join(out, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');
	return {cars: cars.map(c => `${c.name}:${c.bricks.length}`)};
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
	const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
	console.log(JSON.stringify(await importSandyCars(path.join(project, 'work/extracted'), path.join(project, 'assets/imported_private/sandy-cars-v1'))));
}

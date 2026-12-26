// Musik der Originalinstallation (game data\music\*.N - liegt AUSSERHALB von
// GAMEDATA.GTC und war deshalb nicht im Extrakt). Programm: "%sgame data\music\%s".
// Format: RIFF/WAVE, Format-Tag 2 = Microsoft ADPCM, 22050 Hz Stereo, Block 1024 B.
// Ausgabe: assets/imported_private/music-v1 als PCM16-WAV, Rohdateien byteidentisch.
// Rollen laut music\readme.txt (Originaldatei, mitgenommen).
// Das Original wird nur gelesen.
import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';

const hash = b => crypto.createHash('sha256').update(b).digest('hex');
const ADAPT = [230, 230, 230, 230, 307, 409, 512, 614, 768, 614, 512, 409, 307, 230, 230, 230];

export function parseRiff(b) {
  if (b.toString('latin1', 0, 4) !== 'RIFF' || b.toString('latin1', 8, 12) !== 'WAVE') throw Error('RIFF');
  const chunks = {};
  for (let o = 12; o + 8 <= b.length;) {
    const id = b.toString('latin1', o, o + 4), sz = b.readUInt32LE(o + 4);
    chunks[id] = b.subarray(o + 8, o + 8 + sz); o += 8 + sz + (sz & 1);
  }
  return chunks;
}

// Microsoft-ADPCM nach der veroeffentlichten Spezifikation (MSADPCM, Format-Tag 2).
export function decodeMsAdpcm(fmt, data, totalSamples) {
  const channels = fmt.readUInt16LE(2), blockAlign = fmt.readUInt16LE(12);
  const samplesPerBlock = fmt.readUInt16LE(18), numCoef = fmt.readUInt16LE(20);
  // In diesen Dateien fehlt die Koeffiziententabelle (an ihrer Stelle stehen andere
  // Werte, numCoef unplausibel) -> die sieben Standardkoeffizienten der Spezifikation.
  const STD = [[256, 0], [512, -256], [0, 0], [192, 64], [240, 0], [460, -208], [392, -232]];
  const coef = numCoef === 7 && fmt.length >= 22 + 28 ? Array.from({length: 7}, (_, i) => [fmt.readInt16LE(22 + i * 4), fmt.readInt16LE(24 + i * 4)]) : STD;
  const out = new Int16Array(totalSamples * channels);
  let w = 0;
  const clamp = v => v < -32768 ? -32768 : v > 32767 ? 32767 : v;
  for (let bo = 0; bo + 7 * channels <= data.length && w < out.length; bo += blockAlign) {
    const blk = data.subarray(bo, Math.min(bo + blockAlign, data.length));
    const st = Array.from({length: channels}, (_, c) => ({c1: coef[blk[c]][0], c2: coef[blk[c]][1],
      delta: blk.readInt16LE(channels + 2 * c), s1: blk.readInt16LE(3 * channels + 2 * c), s2: blk.readInt16LE(5 * channels + 2 * c)}));
    for (const s of st) if (w < out.length) out[w++] = s.s2;
    for (const s of st) if (w < out.length) out[w++] = s.s1;
    let produced = 2, ch = 0;
    for (let i = 7 * channels; i < blk.length && w < out.length; i++) {
      for (const nib of [blk[i] >> 4, blk[i] & 15]) {
        const s = st[ch], signed = nib & 8 ? nib - 16 : nib;
        const pred = ((s.s1 * s.c1) + (s.s2 * s.c2)) >> 8;
        const v = clamp(pred + signed * s.delta);
        s.s2 = s.s1; s.s1 = v;
        s.delta = Math.max(16, (ADAPT[nib] * s.delta) >> 8);
        if (w < out.length) out[w++] = v;
        ch = (ch + 1) % channels;
        if (ch === 0) produced++;
      }
      if (produced >= samplesPerBlock) break;
    }
  }
  return {pcm: out, channels, written: w};
}

export function pcmWav(pcm, channels, rate) {
  const b = Buffer.alloc(44 + pcm.length * 2);
  b.write('RIFF', 0); b.writeUInt32LE(b.length - 8, 4); b.write('WAVEfmt ', 8); b.writeUInt32LE(16, 16);
  b.writeUInt16LE(1, 20); b.writeUInt16LE(channels, 22); b.writeUInt32LE(rate, 24); b.writeUInt32LE(rate * channels * 2, 28);
  b.writeUInt16LE(channels * 2, 32); b.writeUInt16LE(16, 34); b.write('data', 36); b.writeUInt32LE(pcm.length * 2, 40);
  Buffer.from(pcm.buffer, pcm.byteOffset, pcm.byteLength).copy(b, 44);
  return b;
}

export async function importMusic(musicDir, out) {
  await fs.mkdir(path.join(out, 'originals'), {recursive: true});
  await fs.mkdir(path.join(out, 'tracks'), {recursive: true});
  const names = (await fs.readdir(musicDir)).sort();
  const readme = names.find(n => /^readme\.txt$/i.test(n));
  const roles = {};
  if (readme) for (const l of (await fs.readFile(path.join(musicDir, readme), 'latin1')).split(/\r?\n/)) {
    const m = l.match(/^\s*([\w]+\.\d)\s+-(.+)$/); if (m) roles[m[1].toLowerCase()] = m[2].trim();
  }
  const tracks = [], files = [];
  const keep = async (rel, b) => { await fs.writeFile(path.join(out, rel), b); files.push({name: rel, bytes: b.length, sha256: hash(b)}); };
  for (const n of names) {
    const raw = await fs.readFile(path.join(musicDir, n));
    const orig = 'originals/' + hash(raw) + path.extname(n).toLowerCase().replace('.', '_') + '.bin';
    await keep(orig, raw);
    if (!/^[\w]+\.\d$/i.test(n)) { tracks.push({source: n, original: orig, kind: /\.acm$/i.test(n) ? 'ACM-Codec (MP3-Treiber, fuer das Spiel nicht noetig)' : 'Text'}); continue; }
    const c = parseRiff(raw), fmt = c['fmt '];
    const tag = fmt.readUInt16LE(0), channels = fmt.readUInt16LE(2), rate = fmt.readUInt32LE(4);
    if (tag !== 2) throw Error(n + ': Format ' + tag);
    // fact zaehlt die Eingangslaenge des Encoders; der letzte Block ist gekuerzt, daher
    // liegen in den Daten bis zu einem Block weniger Samples (gemessen 0..246 bei 26/26).
    // Dekodiert wird alles Vorhandene; Pruefung: Laenge == Blockrechnung.
    const fact = c.fact.readUInt32LE(0), ba = fmt.readUInt16LE(12), spb = fmt.readUInt16LE(18);
    const rest = c.data.length % ba;
    const total = Math.floor(c.data.length / ba) * spb + (rest >= 7 * channels ? 2 + ((rest - 7 * channels) * 2) / channels : 0);
    if (fact < total || fact - total >= spb) throw Error(n + ': fact ' + fact + ' passt nicht zu ' + total);
    const {pcm, written} = decodeMsAdpcm(fmt, c.data, total);
    if (written !== total * channels) throw Error(n + ': ' + written + ' statt ' + total * channels + ' Samples');
    const wav = pcmWav(pcm, channels, rate), rel = 'tracks/' + n.toLowerCase().replace('.', '_') + '.wav';
    await keep(rel, wav);
    const num = Number(n.split('.').pop());
    tracks.push({source: n, original: orig, wav: rel, role: roles[n.toLowerCase()] || null,
      program_use: num === 5 ? 'nicht angefordert (alle 9 Aufrufe von FUN_0040a290 waehlen Stueck 1-4 oder -1)' : 'angefordert',
      format: 'MS-ADPCM', channels, sample_rate: rate,
      samples_per_channel: total, fact_samples: fact, seconds: +(total / rate).toFixed(2)});
  }
  const manifest = {schema_version: 1, status: 'ORIGINAL_MUSIC_DECODED_PCM16', source: 'Originalinstallation game data\\music (ausserhalb GAMEDATA.GTC)',
    program_path: '%sgame data\\music\\%s (REA-String 0x53e85c), Schalter /nomusic (0x53e898)', tracks, files,
    notes: ['Rollen aus music\\readme.txt; sandybay.3/.4 dort als "not used" markiert',
      'ARCTIC/DINO/MARS/XALAX.5: in der Readme nicht genannt; gleiche Laenge wie das jeweilige .1-Intro, Signal leicht abweichend (Variante). Vom PC-Programm nie angefordert: FUN_0040a290(Modus, Stueck) wird an 9 Stellen aufgerufen (Maschinencode 0x406248 (1,1), 0x406321 (1,2), 0x40bd1a (1,1|3), 0x40bdfb (1,2|4), 0x422961/0x42a28a (0,1), 0x43a5b6 (2,1), 0x497376 (3,1), 0x40ab84 (var,-1)); Stueck 5 kommt nicht vor.',
      'Stuecknummern im Programm: 1 Intro, 2 Rennen, 3 Boss-Intro, 4 Boss-Rennen (0x40bd1a/0x40bdfb waehlen 1|3 bzw. 2|4 nach Boss-Bedingung); Modus 0/2 Menue, 3 Bonus, 1 Welt (sandybay/arctic/dino/mars/xalax nach Weltindex)', 'Decoder: Microsoft ADPCM nach oeffentlicher Spezifikation, Samplezahl == fact-Chunk']};
  await fs.writeFile(path.join(out, 'manifest.json'), JSON.stringify(manifest, null, 1) + '\n');
  return manifest;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  if (!process.argv[2]) throw Error('Usage: import_music.mjs "ORIGINAL/game data/music"');
  const m = await importMusic(process.argv[2], path.join(project, 'assets/imported_private/music-v1'));
  for (const t of m.tracks) console.log(t.source.padEnd(14), t.role || t.kind, t.seconds ? t.seconds + ' s' : '');
}

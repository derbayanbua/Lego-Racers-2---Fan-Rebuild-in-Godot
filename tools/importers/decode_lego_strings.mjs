// Leser fuer GAME DATA/TEXT/LEGO STRINGS.<Sprache> (binaere Texttabelle).
//
// Aufbau, belegt gegen die mitgelieferte englische Quelle LEGO STRINGS.TXT:
//   +0   u32 Glyphenzahl n          +4 u32 kleinstes Zeichen   +8 u32 groesstes Zeichen
//   +12  n x (u16 Zeichencode, u16 Glyphenindex)  - nur der Zeichensatz der Schrift
//   dann u32 Eintragszahl m, dann m x 16 B: 12 B Schluessel (ASCII, NUL-gepolstert)
//        + u32 SELBSTRELATIVER Verweis (Adresse des Feldes + Wert) auf den Text
//   Texte: u16-Zeichencodes, 0-terminiert. NICHT als Glyphenindizes gespeichert.
// Beleg: .BRI gegen .TXT -> Schluessel 964/964, Text 962/964 exakt; die zwei
// uebrigen tragen im Binary selbst ein abschliessendes "\r\n" (Leerzeile der Quelle).
import fs from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {readContained} from './import_sandy_material_references.mjs';
import {sha256} from './snapshot_terrain_record.mjs';

export const KEY_BYTES = 12, ENTRY_BYTES = 16;

export function decodeLegoStrings(buffer) {
  if (!Buffer.isBuffer(buffer) || buffer.length < 16) throw Error('STRINGS_TRUNCATED');
  const glyphCount = buffer.readUInt32LE(0);
  if (glyphCount < 1 || glyphCount > 1024) throw Error('STRINGS_BAD_GLYPH_COUNT');
  const charset = [];
  for (let i = 0; i < glyphCount; i++) charset.push({code: buffer.readUInt16LE(12 + i * 4), glyph: buffer.readUInt16LE(14 + i * 4)});
  let o = 12 + glyphCount * 4;
  const count = buffer.readUInt32LE(o); o += 4;
  if (o + count * ENTRY_BYTES > buffer.length) throw Error('STRINGS_INDEX_TRUNCATED');
  const known = new Set(charset.map(c => c.code));
  const entries = [];
  let outsideCharset = 0;
  for (let i = 0; i < count; i++, o += ENTRY_BYTES) {
    const kb = buffer.subarray(o, o + KEY_BYTES), z = kb.indexOf(0);
    if (z < 1) throw Error('STRINGS_BAD_KEY_' + i);
    const key = kb.toString('latin1', 0, z);
    let s = o + KEY_BYTES + buffer.readUInt32LE(o + KEY_BYTES);
    if (s < 0 || s >= buffer.length) throw Error('STRINGS_BAD_OFFSET_' + key);
    let text = '';
    for (;;) {
      if (s + 2 > buffer.length) throw Error('STRINGS_UNTERMINATED_' + key);
      const c = buffer.readUInt16LE(s); s += 2;
      if (c === 0) break;
      if (!known.has(c) && c !== 13 && c !== 10) outsideCharset++;
      text += String.fromCharCode(c);
    }
    entries.push({key, text});
  }
  return {glyphCount, charRange: [buffer.readUInt32LE(4), buffer.readUInt32LE(8)], charset, entries, outsideCharset};
}

export function parseStringsTxt(text) {
  return [...text.matchAll(/^\[([^\]\r\n]+)\]\r?\n([^\r\n]*)/gm)].map(m => ({key: m[1], text: m[2]}));
}

export async function importLegoStrings(extractRoot, output, languages = ['GER', 'BRI']) {
  const project = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
  const out = path.resolve(output);
  if (path.dirname(out) !== path.join(project, 'assets/imported_private')) throw Error('Ziel muss ein direktes Bundle unter assets/imported_private sein');
  const ref = parseStringsTxt((await readContained(extractRoot, 'GAME DATA/TEXT/LEGO STRINGS.TXT')).data.toString('latin1'));
  const files = {}, report = {reference_entries: ref.length, languages: {}};
  for (const lang of languages) {
    const src = await readContained(extractRoot, 'GAME DATA/TEXT/LEGO STRINGS.' + lang);
    const d = decodeLegoStrings(src.data);
    const keysMatch = d.entries.length === ref.length && d.entries.every((e, i) => e.key === ref[i].key);
    const textExact = d.entries.filter((e, i) => ref[i] && e.text === ref[i].text).length;
    const textExactAfterTrim = d.entries.filter((e, i) => ref[i] && e.text.replace(/\r\n$/, '') === ref[i].text).length;
    const map = Object.fromEntries(d.entries.map(e => [e.key, e.text]));
    const name = 'strings.' + lang.toLowerCase() + '.json';
    files[name] = Buffer.from(JSON.stringify(map, null, 1) + '\n');
    report.languages[lang] = {source: src.source, glyphs: d.glyphCount, char_range: d.charRange, charset: d.charset.map(c => String.fromCharCode(c.code)).join(''),
      entries: d.entries.length, keys_match_reference_order: keysMatch, text_equal_to_english_reference: textExact, text_equal_after_trailing_crlf: textExactAfterTrim,
      characters_outside_font_charset: d.outsideCharset, file: name};
  }
  await fs.mkdir(out);
  const manifest = {schema_version: 1, status: 'ORIGINAL_LEGO_STRINGS_DECODED', format: 'u32 Glyphen, Zeichensatz, u32 Eintraege, je 12 B Schluessel + u32 selbstrelativer Verweis, Text u16 0-terminiert',
    ...report, files: Object.entries(files).map(([n, b]) => ({name: n, bytes: b.length, sha256: sha256(b)})),
    limitations: ['Texte unveraendert, auch ein im Original gespeichertes abschliessendes \\r\\n', 'Privates Originalmaterial: nicht committen/veroeffentlichen']};
  for (const [n, b] of Object.entries(files)) await fs.writeFile(path.join(out, n), b, {flag: 'wx'});
  await fs.writeFile(path.join(out, 'manifest.json'), JSON.stringify(manifest, null, 1) + '\n', {flag: 'wx'});
  return manifest;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const a = process.argv.slice(2), opts = {};
  for (let i = 0; i < a.length; i += 2) opts[a[i].replace(/^--/, '')] = a[i + 1];
  if (!opts['extract-root'] || !opts.output) throw Error('Usage: --extract-root PATH --output PRIVATE_BUNDLE');
  // --languages ALL: alle neun Sprachdateien (BRI, AME, GER, FRE, ITA, SPA, DUT, DAN, SWE).
  const langs = opts.languages === 'ALL' ? ['BRI', 'AME', 'GER', 'FRE', 'ITA', 'SPA', 'DUT', 'DAN', 'SWE']
    : opts.languages ? opts.languages.split(',') : undefined;
  const m = await importLegoStrings(path.resolve(opts['extract-root']), opts.output, langs);
  console.log(JSON.stringify(m.languages, (k, v) => k === 'charset' || k === 'source' ? undefined : v, 1));
}

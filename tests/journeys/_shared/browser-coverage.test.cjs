const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {pathToFileURL} = require('node:url');
const {createHash} = require('node:crypto');
const {captureEntries, loadEntry, normalizeMap, prepareDirectory} = require('./browser-coverage.cjs');

function fixture(t, role = 'operator') {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'bthwani-browser-map-'));
  t.after(() => fs.rmSync(root, {recursive: true, force: true}));
  const original = 'apps/' + role + '/src/example.tsx';
  const abs = path.join(root, original);
  const relative = role === 'operator' ? 'assets/app.js' : '_expo/static/js/web/app.js';
  const file = path.join(root, 'apps', role, 'dist', relative);
  fs.mkdirSync(path.dirname(abs), {recursive: true});
  fs.mkdirSync(path.dirname(file), {recursive: true});
  const text = 'export const answer: number = 42;\n';
  const source = 'export const answer = 42;\n';
  fs.writeFileSync(abs, text);
  fs.writeFileSync(file, source);
  const map = {version: 3, names: [], sources: [role === 'operator' ? path.relative(path.dirname(file), abs) : '/' + original], sourcesContent: [text], mappings: 'AAAA'};
  fs.writeFileSync(file + '.map', JSON.stringify(map));
  const origin = 'http://127.0.0.1:60279';
  const entry = {url: origin + '/' + relative, source, functions: [{functionName: '', ranges: [{startOffset: 0, endOffset: source.length, count: 1}], isBlockCoverage: true}]};
  return {root, original, abs, file, map, text, source, role, origin, entry};
}

test('capture and conversion require exact browser bundle, map and original content', t => {
  const f = fixture(t);
  const records = captureEntries([f.entry], f.root, f.role, f.origin);
  assert.equal(records.length, 1);
  assert.throws(() => captureEntries([{...f.entry, source: f.source + ' '}], f.root, f.role, f.origin), /differs/);
  assert.throws(() => captureEntries([{url: f.entry.url, functions: f.entry.functions}], f.root, f.role, f.origin), /sourceType=undefined.*executed=unavailable/);
  assert.throws(() => captureEntries([{...f.entry, url: 'https://other.invalid/assets/app.js'}], f.root, f.role, f.origin), /no mapped/);
  assert.throws(() => captureEntries([], f.root, f.role, f.origin), /no mapped/);
  const tracked = new Set([f.original]);
  const verified = new Set();
  const result = loadEntry(records[0], f.root, tracked, verified);
  assert.equal(result.sourceMap.sources[0], pathToFileURL(f.abs).href);
  assert.deepEqual([...verified], [f.original]);
  assert.deepEqual(result.functions, f.entry.functions);
  assert.throws(() => loadEntry({...records[0], relative: '../../outside.js'}, f.root, tracked), /invalid.*path/);
  fs.writeFileSync(f.file, f.source + ' ');
  assert.throws(() => loadEntry(records[0], f.root, tracked), /stale.*bundle/);
  fs.writeFileSync(f.file, f.source);
  fs.writeFileSync(f.file + '.map', JSON.stringify({...f.map, mappings: 'AAAC'}));
  assert.throws(() => loadEntry(records[0], f.root, tracked), /stale.*map/);
  fs.writeFileSync(f.file + '.map', JSON.stringify(f.map));
  fs.writeFileSync(f.abs, f.text + ' ');
  assert.throws(() => loadEntry(records[0], f.root, tracked), /does not match/);
});

test('only an exact build-classified generated runtime may lack a source map', t => {
  const f = fixture(t);
  const runtime = 'assets/rolldown-runtime-generated.js';
  const file = path.join(f.root, 'apps/operator/dist', runtime);
  const source = 'export const helper = Object.create;\n';
  fs.writeFileSync(file, source);
  const entry = {...f.entry, url: f.origin + '/' + runtime, source};
  assert.throws(() => captureEntries([f.entry, entry], f.root, f.role, f.origin), /ENOENT/);
  const inventory = path.join(f.root, 'apps/operator/dist/coverage-generated-runtime.json');
  const digest = createHash('sha256').update(source).digest('hex');
  fs.writeFileSync(inventory, JSON.stringify({[runtime]: digest}));
  assert.equal(captureEntries([f.entry, entry], f.root, f.role, f.origin).length, 1);
  assert.throws(() => captureEntries([entry], f.root, f.role, f.origin), /no mapped/);
  fs.writeFileSync(inventory, JSON.stringify({[runtime]: 'bad'}));
  assert.throws(() => captureEntries([f.entry, entry], f.root, f.role, f.origin), /ENOENT/);
  fs.writeFileSync(inventory, JSON.stringify({[runtime]: digest, 'assets/app.js': createHash('sha256').update(f.source).digest('hex')}));
  fs.unlinkSync(f.file + '.map');
  assert.throws(() => captureEntries([f.entry, entry], f.root, f.role, f.origin), /ENOENT/);
});

test('Metro indexed map is flattened to the verified original, not an unrelated source', t => {
  const f = fixture(t, 'merchant');
  const index = {version: 3, sections: [{offset: {line: 0, column: 0}, map: f.map}]};
  fs.writeFileSync(f.file + '.map', JSON.stringify(index));
  const [record] = captureEntries([f.entry], f.root, f.role, f.origin);
  const verified = new Set();
  const data = loadEntry(record, f.root, new Set([f.original]), verified);
  assert.equal(data.sourceMap.sections, undefined);
  assert.deepEqual(data.sourceMap.sources, [pathToFileURL(f.abs).href]);
  assert.deepEqual([...verified], [f.original]);
  const untracked = new Set();
  normalizeMap(structuredClone(f.map), f.root, f.file, f.role, new Set(), untracked);
  assert.equal(untracked.size, 0);
});


test('coverage collection refuses a reused directory or stale counters', t => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'bthwani-browser-evidence-'));
  t.after(() => fs.rmSync(root, {recursive: true, force: true}));
  const dir = path.join(root, 'current');
  prepareDirectory(dir);
  assert.ok(fs.existsSync(path.join(dir, '.prepared')));
  assert.throws(() => prepareDirectory(dir), /EEXIST/);
  const stale = path.join(root, 'stale');
  fs.mkdirSync(stale);
  fs.writeFileSync(path.join(stale, 'old.json'), '[]');
  assert.throws(() => prepareDirectory(stale), /stale browser coverage/);
});

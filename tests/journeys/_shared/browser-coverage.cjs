// Optional measurement of the exact bundles used by the real browser journeys.
const fs = require('node:fs');
const path = require('node:path');
const { createHash, randomUUID } = require('node:crypto');
const { pathToFileURL } = require('node:url');
const { execFileSync } = require('node:child_process');
const assert = require('node:assert/strict');
const { assertFixtureOrigin } = require('./fixture-role-bundle.cjs');

const roles = ['merchant', 'customer', 'captain', 'operator'];
const hash = data => createHash('sha256').update(data).digest('hex');
function buildRoot(root, role) {
  assert.ok(roles.includes(role), 'unknown browser coverage role');
  return path.join(root, 'apps', role, 'dist');
}
function bundlePath(root, role, relative) {
  const dir = buildRoot(root, role);
  const file = path.resolve(dir, relative);
  assert.ok(file.startsWith(dir + path.sep) && /\.js$/.test(file), 'invalid browser coverage bundle path');
  return file;
}
function captureEntries(entries, root, role, origin) {
  const records = [];
  for (const entry of entries) {
    if (!entry.url) continue;
    const url = new URL(entry.url);
    if (url.origin !== origin || !url.pathname.endsWith('.js')) continue;
    const relative = url.pathname.slice(1);
    const prefix = role === 'operator' ? 'assets/' : '_expo/static/js/web/';
    if (!relative.startsWith(prefix)) continue;
    const file = bundlePath(root, role, relative);
    const source = fs.readFileSync(file, 'utf8');
    if (entry.source !== source) {
      const executed = typeof entry.source === 'string' ? entry.source : null;
      let offset = 0;
      if (executed !== null) {
        while (offset < executed.length && offset < source.length && executed[offset] === source[offset]) offset++;
      }
      assert.fail([
        `executed browser bundle differs from the built artifact: ${role}/${relative} url=${entry.url}`,
        `sourceType=${typeof entry.source}`,
        `executed=${executed === null ? 'unavailable' : `${hash(executed)} (${executed.length} bytes)`}`,
        `built=${hash(source)} (${source.length} bytes)`,
        executed === null ? '' : `firstDifference=${offset}`,
      ].join(' '));
    }
    const bundleHash = hash(source);
    const mapFile = file + '.map';
    if (!fs.existsSync(mapFile) && role === 'operator' && /^assets\/rolldown-runtime-[\w-]+\.js$/.test(relative)) {
      const inventory = path.join(buildRoot(root, role), 'coverage-generated-runtime.json');
      if (fs.existsSync(inventory)) {
        const runtime = JSON.parse(fs.readFileSync(inventory, 'utf8'));
        // The exact bytes were checked against the browser above. Require the
        // build's native module classification and digest, not the name alone.
        if (Object.hasOwn(runtime, relative) && runtime[relative] === bundleHash) continue;
      }
    }
    const map = fs.readFileSync(mapFile);
    records.push({ role, relative, bundleHash, mapHash: hash(map), functions: entry.functions });
  }
  assert.ok(records.length, 'no mapped browser bundles executed for ' + role);
  return records;
}
function prepareDirectory(dir) {
  assert.ok(dir, 'browser coverage directory required');
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
  assert.ok(!fs.readdirSync(dir).some(p => p.endsWith('.json') || p === 'browser.lcov' || p.startsWith('report-')), 'stale browser coverage evidence');
  fs.writeFileSync(path.join(dir, '.prepared'), '', { flag: 'wx', mode: 0o600 });
}
class BrowserCoverage {
  constructor() {
    this.dir = process.env.BTHWANI_BROWSER_COVERAGE_DIR;
    this.root = process.env.BTHWANI_WORKTREE;
    this.pages = new Map();
    if (this.dir) {
      assert.ok(this.root, 'BTHWANI_WORKTREE required for browser coverage');
      assert.ok(fs.existsSync(path.join(this.dir, '.prepared')), 'prepare a fresh browser coverage directory before running journeys');
    }
  }
  async start(page, role, origin) {
    if (!this.dir) return;
    assert.ok(!this.pages.has(page));
    assert.ok(roles.includes(role));
    assertFixtureOrigin(origin, role);
    // Journeys capture each document before navigating. Resetting at the
    // navigation boundary prevents stale script IDs from an unloaded document.
    await page.coverage.startJSCoverage({ resetOnNavigation: true });
    this.pages.set(page, { role, origin });
  }
  async finish(page) {
    if (!this.dir) return;
    const scope = this.pages.get(page);
    assert.ok(scope, 'browser coverage was not started');
    const entries = await page.coverage.stopJSCoverage();
    const prefix = scope.role === 'operator' ? '/assets/' : '/_expo/static/js/web/';
    if (!entries.some(entry => entry.url && entry.url.startsWith(scope.origin + prefix))) {
      this.pages.delete(page);
      return;
    }
    const records = captureEntries(entries, this.root, scope.role, scope.origin);
    fs.writeFileSync(path.join(this.dir, randomUUID() + '.json'), JSON.stringify(records), { flag: 'wx', mode: 0o600 });
    this.pages.delete(page);
  }
  // Preserve the current document's exact evidence before a full navigation.
  async checkpoint(page) {
    if (!this.dir) return;
    const scope = this.pages.get(page);
    assert.ok(scope, 'browser coverage was not started');
    await this.finish(page);
    await this.start(page, scope.role, scope.origin);
  }
  async finishAll() {
    for (const page of this.pages.keys()) await this.finish(page);
  }
}
function normalizeMap(map, root, file, role, tracked, verified = new Set()) {
  if (map.sections) {
    for (const section of map.sections) normalizeMap(section.map, root, file, role, tracked, verified);
    return;
  }
  assert.ok(!map.sourceRoot, 'unexpected source-map root');
  map.sources = map.sources.map((source, i) => {
    // Metro paths are project-root relative; Vite paths are bundle-relative.
    const abs = role !== 'operator' && source.startsWith('/')
      ? path.resolve(root, '.' + source) : path.resolve(path.dirname(file), source);
    const relative = path.relative(root, abs);
    if (!tracked.has(relative)) return source;
    assert.ok(map.sourcesContent[i] === fs.readFileSync(abs, 'utf8'), 'source map does not match ' + relative);
    verified.add(relative);
    return pathToFileURL(abs).href;
  });
}
function loadEntry(record, root, tracked, verified = new Set()) {
  const file = bundlePath(root, record.role, record.relative);
  const source = fs.readFileSync(file, 'utf8');
  const mapBytes = fs.readFileSync(file + '.map');
  assert.equal(hash(source), record.bundleHash, 'stale browser coverage bundle');
  assert.equal(hash(mapBytes), record.mapHash, 'stale browser coverage map');
  let sourceMap = JSON.parse(mapBytes);
  normalizeMap(sourceMap, root, file, record.role, tracked, verified);
  const url = pathToFileURL(file).href;
  if (sourceMap.sections) {
    const { AnyMap, encodedMap } = require('@jridgewell/trace-mapping');
    sourceMap = encodedMap(AnyMap(sourceMap, url));
  }
  return { url, source, sourceMap, functions: record.functions };
}
async function report(root, dir, output) {
  const snapshotInventory = process.env.BTHWANI_BROWSER_COVERAGE_INVENTORY;
  const names = snapshotInventory ? JSON.parse(fs.readFileSync(snapshotInventory, 'utf8'))
    : execFileSync('git', ['ls-files', '-z', 'apps', 'packages'], {
      cwd: root, encoding: 'utf8',
    }).split('\0');
  const tracked = new Set(names.filter(p => /^(apps|packages)\/.+\.tsx?$/.test(p)));
  for (const relative of tracked) {
    assert.equal(path.normalize(relative), relative, 'invalid source inventory path');
    assert.ok(path.resolve(root, relative).startsWith(path.resolve(root) + path.sep));
  }
  const files = fs.readdirSync(dir).filter(p => /^[a-f0-9-]{36}\.json$/.test(p));
  assert.ok(files.length, 'no browser coverage records');
  const { MCR } = require('monocart-coverage-reports');
  const reportDir = fs.mkdtempSync(path.join(dir, 'report-'));
  const verified = new Set();
  const coverage = MCR({ baseDir: root, outputDir: reportDir, reports: ['lcovonly'], sourceFilter: p => verified.has(p) });
  const seen = new Set();
  for (const file of files) {
    const records = JSON.parse(fs.readFileSync(path.join(dir, file), 'utf8'));
    for (const record of records) seen.add(record.role);
    await coverage.add(records.map(record => loadEntry(record, root, tracked, verified)));
  }
  for (const role of roles) assert.ok(seen.has(role), 'missing browser coverage for ' + role);
  await coverage.generate();
  const lcov = fs.readFileSync(path.join(reportDir, 'lcov.info'), 'utf8');
  const entries = lcov.split('end_of_record').filter(s => s.includes('SF:'));
  const reported = new Set();
  assert.ok(entries.length);
  for (const entry of entries) {
    const source = entry.match(/^SF:(.*)$/m)?.[1];
    assert.ok(verified.has(source), 'coverage mapped outside verified product source');
    assert.ok(!reported.has(source), 'duplicate original source in coverage report');
    reported.add(source);
  }
  for (const role of roles) {
    assert.ok(entries.some(e => e.includes('SF:apps/' + role + '/') && /^DA:\d+,[1-9]\d*/m.test(e)), 'no executed original source for ' + role);
  }
  fs.writeFileSync(output, lcov, { flag: 'wx', mode: 0o600 });
  console.log('PASS browser coverage for all four applications:', entries.length, 'tracked source files');
}

module.exports = { BrowserCoverage, captureEntries, loadEntry, normalizeMap, prepareDirectory };
if (require.main === module) {
  if (process.argv[2] === '--prepare') prepareDirectory(process.env.BTHWANI_BROWSER_COVERAGE_DIR);
  else report(process.env.BTHWANI_WORKTREE, process.env.BTHWANI_BROWSER_COVERAGE_DIR, process.argv[2])
    .catch(error => { console.error(error); process.exitCode = 1; });
}

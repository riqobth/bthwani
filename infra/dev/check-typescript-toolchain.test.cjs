const assert = require('node:assert/strict');
const { test } = require('node:test');
const { createRequire } = require('node:module');
const path = require('node:path');

const root = path.resolve(__dirname, '../..');
const fromRoot = createRequire(path.join(root, 'package.json'));
const manifest = relative => fromRoot(path.join(root, relative, 'package.json'));
const appNames = ['customer', 'merchant', 'captain', 'operator'];

test('application compilers use the workspace native TypeScript version', () => {
  const version = fromRoot('typescript/package.json').version;
  assert.match(version, /^7\.1\./);
  assert.equal(manifest('.').devDependencies.typescript, version);
  for (const name of appNames) {
    const app = path.join(root, 'apps', name);
    assert.equal(manifest('apps/' + name).devDependencies.typescript, version);
    assert.equal(createRequire(path.join(app, 'package.json'))('typescript/package.json').version, version);
  }
  assert.equal(manifest('packages/ui-expo').devDependencies.typescript, version);
});

test('Nx and legacy AST consumers retain TypeScript 6', () => {
  const fromNxTools = createRequire(path.join(root, 'packages/nx-tools/package.json'));
  const fromNx = createRequire(fromNxTools.resolve('nx/package.json'));
  assert.equal(fromRoot('typescript-legacy/package.json').version, '6.0.3');
  assert.equal(fromNx('typescript/package.json').version, '6.0.3');
  assert.equal(typeof fromRoot('typescript-legacy').createSourceFile, 'function');
  assert.equal(typeof fromRoot('typescript/sync').API, 'function');
});

test('Expo TypeScript validation exception is limited to the qualified SDK and compiler', () => {
  for (const name of ['customer', 'merchant', 'captain']) {
    const app = manifest('apps/' + name);
    assert.equal(app.dependencies.expo, '58.1.5', 'Requalify TypeScript on Expo upgrades');
    assert.equal(app.devDependencies.typescript, '7.1.2', 'Requalify the Expo exception on compiler upgrades');
    assert.deepEqual(app.expo?.install?.exclude, ['typescript']);
  }
});

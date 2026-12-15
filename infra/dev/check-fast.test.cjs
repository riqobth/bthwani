const { test } = require('node:test');
const assert = require('node:assert/strict');
const { resolveBase, planChecks } = require('./check-fast.cjs');

test('resolveBase prefers origin/main over local main', () => {
  assert.equal(
    resolveBase((ref) => ref === 'origin/main' || ref === 'main'),
    'origin/main',
  );
  assert.equal(
    resolveBase((ref) => ref === 'main'),
    'main',
  );
  assert.equal(
    resolveBase(() => false),
    'HEAD',
  );
});

test('docs-only changes run only docs checks', () => {
  const steps = planChecks(['docs/DEVELOPMENT.md'], { base: 'origin/main' });
  assert.deepEqual(
    steps.map((s) => s.id),
    ['docs'],
  );
});

test('isolated Operator UI change skips docs, client tests, and Go tests', () => {
  const steps = planChecks(['apps/operator/src/app/App.tsx'], {
    base: 'origin/main',
  });
  assert.deepEqual(
    steps.map((s) => s.id),
    ['biome', 'workspace', 'typecheck'],
  );
});

test('shared design-tokens change runs biome, workspace, client tests, and affected typecheck', () => {
  const steps = planChecks(['packages/design-tokens/src/colors.ts'], {
    base: 'origin/main',
  });
  assert.deepEqual(
    steps.map((s) => s.id),
    ['biome', 'workspace', 'client', 'typecheck'],
  );
});

test('single Go module change runs only targeted module go test', () => {
  const steps = planChecks(['backend/internal/modules/orders/service.go'], {
    base: 'origin/main',
  });
  assert.deepEqual(
    steps.map((s) => ({ id: s.id, args: s.args, cwd: s.cwd })),
    [
      {
        id: 'go-test',
        args: ['test', './internal/modules/orders/...'],
        cwd: 'backend',
      },
    ],
  );
});

test('shared backend change broadens to full go test ./...', () => {
  const steps = planChecks(['backend/internal/transport/server.go'], {
    base: 'origin/main',
  });
  assert.deepEqual(
    steps.map((s) => ({ id: s.id, args: s.args, cwd: s.cwd })),
    [{ id: 'go-test', args: ['test', './...'], cwd: 'backend' }],
  );
});

test('lint-only filters out generated, lock, and build outputs', () => {
  const steps = planChecks(
    [
      'packages/api-client/src/generated/api.generated.ts',
      'pnpm-lock.yaml',
      'apps/customer/dist/app.js',
      'apps/operator/src/app/App.tsx',
    ],
    { base: 'origin/main', lintOnly: true },
  );
  assert.equal(steps.length, 1);
  assert.deepEqual(steps[0].args, [
    'exec',
    'biome',
    'lint',
    '--no-errors-on-unmatched',
    'apps/operator/src/app/App.tsx',
  ]);
});

test('empty change list plans zero checks', () => {
  assert.deepEqual(planChecks([], { base: 'origin/main' }), []);
});

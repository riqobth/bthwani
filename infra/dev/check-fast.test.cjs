const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const {
  parseArgs,
  resolveBin,
  hasGitRef,
  resolveBase,
  parseGoList,
  resolveGoPackages,
  planChecks,
  runSteps,
  spawnStep,
  collectChangedFiles,
  main,
} = require('./check-fast.cjs');

const SAMPLE_GO_DEPS = [
  {
    importPath: 'bthwani/internal/modules/orders',
    dir: 'internal/modules/orders',
    deps: ['context'],
  },
  {
    importPath: 'bthwani/internal/modules/fulfillment',
    dir: 'internal/modules/fulfillment',
    deps: ['bthwani/internal/modules/orders'],
  },
  {
    importPath: 'bthwani/cmd/api',
    dir: 'cmd/api',
    deps: ['bthwani/internal/modules/fulfillment'],
  },
];

test('successful checks stay quiet and failures retain diagnostics', async (t) => {
  const log = t.mock.method(console, 'log', () => {});
  const error = t.mock.method(console, 'error', () => {});
  const step = { id: 'test', label: 'Test' };
  assert.equal((await runSteps([step], async () => ({ status: 0 }))).ok, true);
  assert.equal(log.mock.callCount() + error.mock.callCount(), 0);
  assert.equal((await runSteps([step], async () => ({ status: 1, output: 'problem' }))).ok, false);
  assert.match(error.mock.calls[0].arguments[0], /FAIL Test/);
  assert.equal(error.mock.calls[1].arguments[0], 'problem');
});

test('parseArgs parses flags and explicit base', () => {
  assert.deepEqual(
    parseArgs(['--lint-only', '--fetch', '--base=origin/main', '--dry-run']),
    {
      base: 'origin/main',
      fetch: true,
      lintOnly: true,
      typecheckOnly: false,
      dryRun: true,
    },
  );
  assert.deepEqual(parseArgs(['--typecheck-only']), {
    base: null,
    fetch: false,
    lintOnly: false,
    typecheckOnly: true,
    dryRun: false,
  });
});

test('resolveBin resolves absolute candidate paths and falls back cleanly', () => {
  assert.equal(
    resolveBin('git', null, ['/nope/git', '/usr/bin/git'], (p) => p === '/usr/bin/git'),
    '/usr/bin/git',
  );
  assert.equal(
    resolveBin('git', null, ['/nope/git'], () => false),
    'git',
  );
});

test('hasGitRef and resolveBase resolve git references cleanly', () => {
  assert.equal(hasGitRef('HEAD'), true);
  assert.equal(hasGitRef('refs/does-not-exist-check-fast'), false);
  assert.equal(resolveBase(() => false, 'custom/ref'), 'custom/ref');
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

test('parseGoList and resolveGoPackages include direct and indirect Go consumers', () => {
  const backendDir = path.resolve(__dirname, '../../backend');
  const parsed = parseGoList(
    `bthwani|${backendDir}|fmt\nbthwani/internal/modules/orders|${path.join(backendDir, 'internal/modules/orders')}|context\n`,
    backendDir,
  );
  assert.deepEqual(parsed, [
    { importPath: 'bthwani', dir: '.', deps: ['fmt'] },
    {
      importPath: 'bthwani/internal/modules/orders',
      dir: 'internal/modules/orders',
      deps: ['context'],
    },
  ]);
  assert.equal(parseGoList('', backendDir), null);
  assert.deepEqual(
    resolveGoPackages(
      ['backend/internal/modules/orders/service.go'],
      SAMPLE_GO_DEPS,
    ),
    ['./internal/modules/fulfillment', './internal/modules/orders'],
  );
  assert.deepEqual(
    resolveGoPackages(['backend/internal/transport/server.go'], SAMPLE_GO_DEPS),
    ['./...'],
  );
  assert.deepEqual(
    resolveGoPackages(['backend/internal/modules/orders/service.go'], null),
    ['./...'],
  );
});

test('SQL queries, migrations, DB tests and locked-migrate avoid unrelated broadening', () => {
  const sqlDeps = [
    {
      importPath: 'bthwani/internal/modules/logistics/internal/queries',
      dir: 'internal/modules/logistics/internal/queries',
      deps: ['context'],
    },
    {
      importPath: 'bthwani/internal/modules/logistics',
      dir: 'internal/modules/logistics',
      deps: ['bthwani/internal/modules/logistics/internal/queries'],
    },
  ];
  assert.deepEqual(
    planChecks(['backend/internal/modules/logistics/internal/queries/query.sql'], {
      base: 'origin/main',
      goPackageDeps: sqlDeps,
    }).map((s) => ({ id: s.id, args: s.args })),
    [{ id: 'go-test', args: ['test', './internal/modules/logistics', './internal/modules/logistics/internal/queries'] }],
  );
  assert.deepEqual(
    planChecks(['backend/database/tests/parcel_payload_attributes.sql'], { base: 'origin/main' }),
    [],
  );
  assert.deepEqual(
    planChecks(['backend/database/migrations/00200_parcel_payload_attributes.sql'], { base: 'origin/main' }).map((s) => s.id),
    ['schema-manifest'],
  );
  assert.deepEqual(
    planChecks(['tools/locked-migrate/verify.py'], { base: 'origin/main' }).map((s) => s.id),
    ['locked-migrate-syntax'],
  );
});

test('docs-only changes run only docs checks', () => {
  const steps = planChecks(['docs/DEVELOPMENT.md', 'specs/054-store-delivery-sources/tasks.md'], { base: 'origin/main' });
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

test('single Go module change resolves direct and indirect consumer Go packages', () => {
  const steps = planChecks(['backend/internal/modules/orders/service.go'], {
    base: 'origin/main',
    goPackageDeps: SAMPLE_GO_DEPS,
  });
  assert.deepEqual(
    steps.map((s) => ({ id: s.id, args: s.args, cwd: s.cwd })),
    [
      {
        id: 'go-test',
        args: [
          'test',
          './internal/modules/fulfillment',
          './internal/modules/orders',
        ],
        cwd: 'backend',
      },
    ],
  );
});

test('unknown file changes broaden safely to workspace, docs, client, and typecheck', () => {
  const steps = planChecks(['unknown-config.toml'], { base: 'origin/main' });
  assert.deepEqual(
    steps.map((s) => s.id),
    ['docs', 'workspace', 'client', 'typecheck'],
  );
});

test('known metadata files stay selective without unknown broadening', () => {
  const steps = planChecks(['.coderabbit.yaml', 'biome.json'], {
    base: 'origin/main',
  });
  assert.deepEqual(
    steps.map((s) => s.id),
    ['biome'],
  );
});

test('lint-only and typecheck-only flags filter cleanly', () => {
  const lintSteps = planChecks(
    [
      'packages/api-client/src/generated/api.generated.ts',
      'pnpm-lock.yaml',
      'apps/customer/dist/app.js',
      'apps/operator/src/app/App.tsx',
    ],
    { base: 'origin/main', lintOnly: true },
  );
  assert.equal(lintSteps.length, 1);
  assert.deepEqual(lintSteps[0].args, [
    'exec',
    'biome',
    'lint',
    '--no-errors-on-unmatched',
    'apps/operator/src/app/App.tsx',
  ]);
  const tcSteps = planChecks([], { base: 'origin/main', typecheckOnly: true });
  assert.deepEqual(tcSteps[0].args, [
    'exec',
    'nx',
    'affected',
    '-t',
    'typecheck',
    '--base=origin/main',
  ]);
  assert.deepEqual(planChecks([], { base: 'origin/main' }), []);
});

test('runSteps, spawnStep, collectChangedFiles, and dry-run main execute cleanly', async () => {
  const order = [];
  const okRun = await runSteps(
    [
      { id: 'biome', label: 'Biome lint' },
      { id: 'docs', label: 'Docs' },
      { id: 'workspace', label: 'Workspace' },
    ],
    async (step) => {
      order.push(step.id);
      return { status: 0, output: '' };
    },
    2,
  );
  assert.equal(okRun.ok, true);
  assert.equal(order[0], 'biome');
  assert.deepEqual(order.slice(1).sort(), ['docs', 'workspace']);

  const failBiome = await runSteps(
    [
      { id: 'biome', label: 'Biome lint' },
      { id: 'docs', label: 'Docs' },
    ],
    async (step) => ({
      status: step.id === 'biome' ? 1 : 0,
      output: 'lint error',
    }),
  );
  assert.equal(failBiome.ok, false);
  assert.equal(failBiome.results.length, 1);

  const failWorker = await runSteps(
    [{ id: 'docs', label: 'Docs' }],
    async () => ({ status: 2, output: 'docs failed' }),
  );
  assert.equal(failWorker.ok, false);
  assert.equal((await runSteps([], async () => ({ status: 0 }))).ok, true);

  const okSpawn = await spawnStep({
    cmd: process.execPath,
    args: ['-e', 'console.log("hi"); console.error("err")'],
  });
  assert.equal(okSpawn.status, 0);
  assert.match(okSpawn.output, /hi/);
  const errSpawn = await spawnStep({
    cmd: 'nonexistent-bthwani-bin-xyz',
    args: [],
  });
  assert.notEqual(errSpawn.status, 0);

  assert.ok(Array.isArray(collectChangedFiles('HEAD')));
  assert.equal(await main(['--dry-run', '--base=HEAD']), 0);
});

test('a gateway edit does not select docs or application suites', () => {
  assert.deepEqual(planChecks(['infra/dev/gateway/main.go']).map(x => x.id), ['gateway-test']);
});

test('a development Python test edit selects only that owner test', () => {
  const steps = planChecks(['infra/dev/test_live_preflight.py']);
  assert.deepEqual(steps.map(x => x.id), ['dev-python-tests']);
  assert.equal(steps[0].args.at(-1), 'test_live_preflight.py');
});

test('a Go test edit selects its package without loading the application graph', () => {
  assert.deepEqual(resolveGoPackages(['backend/cmd/api/identity_test.go']), ['./cmd/api']);
});

test('a theme-only edit does not compile or run product client tests', () => {
  const step = planChecks(['packages/design-tokens/src/colors.ts']).find(x => x.id === 'client');
  assert.deepEqual(step.args, ['test:client', 'theme']);
});

test('a feature-only edit does not run the theme suite', () => {
  const step = planChecks(['apps/customer/src/features/cart/cart.ts']).find(x => x.id === 'client');
  assert.deepEqual(step.args, ['test:client', 'client']);
});

test('client test-only edits compile and run only their selected tests', () => {
  const tests = [
    'apps/customer/src/features/cart/cart.test.cjs',
    'apps/merchant/src/features/catalog/catalog-attempt.test.cjs',
  ];
  const step = planChecks(tests).find(x => x.id === 'client');
  assert.deepEqual(step.args, ['test:client', 'focused', ...tests]);
  assert.deepEqual(planChecks(tests).map(x => x.id), ['biome', 'client']);
  const mixed = planChecks([...tests, 'apps/customer/src/features/cart/cart.ts']);
  assert.deepEqual(mixed.find(x => x.id === 'client').args, ['test:client', 'client']);
  const unknown = planChecks(['packages/ui-expo/src/new.test.cjs']);
  assert.deepEqual(unknown.find(x => x.id === 'client').args, ['test:client', 'client']);
});

test('Customer service request changes run their client checks', () => {
  const entry = 'apps/customer/src/features/service-requests/enterprise-request-state.test.cjs';
  assert.deepEqual(planChecks([entry]).find(x => x.id === 'client').args, ['test:client', 'focused', entry]);
  assert.deepEqual(
    planChecks(['apps/customer/src/features/service-requests/EnterpriseRequestDetail.tsx'])
      .find(x => x.id === 'client').args,
    ['test:client', 'client'],
  );
});

test('Operator parcel policy and service recovery select their owner tests', () => {
  const policy = 'apps/operator/src/features/logistics/parcel-policy-state.test.cjs';
  const service = 'apps/operator/src/features/services/service-write-checkpoint.test.cjs';
  const execution = 'apps/operator/src/features/services/service-execution-checkpoint.test.cjs';
  const correspondence = 'apps/customer/src/features/service-requests/service-correspondence.checks.cjs';
  for (const [source, expected] of [
    ['apps/operator/src/features/logistics/ParcelPolicyPanel.tsx', policy],
    ['apps/operator/src/features/logistics/parcel-policy-state.ts', policy],
    ['apps/operator/src/features/services/ServicePolicyPanel.tsx', service],
    ['apps/operator/src/features/services/ServiceRequestsPanel.tsx', [service, execution, correspondence]],
    ['apps/operator/src/features/services/ServiceCorrespondence.tsx', correspondence],
    ['apps/customer/src/features/service-requests/ServiceCorrespondence.tsx', correspondence],
    ['apps/operator/src/features/services/ServiceWriteRecovery.tsx', service],
    ['apps/operator/src/features/services/service-write-checkpoint.ts', service],
    ['apps/operator/src/features/services/service-execution-checkpoint.ts', execution],
    ['apps/operator/src/features/services/service-request-navigation.ts', execution],
    ['apps/operator/src/features/services/use-service-execution.ts', execution],
  ]) {
    const steps = planChecks([source]);
    assert.deepEqual(steps.map(s => s.id), ['biome', 'workspace', 'client', 'typecheck']);
    assert.deepEqual(steps.find(s => s.id === 'client').args, ['test:client', 'focused', ...[expected].flat()]);
  }
  const mixed = planChecks([
    'apps/operator/src/features/services/ServicePolicyPanel.tsx',
    'apps/operator/src/features/services/service-write-checkpoint.ts',
    'apps/operator/src/features/logistics/ParcelPolicyPanel.tsx',
    policy,
  ]);
  assert.deepEqual(mixed.find(s => s.id === 'client').args, ['test:client', 'focused', service, policy]);
  assert.deepEqual(planChecks([policy, service]).map(s => s.id), ['biome', 'client']);
  assert.deepEqual(
    planChecks(['apps/operator/src/features/services/NewFeature.tsx']).find(s => s.id === 'client').args,
    ['test:client', 'client'],
  );
});

test('large failure output keeps the opening error and final result without dumping repeated lines', async () => {
  const result = await spawnStep({
    cmd: process.execPath,
    args: ['-e', 'console.error("INITIAL ERROR"); console.error("noise".repeat(100000)); console.error("FINAL ERROR"); process.exitCode = 2'],
  });
  assert.equal(result.status, 2);
  assert.match(result.output, /INITIAL ERROR/);
  assert.match(result.output, /FINAL ERROR/);
  assert.match(result.output, /characters omitted/);
  assert.ok(result.output.length < 17000);
});

test('Go entrypoint edits do not retest the entire backend', () => {
  assert.deepEqual(resolveGoPackages(['backend/cmd/api/main.go'], SAMPLE_GO_DEPS), ['./cmd/api']);
});

test('Go changes cover packages importing the changed package only from tests', () => {
  const deps = [
    ...SAMPLE_GO_DEPS,
    { importPath: 'bthwani/internal/testutil', dir: 'internal/testutil', deps: ['bthwani/internal/modules/orders'] },
    { importPath: 'bthwani/internal/other', dir: 'internal/other', deps: [] },
    // Native go list -test supplies transitive dependencies for the test variant.
    { importPath: 'bthwani/internal/other', dir: 'internal/other', deps: ['bthwani/internal/testutil', 'bthwani/internal/modules/orders'] },
    { importPath: 'bthwani/internal/independent', dir: 'internal/independent', deps: [] },
  ];
  assert.deepEqual(resolveGoPackages(['backend/internal/modules/orders/service.go'], deps), [
    './internal/modules/fulfillment',
    './internal/modules/orders',
    './internal/other',
    './internal/testutil',
  ]);
});

test('a removed Go package in a mixed diff retains the safe fallback', () => {
  assert.deepEqual(resolveGoPackages([
    'backend/internal/modules/orders/service.go',
    'backend/internal/modules/deleted/service.go',
  ], SAMPLE_GO_DEPS), ['./...']);
});

test('Go list parser normalizes test variants without dropping their transitive dependencies', () => {
  const dir = path.resolve(__dirname, '../../backend');
  assert.deepEqual(parseGoList(
    `example/a [example/a.test]|${path.join(dir, 'internal/a')}|example/b [example/a.test],context\n`,
    dir,
  ), [{ importPath: 'example/a', dir: 'internal/a', deps: ['example/b', 'context'] }]);
});

const { execFileSync, spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '../..');
const CLIENT_TESTS = new Set(require('./client-tests.json').client);
const OPERATOR_POLICY_TEST = 'apps/operator/src/features/logistics/parcel-policy-state.test.cjs';
const OPERATOR_SERVICE_TEST = 'apps/operator/src/features/services/service-write-checkpoint.test.cjs';
const OPERATOR_EXECUTION_TEST = 'apps/operator/src/features/services/service-execution-checkpoint.test.cjs';
const CORRESPONDENCE_TEST = 'apps/customer/src/features/service-requests/service-correspondence.checks.cjs';
// These sources have bounded, independently executable state tests.
const OPERATOR_SOURCE_TESTS = new Map([
  ['apps/operator/src/features/logistics/ParcelPolicyPanel.tsx', OPERATOR_POLICY_TEST],
  ['apps/operator/src/features/logistics/parcel-policy-state.ts', OPERATOR_POLICY_TEST],
  ['apps/operator/src/features/services/ServicePolicyPanel.tsx', OPERATOR_SERVICE_TEST],
  ['apps/operator/src/features/services/ServiceRequestsPanel.tsx', [OPERATOR_SERVICE_TEST, OPERATOR_EXECUTION_TEST, CORRESPONDENCE_TEST]],
  ['apps/operator/src/features/services/ServiceCorrespondence.tsx', CORRESPONDENCE_TEST],
  ['apps/customer/src/features/service-requests/ServiceCorrespondence.tsx', CORRESPONDENCE_TEST],
  ['apps/operator/src/features/services/ServiceWriteRecovery.tsx', OPERATOR_SERVICE_TEST],
  ['apps/operator/src/features/services/service-write-checkpoint.ts', OPERATOR_SERVICE_TEST],
  ['apps/operator/src/features/services/service-execution-checkpoint.ts', OPERATOR_EXECUTION_TEST],
  ['apps/operator/src/features/services/service-request-navigation.ts', OPERATOR_EXECUTION_TEST],
  ['apps/operator/src/features/services/use-service-execution.ts', OPERATOR_EXECUTION_TEST],
]);
const ROOT_BUILD_FILES = new Set([
  'package.json',
  'pnpm-lock.yaml',
  'pnpm-workspace.yaml',
  'nx.json',
]);
const LINTABLE_EXT = /\.(?:ts|tsx|mts|cts|js|jsx|mjs|cjs|json|css)$/i;
const LINT_EXCLUDED = [
  /^(?:.*\/)?(?:dist|coverage)\//,
  /^packages\/api-client\/src\/generated\//,
  /^backend\/contracts\/http\/openapi\.json$/,
  /^pnpm-lock\.yaml$/,
  /^infra\/dev\/migrations\.sha256$/,
];
const SAFE_NON_CODE = [
  /^(?:\.coderabbit\.yaml|README\.md|THIRD_PARTY_NOTICES\.md|sonar-project\.properties|biome\.json)$/,
  /^\.github\//,
  /^postman\//,
  /^tests\/journeys\//,
];

function parseArgs(argv) {
  const opts = {
    base: null,
    fetch: false,
    lintOnly: false,
    typecheckOnly: false,
    dryRun: false,
  };
  for (const arg of argv) {
    if (arg === '--lint-only') opts.lintOnly = true;
    else if (arg === '--typecheck-only') opts.typecheckOnly = true;
    else if (arg === '--dry-run') opts.dryRun = true;
    else if (arg === '--fetch') opts.fetch = true;
    else if (arg.startsWith('--base=')) opts.base = arg.slice('--base='.length);
  }
  return opts;
}

function resolveBin(name, envVar, candidates, exists = fs.existsSync) {
  const fromEnv = envVar ? process.env[envVar] : '';
  if (fromEnv && path.isAbsolute(fromEnv) && exists(fromEnv)) return fromEnv;
  for (const candidate of candidates) {
    if (exists(candidate)) return candidate;
  }
  return name;
}

const GIT_BIN = resolveBin('git', 'BTHWANI_GIT', [
  '/usr/bin/git',
  '/bin/git',
  '/usr/local/bin/git',
]);
const GO_BIN = resolveBin('go', 'BTHWANI_GO', [
  '/usr/local/go/bin/go',
  '/usr/bin/go',
  '/usr/local/bin/go',
]);
const lexCompare = (a, b) => (a < b ? -1 : a > b ? 1 : 0);

function hasGitRef(ref) {
  return (
    spawnSync(GIT_BIN, ['rev-parse', '--verify', '--quiet', ref], {
      cwd: ROOT,
      stdio: 'ignore',
    }).status === 0
  );
}

/** Prefer origin/main so impact checks do not rely on a stale local main. */
function resolveBase(hasRef = hasGitRef, explicitBase = null) {
  if (explicitBase) return explicitBase;
  if (hasRef('origin/main')) return 'origin/main';
  if (hasRef('main')) return 'main';
  return 'HEAD';
}

function isLintable(file) {
  return (
    LINTABLE_EXT.test(file) && !LINT_EXCLUDED.some((re) => re.test(file))
  );
}

function isSafeNonCode(file) {
  return SAFE_NON_CODE.some((re) => re.test(file));
}

// Native test variants decorate paths with the test binary in brackets.
const sourceImport = importPath => importPath.split(' [', 1)[0];

function parseGoList(stdout, backendDir) {
  if (!stdout) return null;
  return stdout
    .split(/\r?\n/)
    .filter(Boolean)
    .map((line) => {
      const [importPath, absDir, depsRaw] = line.split('|');
      const rel = path.relative(backendDir, absDir).replace(/\\/g, '/');
      return {
        importPath: sourceImport(importPath),
        dir: rel || '.',
        deps: depsRaw ? depsRaw.split(',').map(sourceImport) : [],
      };
    })
    .filter(pkg => pkg.dir !== '..' && !pkg.dir.startsWith('../'));
}

/** Resolve direct and indirect Go consumer packages from `go list` metadata. */
function resolveGoPackages(backendGoFiles, packageDeps) {
  // Test-only edits do not change the packages imported by other consumers.
  if (backendGoFiles.length && backendGoFiles.every(file => file.endsWith('_test.go'))) {
    const dirs = backendGoFiles.map(file => path.posix.dirname(file.slice('backend/'.length)));
    return [...new Set(dirs.map(dir => dir === '.' ? dir : `./${dir}`))].sort(lexCompare);
  }
  if (!packageDeps?.length) return ['./...'];
  const changedDirs = new Set();
  for (const file of backendGoFiles) {
    if (file.endsWith('.go')) {
      changedDirs.add(path.posix.dirname(file.slice('backend/'.length)));
      continue;
    }
    const moduleSqlMatch = file.match(/^backend\/(internal\/modules\/[^/]+)\/internal\/queries\/[^/]+\.sql$/);
    if (moduleSqlMatch) {
      changedDirs.add(`${moduleSqlMatch[1]}/internal/queries`);
      continue;
    }
    return ['./...'];
  }
  const directImports = new Set(
    packageDeps
      .filter((pkg) => changedDirs.has(pkg.dir))
      .map((pkg) => pkg.importPath),
  );
  const knownDirs = new Set(packageDeps.map(pkg => pkg.dir));
  if ([...changedDirs].some(dir => !knownDirs.has(dir))) return ['./...'];

  const affectedDirs = new Set();
  for (const pkg of packageDeps) {
    const isDirect = directImports.has(pkg.importPath);
    const isConsumer = pkg.deps.some((dep) => directImports.has(dep));
    if (isDirect || isConsumer) {
      affectedDirs.add(pkg.dir === '.' ? '.' : `./${pkg.dir}`);
    }
  }
  return affectedDirs.size ? [...affectedDirs].sort(lexCompare) : ['./...'];
}

/** Compute only the checks justified by changed files, consumers, and safe fallbacks. */
function planChecks(files, options = {}) {
  const base = options.base || 'main';
  const existingFiles = options.existingFiles || null;
  const lintFiles = files.filter(
    (file) => isLintable(file) && (!existingFiles || existingFiles.has(file)),
  );

  if (options.lintOnly) {
    return lintFiles.length
      ? [
          {
            id: 'biome',
            label: 'Biome lint',
            cmd: 'pnpm',
            args: [
              'exec',
              'biome',
              'lint',
              '--no-errors-on-unmatched',
              ...lintFiles,
            ],
          },
        ]
      : [];
  }

  if (options.typecheckOnly) {
    return [
      {
        id: 'typecheck',
        label: 'Nx affected typecheck',
        cmd: 'pnpm',
        args: ['exec', 'nx', 'affected', '-t', 'typecheck', `--base=${base}`],
      },
    ];
  }

  const moduleSqlFile = (file) =>
    /^backend\/internal\/modules\/[^/]+\/internal\/queries\/[^/]+\.sql$/.test(file);
  const dbMigrationFile = (file) =>
    /^backend\/database\/migrations\/[^/]+\.sql$/.test(file);
  const dbTestFile = (file) =>
    /^backend\/database\/(?:tests|benchmarks)\//.test(file) ||
    file === 'infra/dev/delivery-demo.sql';
  const liveMetaFile = (file) =>
    file === 'backend/.air.toml' ||
    file === 'backend/sqlc.yaml' ||
    file === 'infra/dev/migrations.sha256' ||
    file === 'infra/dev/client-tests.json';
  const lockedMigrateFile = (file) =>
    /^tools\/locked-migrate\//.test(file);
  const docsFile = (file) =>
    /^docs\//.test(file) ||
    (/^tools\//.test(file) && !lockedMigrateFile(file)) ||
    /^specs\/.+\.md$/.test(file) ||
    file === 'README.md' ||
    file === 'AGENTS.md' ||
    file === 'SECURITY.md';
  const workspaceFile = (file) =>
    ROOT_BUILD_FILES.has(file) ||
    /^(?:apps|packages)\//.test(file) ||
    /^infra\/dev\/check-workspace/.test(file);
  const gatewayFile = (file) => /^infra\/dev\/gateway\/[^/]+\.go$/.test(file);
  const devPythonFile = (file) => /^infra\/dev\/[^/]+\.py$/.test(file);
  const ciCoverageFile = (file) => /^tools\/(?:test_)?ci_coverage_origin\.py$/.test(file);
  const fastSelfFile = (file) => /^infra\/dev\/check-fast/.test(file);
  const clientFile = (file) =>
    ROOT_BUILD_FILES.has(file) ||
    /^apps\/operator\/src\/features\/services\//.test(file) ||
    OPERATOR_SOURCE_TESTS.has(file) ||
    file === OPERATOR_POLICY_TEST ||
    /^(?:packages\/(?:api-client|ui-expo|experience)\/|apps\/captain\/src\/features\/delivery\/|apps\/merchant\/src\/features\/(?:catalog|inventory|agreements|stores|auth|orders)\/|apps\/customer\/src\/features\/(?:discovery|cart|checkout|stores|service-requests)\/)/.test(
      file,
    ) ||
    file ===
      'tests/journeys/merchant-store-access/qualification/verify-client.sh';
  const themeFile = (file) =>
    ROOT_BUILD_FILES.has(file) ||
    /^(?:packages\/(?:brand|design-tokens)\/|apps\/operator\/src\/ui\/)/.test(file) ||
    file === 'tests/journeys/merchant-store-access/qualification/verify-client.sh';
  const jsWorkspaceFile = (file) =>
    ROOT_BUILD_FILES.has(file) ||
    /^(?:apps|packages)\//.test(file) ||
    file === 'backend/contracts/http/openapi.json';
  const backendGoFile = (file) =>
    /^backend\/.*\.go$/.test(file) ||
    moduleSqlFile(file) ||
    file === 'backend/go.mod' ||
    file === 'backend/go.sum' ||
    /^backend\/database\/queries\//.test(file) ||
    file === 'backend/contracts/http/openapi.json';

  const unknownChanged = files.some(
    (file) =>
      !docsFile(file) &&
      !lockedMigrateFile(file) &&
      !dbMigrationFile(file) &&
      !dbTestFile(file) &&
      !liveMetaFile(file) &&
      !gatewayFile(file) &&
      !devPythonFile(file) &&
      !workspaceFile(file) &&
      !fastSelfFile(file) &&
      !clientFile(file) &&
      !jsWorkspaceFile(file) &&
      !backendGoFile(file) &&
      !isSafeNonCode(file),
  );

  // Restrict known Operator sources to their owner tests. Other source edits
  // retain the full suite until their consumers are known.
  const testsOnly = files.length > 0 && files.every(file => CLIENT_TESTS.has(file));
  const focusedClientTests = !unknownChanged && !files.some(themeFile) && files.length &&
    files.every(file => CLIENT_TESTS.has(file) || OPERATOR_SOURCE_TESTS.has(file))
    ? [...new Set(files.flatMap(file => OPERATOR_SOURCE_TESTS.get(file) || file))] : null;
  const steps = [];
  if (lintFiles.length) {
    steps.push({
      id: 'biome',
      label: 'Biome lint',
      cmd: 'pnpm',
      args: ['exec', 'biome', 'lint', '--no-errors-on-unmatched', ...lintFiles],
    });
  }
  if (unknownChanged || files.some(file => docsFile(file) && !ciCoverageFile(file))) {
    steps.push({
      id: 'docs',
      label: 'Docs & tools checks',
      cmd: 'pnpm',
      args: ['check:docs'],
    });
  }
  if (unknownChanged || (!testsOnly && files.some(workspaceFile))) {
    steps.push({
      id: 'workspace',
      label: 'Workspace guard',
      cmd: 'pnpm',
      args: ['check:workspace'],
    });
  }
  if (files.some(gatewayFile)) {
    steps.push({
      id: 'gateway-test', label: 'Development gateway tests', cmd: 'go',
      args: ['test', 'infra/dev/gateway/main.go', 'infra/dev/gateway/main_test.go'],
    });
  }
  const pythonFiles = files.filter(devPythonFile);
  if (pythonFiles.length) {
    const singleTest = pythonFiles.length === 1 && path.posix.basename(pythonFiles[0]).startsWith('test_') &&
      (!existingFiles || existingFiles.has(pythonFiles[0]));
    steps.push({
      id: 'dev-python-tests', label: 'Development Python tests', cmd: 'python3',
      args: ['-B', '-m', 'unittest', 'discover', '-s', 'infra/dev', '-p',
        singleTest ? path.posix.basename(pythonFiles[0]) : 'test_*.py'],
    });
  }
  if (files.some(ciCoverageFile)) {
    steps.push({
      id: 'ci-coverage-test', label: 'CI coverage provenance tests', cmd: 'python3',
      args: ['-B', '-m', 'unittest', 'discover', '-s', 'tools', '-p', 'test_ci_coverage_origin.py'],
    });
  }
  if (files.some(file => dbMigrationFile(file) || file === 'infra/dev/migrations.sha256')) {
    steps.push({
      id: 'schema-manifest',
      label: 'Schema manifest check',
      cmd: 'python3',
      args: ['-B', '-c', "import sys; sys.path.insert(0,'infra/dev'); from build import check_schema; from pathlib import Path; check_schema(Path('backend'), Path('infra/dev/migrations.sha256'))"],
    });
  }
  if (files.some(lockedMigrateFile)) {
    const existingMigratePy = files.filter(
      file => lockedMigrateFile(file) && file.endsWith('.py') && (!existingFiles || existingFiles.has(file)),
    );
    if (existingMigratePy.length) {
      steps.push({
        id: 'locked-migrate-syntax',
        label: 'Locked-migrate Python syntax check',
        cmd: 'python3',
        args: ['-B', '-m', 'py_compile', ...existingMigratePy],
      });
    }
  }
  if (files.some(fastSelfFile)) {
    steps.push({
      id: 'check-fast-test',
      label: 'Fast checker unit tests',
      cmd: 'node',
      args: ['--test', 'infra/dev/check-fast.test.cjs'],
    });
  }
  const runClient = unknownChanged || files.some(clientFile);
  const runTheme = unknownChanged || files.some(themeFile);
  if (runClient || runTheme) {
    const suite = runClient && runTheme ? 'all' : runClient ? 'client' : 'theme';
    steps.push({
      id: 'client',
      label: suite === 'all' ? 'Client & theme tests' : suite === 'client' ? 'Client tests' : 'Theme tests',
      cmd: 'pnpm',
      args: focusedClientTests ? ['test:client', 'focused', ...focusedClientTests]
        : suite === 'all' ? ['test:client'] : ['test:client', suite],
    });
  }
  if (unknownChanged || (!testsOnly && files.some(jsWorkspaceFile))) {
    steps.push({
      id: 'typecheck',
      label: 'Nx affected typecheck',
      cmd: 'pnpm',
      args: ['exec', 'nx', 'affected', '-t', 'typecheck', `--base=${base}`],
    });
  }

  const backendGoFiles = files.filter(backendGoFile);
  if (backendGoFiles.length) {
    const pkgs = resolveGoPackages(backendGoFiles, options.goPackageDeps);
    steps.push({
      id: 'go-test',
      label:
        pkgs.length === 1 && pkgs[0] === './...'
          ? 'Go backend tests'
          : `Go affected tests (${pkgs.length} packages)`,
      cmd: 'go',
      args: ['test', ...pkgs],
      cwd: 'backend',
    });
  }
  return steps;
}

/** Run Biome first for fast feedback, then independent checks with bounded concurrency. */
async function runSteps(steps, runner, concurrency = 3) {
  if (!steps.length) return { ok: true, results: [] };
  const results = [];
  const runOne = async (step) => {
    const start = Date.now();
    const res = await runner(step);
    const ms = Date.now() - start;
    const ok = res.status === 0;
    results.push({ id: step.id, label: step.label, ok, ms, output: res.output });
    console.log(`${ok ? 'PASS' : 'FAIL'} ${step.label} (${ms}ms)`);
    if (!ok && res.output) console.error(res.output.trimEnd());
    return ok;
  };

  let remaining = steps;
  if (steps[0].id === 'biome') {
    const ok = await runOne(steps[0]);
    if (!ok) return { ok: false, results };
    remaining = steps.slice(1);
  }

  let index = 0;
  let allOk = true;
  const workerCount = Math.min(concurrency, remaining.length);
  await Promise.all(
    Array.from({ length: workerCount }, async () => {
      while (index < remaining.length) {
        const current = remaining[index++];
        if (!(await runOne(current))) allOk = false;
      }
    }),
  );
  return { ok: allOk, results };
}

function spawnStep(step) {
  return new Promise((resolve) => {
    const cwd = step.cwd ? path.join(ROOT, step.cwd) : ROOT;
    const child = spawn(step.cmd, step.args, { cwd });
    const headLimit = 4000;
    const tailLimit = 12000;
    let head = '';
    let tail = '';
    let length = 0;
    function collect(chunk) {
      length += chunk.length;
      const prefix = chunk.slice(0, headLimit - head.length);
      head += prefix;
      tail = (tail + chunk.slice(prefix.length)).slice(-tailLimit);
    }
    child.stdout.setEncoding('utf8').on('data', collect);
    child.stderr.setEncoding('utf8').on('data', collect);
    child.on('close', (code) => {
      const omitted = length - head.length - tail.length;
      const note = omitted > 0
        ? `\n… ${omitted} characters omitted. Run ${JSON.stringify([step.cmd, ...step.args])} directly for full diagnostics. …\n`
        : '';
      resolve({ status: code ?? 1, output: head + note + tail });
    });
    child.on('error', (err) => resolve({ status: 1, output: err.message }));
  });
}

function loadGoPackageDeps() {
  const backendDir = path.join(ROOT, 'backend');
  const res = spawnSync(
    GO_BIN,
    ['list', '-test', '-f', '{{.ImportPath}}|{{.Dir}}|{{join .Deps ","}}', './...'],
    { cwd: backendDir, encoding: 'utf8', timeout: 15000, maxBuffer: 8 * 1024 * 1024 },
  );
  return res.status === 0 ? parseGoList(res.stdout, backendDir) : null;
}

function collectChangedFiles(base) {
  const seen = new Set();
  for (const args of [
    ['diff', '--name-only', `${base}...HEAD`],
    ['diff', '--name-only', '--cached'],
    ['diff', '--name-only'],
    ['ls-files', '--others', '--exclude-standard'],
  ]) {
    const out = execFileSync(GIT_BIN, args, { cwd: ROOT, encoding: 'utf8' });
    for (const line of out.split(/\r?\n/)) {
      const clean = line.trim().replace(/\\/g, '/');
      if (clean) seen.add(clean);
    }
  }
  return [...seen].sort(lexCompare);
}

async function main(argv = process.argv.slice(2)) {
  const opts = parseArgs(argv);
  if (opts.fetch) {
    spawnSync(GIT_BIN, ['fetch', '--quiet', 'origin', 'main'], {
      cwd: ROOT,
      stdio: 'ignore',
    });
  }
  const base = resolveBase(hasGitRef, opts.base);
  const files = collectChangedFiles(base);
  const existingFiles = new Set(
    files.filter((file) => fs.existsSync(path.join(ROOT, file))),
  );
  const needsGoDeps =
    !opts.lintOnly &&
    !opts.typecheckOnly &&
    files.some(file =>
      (/^backend\/.+\.go$/.test(file) && !file.endsWith('_test.go')) ||
      /^backend\/internal\/modules\/[^/]+\/internal\/queries\/[^/]+\.sql$/.test(file),
    );
  const goPackageDeps = needsGoDeps ? loadGoPackageDeps() : null;
  const steps = planChecks(files, {
    ...opts,
    base,
    existingFiles,
    goPackageDeps,
  });

  if (files.some(file => /^backend\/database\/(?:migrations|tests)\//.test(file) || /^tools\/locked-migrate\//.test(file))) {
    console.log('NOTE Full isolated migration qualification (python3 -B tools/locked-migrate/verify.py) is run at qualification/PR time, not by check:live.');
  }

  if (!steps.length) {
    console.log('check:fast: no affected checks for current changes');
    return 0;
  }
  if (opts.dryRun) {
    for (const step of steps) {
      console.log(`> ${step.label}: ${step.cmd} ${step.args.join(' ')}`);
    }
    return 0;
  }
  const { ok } = await runSteps(steps, spawnStep);
  return ok ? 0 : 1;
}

module.exports = {
  parseArgs,
  resolveBin,
  hasGitRef,
  resolveBase,
  isLintable,
  parseGoList,
  resolveGoPackages,
  planChecks,
  runSteps,
  spawnStep,
  collectChangedFiles,
  main,
};
if (require.main === module) {
  main().then(
    (code) => {
      if (code) process.exitCode = code;
    },
    (err) => {
      console.error(err);
      process.exitCode = 1;
    },
  );
}

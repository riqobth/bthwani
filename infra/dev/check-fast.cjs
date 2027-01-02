const { execFileSync, spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');

const ROOT = path.resolve(__dirname, '../..');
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
];
const SAFE_NON_CODE = [
  /^(?:\.coderabbit\.yaml|README\.md|THIRD_PARTY_NOTICES\.md|sonar-project\.properties|biome\.json)$/,
  /^\.github\//,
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

function parseGoList(stdout, backendDir) {
  if (!stdout) return null;
  return stdout
    .split(/\r?\n/)
    .filter(Boolean)
    .map((line) => {
      const [importPath, absDir, depsRaw] = line.split('|');
      const rel = path.relative(backendDir, absDir).replace(/\\/g, '/');
      return {
        importPath,
        dir: rel || '.',
        deps: depsRaw ? depsRaw.split(',') : [],
      };
    })
    .filter(pkg => pkg.dir !== '..' && !pkg.dir.startsWith('../'));
}

/** Resolve direct and indirect Go consumer packages from `go list` metadata. */
function resolveGoPackages(backendGoFiles, packageDeps) {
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
  const databaseFixtureFile = file =>
    /^backend\/internal\/modules\/[^/]+\/testdata\/.*\.sql$/.test(file);
  const liveMetaFile = (file) =>
    file === 'backend/.air.toml' ||
    file === 'backend/sqlc.yaml' ||
    file === 'backend/sqlc-version' ||
    file === 'backend/database/migrations.sha256';
  const lockedMigrateFile = (file) =>
    /^tools\/locked-migrate\//.test(file);
  const verificationToolFile = file =>
    ['tools/verify-database.py', 'tools/generate-sqlc.py', 'tools/check-openapi-bindings.py'].includes(file);
  const docsFile = (file) =>
    /^docs\//.test(file) ||
    (/^tools\//.test(file) && !lockedMigrateFile(file) &&
      !['tools/verify-database.py', 'tools/generate-sqlc.py', 'tools/check-openapi-bindings.py'].includes(file)) ||
    file === 'README.md' ||
    file === 'AGENTS.md' ||
    file === 'SECURITY.md';
  const workspaceFile = (file) =>
    ROOT_BUILD_FILES.has(file) ||
    /^(?:apps|packages)\//.test(file) ||
    /^infra\/dev\/check-workspace/.test(file);
  const devGoToolFile = (file) =>
    /^infra\/dev\/(?:gateway|local-bridge)\/[^/]+\.go$/.test(file) ||
    file === 'infra/dev/identity/mail-sink.go';
  const devPythonFile = (file) => /^infra\/(?:dev|ci)\/[^/]+\.py$/.test(file);
  const jsWorkspaceFile = (file) =>
    ROOT_BUILD_FILES.has(file) ||
    /^(?:apps|packages)\//.test(file) ||
    file === 'backend/contracts/http/openapi.json';
  const backendGoFile = (file) =>
    /^backend\/.*\.go$/.test(file) ||
    moduleSqlFile(file) ||
    file === 'backend/go.mod' ||
    file === 'backend/go.sum' ||
    file === 'backend/contracts/http/openapi.json';

  const unknownChanged = files.some(
    (file) =>
      !docsFile(file) &&
      !verificationToolFile(file) &&
      !lockedMigrateFile(file) &&
      !dbMigrationFile(file) &&
      !databaseFixtureFile(file) &&
      !liveMetaFile(file) &&
      !devGoToolFile(file) &&
      !devPythonFile(file) &&
      !workspaceFile(file) &&
      !jsWorkspaceFile(file) &&
      !backendGoFile(file) &&
      !isSafeNonCode(file),
  );

  const steps = [];
  if (lintFiles.length) {
    steps.push({
      id: 'biome',
      label: 'Biome lint',
      cmd: 'pnpm',
      args: ['exec', 'biome', 'lint', '--no-errors-on-unmatched', ...lintFiles],
    });
  }
  if (files.some(jsWorkspaceFile) || files.includes('infra/dev/check-fast.cjs')) {
    const broadUnitTests = files.some(
      (file) =>
        ROOT_BUILD_FILES.has(file) ||
        file === 'infra/dev/check-fast.cjs' ||
        file === 'backend/contracts/http/openapi.json',
    );
    steps.push({
      id: 'workspace-unit-tests',
      label: broadUnitTests ? 'Workspace unit tests' : 'Nx affected unit tests',
      cmd: 'pnpm',
      args: broadUnitTests
        ? ['exec', 'nx', 'run-many', '-t', 'check:unit']
        : ['exec', 'nx', 'affected', '-t', 'check:unit', `--base=${base}`],
    });
  }
  if (files.includes('infra/dev/check-fast.cjs') || files.includes('infra/dev/check-fast.test.cjs')) {
    steps.push({
      id: 'check-selection-tests', label: 'Check selection tests', cmd: process.execPath,
      args: ['--test', 'infra/dev/check-fast.test.cjs'],
    });
  }
  if (files.some(file => file.startsWith('.github/workflows/') || file.startsWith('.github/actions/') ||
      /^infra\/ci\//.test(file))) {
    steps.push({
      id: 'ci-gate-tests', label: 'CI gate tests', cmd: 'python3',
      args: ['-B', '-m', 'unittest', 'discover', '-s', 'infra/ci', '-p', 'test_*.py'],
    });
  }
  if (unknownChanged || files.some(docsFile)) {
    steps.push({
      id: 'docs',
      label: 'Docs & tools checks',
      cmd: 'pnpm',
      args: ['check:docs'],
    });
  }
  if (unknownChanged || files.some(workspaceFile)) {
    steps.push({
      id: 'workspace',
      label: 'Workspace guard',
      cmd: 'pnpm',
      args: ['check:workspace'],
    });
  }
  const devGoTools = new Set();
  for (const file of files) {
    if (/^infra\/dev\/gateway\/[^/]+\.go$/.test(file)) devGoTools.add('infra/dev/gateway/main.go');
    else if (/^infra\/dev\/local-bridge\/[^/]+\.go$/.test(file)) devGoTools.add('infra/dev/local-bridge/main.go');
    else if (file === 'infra/dev/identity/mail-sink.go') devGoTools.add('infra/dev/identity/mail-sink.go');
  }
  for (const target of [...devGoTools].sort(lexCompare)) {
    const toolName = path.posix.basename(target) === 'main.go'
      ? path.posix.basename(path.posix.dirname(target))
      : path.posix.basename(target, '.go');
    steps.push({
      id: `${toolName}-build`, label: `Development ${toolName} build`, cmd: 'go',
      args: ['build', '-o', '/dev/null', target],
    });
    if (toolName === 'gateway') {
      steps.push({
        id: 'gateway-tests', label: 'Development gateway routing tests', cmd: 'go',
        args: ['test', 'infra/dev/gateway/main.go', 'infra/dev/gateway/main_test.go'],
      });
    }
  }
  if (files.some(file => ['infra/dev/sql_sources.py', 'infra/dev/test_sql_sources.py',
    'infra/dev/build.py', 'infra/dev/build_artifacts.py', 'infra/dev/test_build_artifacts.py',
    'infra/dev/lifecycle.py', 'infra/dev/test_lifecycle.py', 'infra/dev/docker_tests.py',
    'infra/dev/test_docker_tests.py', 'infra/dev/live.py',
    'infra/dev/live_api.py', 'infra/dev/test_live_api.py'].includes(file))) {
    steps.push({
      id: 'dev-python-tests', label: 'Development build and source tests', cmd: 'python3',
      args: ['-B', '-m', 'unittest', 'discover', '-s', 'infra/dev', '-p', 'test_*.py'],
    });
  }
  const pythonFiles = files.filter(file => devPythonFile(file) && (!existingFiles || existingFiles.has(file)));
  if (pythonFiles.length) {
    steps.push({
      id: 'dev-python-syntax', label: 'Development Python syntax', cmd: 'python3',
      args: ['-B', '-c', 'import ast,pathlib,sys; [ast.parse(pathlib.Path(p).read_text(), filename=p) for p in sys.argv[1:]]', ...pythonFiles],
    });
  }
  if (files.some(file => dbMigrationFile(file) || file === 'backend/database/migrations.sha256')) {
    steps.push({
      id: 'schema-manifest',
      label: 'Schema manifest check',
      cmd: 'python3',
      args: ['-B', '-c', "import sys; sys.path.insert(0,'infra/dev'); from sql_sources import check_schema; from pathlib import Path; check_schema(Path('backend'), Path('backend/database/migrations.sha256'))"],
    });
  }
  const databaseContractChanged = files.some(file => dbMigrationFile(file) ||
    file === 'backend/database/migrations.sha256' || file === 'tools/verify-database.py' ||
    file === 'infra/dev/docker_tests.py' ||
    lockedMigrateFile(file) || databaseFixtureFile(file));
  const marketChanged = databaseContractChanged || files.some(file =>
    (file.startsWith("infra/dev/demo/") && file.endsWith(".sql")) ||
    ["infra/dev/synthetic_accounts.py",
      "infra/dev/live.py", "infra/dev/verify-market.py"].includes(file));
  if (marketChanged) {
    steps.push({
      id: 'market-integration', label: 'Isolated synthetic market initialization and replay',
      cmd: 'python3', args: ['-B', 'infra/dev/verify-market.py'],
    });
  }
  if (databaseContractChanged) {
    steps.push({
      id: 'database-integration', label: 'Isolated PostgreSQL migration and contract verification',
      cmd: 'python3', args: ['-B', 'tools/verify-database.py'],
    });
  }
  if (files.some(file => dbMigrationFile(file) || moduleSqlFile(file) ||
      ['backend/sqlc.yaml', 'backend/sqlc-version', 'tools/generate-sqlc.py',
        'infra/dev/sql_sources.py'].includes(file))) {
    const sqlc = process.env.SQLC || resolveBin('sqlc', 'BTHWANI_SQLC', [
      path.join(os.homedir(), '.local/share/bthwani/toolchain',
        `sqlc-${fs.readFileSync(path.join(ROOT, 'backend/sqlc-version'), 'utf8').trim()}/sqlc`),
    ]);
    steps.push({
      id: 'sqlc-bindings', label: 'Generated SQL bindings',
      cmd: 'python3', args: ['-B', 'tools/generate-sqlc.py', '--check'], env: { SQLC: sqlc },
    });
  }
  if (files.some(file => [
    'backend/contracts/http/openapi.json',
    'backend/internal/transport/httpapi/api.gen.go',
    'packages/api-client/src/generated/api.generated.ts',
    'tools/check-openapi-bindings.py',
  ].includes(file))) {
    const home = require('node:os').homedir();
    const oapi = process.env.OAPI || resolveBin('oapi-codegen', 'BTHWANI_OAPI', [
      path.join(home, '.local/share/bthwani/toolchain/oapi-codegen-2.9.0/oapi-codegen'),
    ]);
    const tsOpenapi = process.env.TS_OPENAPI || resolveBin('openapi-typescript', 'BTHWANI_TS_OPENAPI', [
      path.join(ROOT, 'packages/api-client/node_modules/.bin/openapi-typescript'),
    ]);
    steps.push({
      id: 'openapi-bindings', label: 'Generated OpenAPI bindings',
      cmd: 'python3', args: ['-B', 'tools/check-openapi-bindings.py'],
      env: { OAPI: oapi, TS_OPENAPI: tsOpenapi },
    });
  }
  if (files.some(lockedMigrateFile)) {
    steps.push({
      id: 'locked-migrate-build',
      label: 'Locked-migrate Go vet and build',
      cmd: 'go',
      args: ['vet', '-mod=readonly', './...'],
      cwd: 'tools/locked-migrate',
    });
    steps.push({
      id: 'locked-migrate-compile',
      label: 'Locked-migrate Go build',
      cmd: 'go',
      args: ['build', '-mod=readonly', '-o', '/dev/null', '.'],
      cwd: 'tools/locked-migrate',
    });
  }
  if (unknownChanged || files.some(jsWorkspaceFile)) {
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
    const videoTool = path.join(os.homedir(), '.local/share/bthwani/toolchain/ffmpeg-6.1.1/bin/ffmpeg');
    steps.push({
      id: 'go-test',
      label:
        pkgs.length === 1 && pkgs[0] === './...'
          ? 'Go backend tests'
          : `Go affected tests (${pkgs.length} packages)`,
      cmd: 'go',
      args: ['test', ...pkgs],
      cwd: 'backend',
      env: process.env.BTHWANI_FFMPEG || !fs.existsSync(videoTool) ? {} : { BTHWANI_FFMPEG: videoTool },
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
    if (!ok) console.error(`FAIL ${step.label} (${ms}ms)`);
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
    const child = spawn(step.cmd, step.args, { cwd, env: { ...process.env, ...step.env } });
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
    ['list', '-f', '{{.ImportPath}}|{{.Dir}}|{{join .Deps ","}}', './...'],
    { cwd: backendDir, encoding: 'utf8', timeout: 15000, maxBuffer: 8 * 1024 * 1024 },
  );
  return res.status === 0 ? parseGoList(res.stdout, backendDir) : null;
}

function collectChangedFiles(base, cwd = ROOT) {
  const diff = ['diff', '--name-only', '--no-renames', '-z'];
  const seen = new Set();
  for (const args of [
    [...diff, `${base}...HEAD`, '--'],
    [...diff, '--cached', '--'],
    [...diff, '--'],
    ['ls-files', '-z', '--others', '--exclude-standard'],
  ]) {
    const out = execFileSync(GIT_BIN, args, { cwd, encoding: 'utf8' });
    for (const file of out.split('\0')) {
      if (file) seen.add(file);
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
      /^backend\/.+\.go$/.test(file) ||
      /^backend\/internal\/modules\/[^/]+\/internal\/queries\/[^/]+\.sql$/.test(file),
    );
  const goPackageDeps = needsGoDeps ? loadGoPackageDeps() : null;
  const steps = planChecks(files, {
    ...opts,
    base,
    existingFiles,
    goPackageDeps,
  });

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
  if (ok) console.log(`PASS ${steps.length} affected checks`);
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

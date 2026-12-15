const { execFileSync, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '../..');
const ROOT_BUILD_FILES = new Set([
  'package.json',
  'pnpm-lock.yaml',
  'pnpm-workspace.yaml',
  'nx.json',
]);
const LINTABLE_EXT = /\.(?:ts|tsx|mts|cts|js|jsx|mjs|cjs|json|css)$/i;
const LINT_EXCLUDED = [
  /^(?:.*\/)?(?:dist|dist-web|coverage)\//,
  /^packages\/api-client\/src\/generated\//,
  /^pnpm-lock\.yaml$/,
  /^infra\/dev\/migrations\.sha256$/,
];

function gitLines(args) {
  const out = execFileSync('git', args, { cwd: ROOT, encoding: 'utf8' });
  return out
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter(Boolean);
}

function hasGitRef(ref) {
  const res = spawnSync('git', ['rev-parse', '--verify', '--quiet', ref], {
    cwd: ROOT,
    stdio: 'ignore',
  });
  return res.status === 0;
}

/** Prefer origin/main so impact checks never compare against a stale local main. */
function resolveBase(hasRef = hasGitRef) {
  if (hasRef('origin/main')) return 'origin/main';
  if (hasRef('main')) return 'main';
  return 'HEAD';
}

function collectChangedFiles(base) {
  const seen = new Set();
  for (const args of [
    ['diff', '--name-only', `${base}...HEAD`],
    ['diff', '--name-only', '--cached'],
    ['diff', '--name-only'],
    ['ls-files', '--others', '--exclude-standard'],
  ]) {
    for (const file of gitLines(args)) seen.add(file.replace(/\\/g, '/'));
  }
  return [...seen].sort();
}

function isLintable(file) {
  return (
    LINTABLE_EXT.test(file) && !LINT_EXCLUDED.some((re) => re.test(file))
  );
}

/** Compute only the checks justified by the changed files and their consumers. */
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

  const rootBuildChanged = files.some((file) => ROOT_BUILD_FILES.has(file));
  const jsWorkspaceChanged =
    rootBuildChanged ||
    files.some(
      (file) =>
        /^(?:apps|packages)\//.test(file) ||
        file === 'backend/contracts/http/openapi.json',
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

  if (
    files.some(
      (file) =>
        /^(?:docs|tools)\//.test(file) ||
        file === 'AGENTS.md' ||
        file === 'SECURITY.md',
    )
  ) {
    steps.push({
      id: 'docs',
      label: 'Docs & tools checks',
      cmd: 'pnpm',
      args: ['check:docs'],
    });
  }

  if (
    rootBuildChanged ||
    files.some(
      (file) =>
        /^(?:apps|packages)\//.test(file) ||
        /^infra\/dev\/check-workspace/.test(file),
    )
  ) {
    steps.push({
      id: 'workspace',
      label: 'Workspace guard',
      cmd: 'pnpm',
      args: ['check:workspace'],
    });
  }

  if (files.some((file) => /^infra\/dev\/check-fast/.test(file))) {
    steps.push({
      id: 'check-fast-test',
      label: 'Fast checker unit tests',
      cmd: 'node',
      args: ['--test', 'infra/dev/check-fast.test.cjs'],
    });
  }

  if (
    rootBuildChanged ||
    files.some(
      (file) =>
        /^(?:packages\/(?:api-client|design-tokens|brand|ui-expo)\/|apps\/operator\/src\/ui\/|apps\/merchant\/src\/features\/(?:catalog|stores|auth)\/|apps\/customer\/src\/features\/discovery\/)/.test(
          file,
        ) ||
        file ===
          'tests/journeys/merchant-store-access/qualification/verify-client.sh',
    )
  ) {
    steps.push({
      id: 'client',
      label: 'Client & theme tests',
      cmd: 'pnpm',
      args: ['test:client'],
    });
  }

  if (jsWorkspaceChanged) {
    steps.push({
      id: 'typecheck',
      label: 'Nx affected typecheck',
      cmd: 'pnpm',
      args: ['exec', 'nx', 'affected', '-t', 'typecheck', `--base=${base}`],
    });
  }

  const backendGoFiles = files.filter(
    (file) =>
      /^backend\/.*\.go$/.test(file) ||
      file === 'backend/go.mod' ||
      file === 'backend/go.sum' ||
      /^backend\/database\/(?:queries|migrations)\//.test(file) ||
      file === 'backend/contracts/http/openapi.json',
  );
  if (backendGoFiles.length) {
    const modules = new Set();
    let sharedBackend = false;
    for (const file of backendGoFiles) {
      const match = /^backend\/internal\/modules\/([^/]+)\//.exec(file);
      if (match) modules.add(match[1]);
      else sharedBackend = true;
    }
    const args = sharedBackend
      ? ['test', './...']
      : ['test', ...[...modules].sort().map((mod) => `./internal/modules/${mod}/...`)];
    steps.push({
      id: 'go-test',
      label: sharedBackend
        ? 'Go backend tests'
        : `Go module tests (${[...modules].sort().join(', ')})`,
      cmd: 'go',
      args,
      cwd: 'backend',
    });
  }

  return steps;
}

function main() {
  const args = new Set(process.argv.slice(2));
  const lintOnly = args.has('--lint-only');
  const typecheckOnly = args.has('--typecheck-only');
  const dryRun = args.has('--dry-run');

  const base = resolveBase();
  const files = collectChangedFiles(base);
  const existingFiles = new Set(
    files.filter((file) => fs.existsSync(path.join(ROOT, file))),
  );
  const steps = planChecks(files, {
    base,
    lintOnly,
    typecheckOnly,
    existingFiles,
  });

  if (!steps.length) {
    console.log('check:fast: no affected checks for current changes');
    return;
  }

  for (const step of steps) {
    const cwd = step.cwd ? path.join(ROOT, step.cwd) : ROOT;
    console.log(`> ${step.label}: ${step.cmd} ${step.args.join(' ')}`);
    if (dryRun) continue;
    const res = spawnSync(step.cmd, step.args, { cwd, stdio: 'inherit' });
    if (res.status !== 0) {
      process.exitCode = res.status || 1;
      return;
    }
  }
}

module.exports = { resolveBase, isLintable, planChecks };
if (require.main === module) main();

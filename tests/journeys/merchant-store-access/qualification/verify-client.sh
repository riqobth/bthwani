#!/bin/sh
# Compile and test shared client behavior and Merchant features at their owners.
set -eu
cd "$(dirname "$0")/../../../.."
mode="${1:-all}"
case "$mode" in
    all|client|theme|focused) ;;
    *) echo 'usage: verify-client.sh [all|client|theme|focused TEST...]' >&2; exit 2 ;;
esac
NODE_BIN="${BTHWANI_NODE:-node}"
# Native Node LCOV uses the emitted source maps to identify the original TS files.
run_tests() {
    report="$1"; shift
    if [ -n "${BTHWANI_COVERAGE_DIR:-}" ]; then
        mkdir -p "$BTHWANI_COVERAGE_DIR"
        "$NODE_BIN" --enable-source-maps --test --experimental-test-coverage \
            --test-reporter=spec --test-reporter-destination=stdout \
            --test-reporter=lcov --test-reporter-destination="$BTHWANI_COVERAGE_DIR/$report.lcov" "$@"
    else
        "$NODE_BIN" --test "$@"
    fi
}
if [ "$mode" != theme ]; then
    client_tests="$("$NODE_BIN" -e 'console.log(require("./infra/dev/client-tests.json").client.join(" "))')"
    if [ "$mode" = focused ]; then
        shift
        [ "$#" -gt 0 ] || { echo 'focused requires test paths' >&2; exit 2; }
        for test in "$@"; do
            case " $client_tests " in *" $test "*) ;; *) echo "Unknown client test: $test" >&2; exit 2;; esac
        done
        client_tests="$*"
    fi
    # The workspace package must also be emitted for compiled consumers.
    roots="packages/api-client/src/index.ts"
    for test in $client_tests; do
        case "$test" in
            packages/api-client/src/*) ;;
            *) roots="$roots ${test%.test.cjs}.ts" ;;
        esac
    done
    # Content-addressed compilation cache: reuse valid TypeScript output when sources and toolchain match.
    out="$("$NODE_BIN" -e '
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const { execFileSync } = require("node:child_process");

const root = process.cwd();
const roots = process.argv.slice(1).sort();
const tscFlags = "--ignoreConfig --module Node16 --target ES2022 --strict --skipLibCheck --esModuleInterop --rootDir . --sourceMap";
const tsPkg = JSON.parse(fs.readFileSync(path.join(root, "apps/merchant/node_modules/typescript/package.json"), "utf8"));

function collectTsFiles(dir) {
  const results = [];
  if (!fs.existsSync(dir)) return results;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      if (entry.name !== "node_modules" && !entry.name.startsWith(".")) {
        results.push(...collectTsFiles(full));
      }
    } else if (/\.tsx?$/i.test(entry.name)) {
      results.push(full);
    }
  }
  return results;
}

const inputDirs = new Set([path.join(root, "packages/api-client/src")]);
for (const r of roots) {
  inputDirs.add(path.dirname(path.join(root, r)));
  if (r.startsWith("packages/ui-expo/")) {
    inputDirs.add(path.join(root, "packages/ui-expo/src"));
  }
}
const tsFiles = [...new Set([...inputDirs].flatMap(collectTsFiles))].sort();
const hash = crypto.createHash("sha256");
hash.update("ts:" + tsPkg.version + "\0flags:" + tscFlags + "\0roots:" + roots.join(",") + "\0");
for (const f of tsFiles) {
  hash.update(path.relative(root, f) + "\0");
  hash.update(fs.readFileSync(f));
}
const digest = hash.digest("hex");
const cacheBase = path.join(root, ".nx/bthwani-client-test");
fs.mkdirSync(cacheBase, { recursive: true });
const targetDir = path.join(cacheBase, digest);
const readyMarker = path.join(targetDir, ".ready");

if (process.env.BTHWANI_NO_CLIENT_CACHE !== "1" && fs.existsSync(readyMarker)) {
  const now = new Date();
  try { fs.utimesSync(targetDir, now, now); } catch {}
  process.stdout.write(targetDir);
  process.exit(0);
}

const tmpDir = fs.mkdtempSync(path.join(cacheBase, ".tmp-"));
try {
  execFileSync(
    path.join(root, "apps/merchant/node_modules/.bin/tsc"),
    [
      "--ignoreConfig", "--module", "Node16", "--target", "ES2022",
      "--strict", "--skipLibCheck", "--esModuleInterop",
      "--rootDir", ".", "--sourceMap", "--outDir", tmpDir, ...roots
    ],
    { cwd: root, stdio: "inherit" }
  );
  // Resolve compiled consumers against the same emitted API client instance.
  // A private package scope prevents Node self-reference to the source package.
  fs.writeFileSync(path.join(tmpDir, "package.json"), "{\"private\":true,\"type\":\"commonjs\"}\n");
  const pkgDir = path.join(tmpDir, "node_modules/@bthwani/api-client");
  fs.mkdirSync(pkgDir, { recursive: true });
  fs.writeFileSync(
    path.join(pkgDir, "package.json"),
    "{\"name\":\"@bthwani/api-client\",\"main\":\"../../../packages/api-client/src/index.js\"}\n"
  );
  const openapiFetchSrc = path.join(root, "packages/api-client/node_modules/openapi-fetch");
  if (fs.existsSync(openapiFetchSrc)) {
    fs.symlinkSync(openapiFetchSrc, path.join(tmpDir, "node_modules/openapi-fetch"), "dir");
  }
  fs.writeFileSync(path.join(tmpDir, ".ready"), digest + "\n");
  try {
    fs.renameSync(tmpDir, targetDir);
  } catch {
    if (!fs.existsSync(readyMarker)) {
      fs.rmSync(targetDir, { recursive: true, force: true });
      fs.renameSync(tmpDir, targetDir);
    }
  }
} finally {
  fs.rmSync(tmpDir, { recursive: true, force: true });
}

// Prune oldest cache entries beyond the 4 most recent.
try {
  const entries = fs.readdirSync(cacheBase, { withFileTypes: true })
    .filter(e => e.isDirectory() && !e.name.startsWith(".tmp-"))
    .map(e => ({ name: e.name, full: path.join(cacheBase, e.name), mtime: fs.statSync(path.join(cacheBase, e.name)).mtimeMs }))
    .sort((a, b) => b.mtime - a.mtime);
  for (const stale of entries.slice(4)) {
    fs.rmSync(stale.full, { recursive: true, force: true });
  }
} catch {}

process.stdout.write(targetDir);
' $roots)"
    export BTHWANI_CLIENT_TEST_OUTPUT="$out"
    run_tests client $client_tests
fi

if [ "$mode" = all ] || [ "$mode" = theme ]; then
    # Verify contrast and canonical product-owned theme semantics.
    theme_tests="$("$NODE_BIN" -e 'console.log(require("./infra/dev/client-tests.json").theme.join(" "))')"
    run_tests theme $theme_tests
fi

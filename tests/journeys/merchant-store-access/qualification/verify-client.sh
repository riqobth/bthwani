#!/bin/sh
# Compile and test shared client behavior and Merchant features at their owners.
set -eu
cd "$(dirname "$0")/../../../.."
exec "${BTHWANI_NODE:-node}" -e '
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const { execFileSync, spawnSync } = require("node:child_process");

const root = process.cwd();
const args = process.argv.slice(1);
const mode = args[0] || "all";
if (!["all", "client", "theme", "focused"].includes(mode)) {
  console.error("usage: verify-client.sh [all|client|theme|focused TEST...]");
  process.exit(2);
}

const manifest = JSON.parse(fs.readFileSync(path.join(root, "infra/dev/client-tests.json"), "utf8"));
const covDir = process.env.BTHWANI_COVERAGE_DIR || "";

function runTests(report, files) {
  const testArgs = ["--test", ...files];
  if (covDir) {
    fs.mkdirSync(covDir, { recursive: true });
    testArgs.unshift(
      "--enable-source-maps",
      "--experimental-test-coverage",
      "--test-reporter=spec",
      "--test-reporter-destination=stdout",
      "--test-reporter=lcov",
      `--test-reporter-destination=${path.join(covDir, report + ".lcov")}`
    );
  }
  const res = spawnSync(process.execPath, testArgs, { cwd: root, stdio: "inherit" });
  if (res.status !== 0) process.exit(res.status ?? 1);
}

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

function ensureCompiledClient(clientTests) {
  const roots = ["packages/api-client/src/index.ts"];
  for (const t of clientTests) {
    if (!t.startsWith("packages/api-client/src/") && !t.startsWith("packages/experience/src/") && !t.endsWith(".checks.cjs")) {
      roots.push(t.replace(/\.test\.cjs$/, ".ts"));
    }
  }
  roots.sort();
  // Node16 emits each source in its nearest package mode. Preserve that
  // boundary in the scratch output so CommonJS and ESM owners coexist.
  const packageModes = new Map();
  for (const source of roots) {
    for (let dir = path.dirname(path.join(root, source)); dir !== root; dir = path.dirname(dir)) {
      const manifest = path.join(dir, "package.json");
      if (!fs.existsSync(manifest)) continue;
      const type = JSON.parse(fs.readFileSync(manifest, "utf8")).type;
      packageModes.set(path.relative(root, dir), type === "module" ? "module" : "commonjs");
      break;
    }
  }
  const tscFlags = "--ignoreConfig --module Node16 --target ES2022 --strict --skipLibCheck --esModuleInterop --rootDir . --sourceMap";
  const tsPkg = JSON.parse(fs.readFileSync(path.join(root, "apps/merchant/node_modules/typescript/package.json"), "utf8"));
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
  hash.update(JSON.stringify([...packageModes]) + "\0");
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
    return targetDir;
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
    fs.writeFileSync(path.join(tmpDir, "package.json"), "{\"private\":true,\"type\":\"commonjs\"}\n");
    for (const [relative, type] of packageModes) {
      const output = path.join(tmpDir, relative);
      fs.mkdirSync(output, { recursive: true });
      fs.writeFileSync(path.join(output, "package.json"), JSON.stringify({ private: true, type }) + "\n");
    }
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

  try {
    const entries = fs.readdirSync(cacheBase, { withFileTypes: true })
      .filter(e => e.isDirectory() && !e.name.startsWith(".tmp-"))
      .map(e => ({ full: path.join(cacheBase, e.name), mtime: fs.statSync(path.join(cacheBase, e.name)).mtimeMs }))
      .sort((a, b) => b.mtime - a.mtime);
    for (const stale of entries.slice(4)) {
      fs.rmSync(stale.full, { recursive: true, force: true });
    }
  } catch {}
  return targetDir;
}

if (mode === "theme") {
  runTests("theme", manifest.theme);
} else {
  let clientTests = manifest.client;
  if (mode === "focused") {
    const requested = args.slice(1);
    if (!requested.length) {
      console.error("focused requires test paths");
      process.exit(2);
    }
    const allowed = new Set(manifest.client);
    for (const t of requested) {
      if (!allowed.has(t)) {
        console.error("Unknown client test: " + t);
        process.exit(2);
      }
    }
    clientTests = requested;
  }
  process.env.BTHWANI_CLIENT_TEST_OUTPUT = ensureCompiledClient(clientTests);
  if (mode === "all" && !covDir) {
    runTests("all", [...clientTests, ...manifest.theme]);
  } else {
    runTests("client", clientTests);
    if (mode === "all") runTests("theme", manifest.theme);
  }
}
' "$@"

const fs = require("node:fs");
const path = require("node:path");
const readline = require("node:readline");
const { spawn, spawnSync } = require("node:child_process");

const ROOT = path.resolve(__dirname, "../..");
const ROLES = ["customer", "merchant", "captain", "operator"];

function sourceRoots(root, role) {
  if (role === "api")
    return ["backend/internal", "backend/cmd"].map((dir) =>
      path.join(root, dir),
    );
  const packages = new Map();
  for (const dir of fs.readdirSync(path.join(root, "packages"))) {
    const location = path.join(root, "packages", dir);
    const manifest = path.join(location, "package.json");
    if (fs.existsSync(manifest)) {
      const data = JSON.parse(fs.readFileSync(manifest, "utf8"));
      packages.set(data.name, { location, data });
    }
  }
  const app = path.join(root, "apps", role);
  const roots = [path.join(app, "src")];
  const visited = new Set();
  function visit(data) {
    const dependencies = {
      ...data.dependencies,
      ...data.devDependencies,
      ...data.optionalDependencies,
      ...data.peerDependencies,
    };
    for (const [name, version] of Object.entries(dependencies)) {
      if (!version.startsWith("workspace:")) continue;
      const pkg = packages.get(name);
      if (!pkg || visited.has(name)) continue;
      visited.add(name);
      roots.push(path.join(pkg.location, "src"));
      visit(pkg.data);
    }
  }
  visit(JSON.parse(fs.readFileSync(path.join(app, "package.json"), "utf8")));
  return roots;
}

function isSource(file) {
  const parts = file.replaceAll("\\", "/").split("/");
  return (
    !parts.some((part) =>
      ["node_modules", "generated", "dist", "tmp", ".git"].includes(part),
    ) &&
    /\.(?:tsx?|jsx?|cjs|mjs|go)$/.test(file) &&
    !/\.(?:gen|sql)\.go$/.test(file) &&
    !file.endsWith(".generated.ts")
  );
}

function watchFiles(roots, onChange) {
  const watchers = roots.map((root) =>
    fs.watch(root, { recursive: true }, (_, filename) => {
      if (filename && isSource(filename))
        onChange(path.resolve(root, filename));
    }),
  );
  return {
    close: () => {
      for (const watcher of watchers) watcher.close();
    },
  };
}

function run() {
  const role = process.argv[2];
  if (![...ROLES, "api"].includes(role)) {
    console.error(
      "Usage: pnpm dev:quality customer|merchant|captain|operator|api",
    );
    process.exitCode = 1;
    return;
  }
  const roots = sourceRoots(ROOT, role);
  const go = process.env.BTHWANI_GO || "go";
  const goRoot =
    role === "api"
      ? spawnSync(go, ["env", "GOROOT"], {
          encoding: "utf8",
          env: { ...process.env, GOTOOLCHAIN: "local", GOPROXY: "off" },
        })
      : null;
  if (goRoot && (goRoot.status !== 0 || !goRoot.stdout.trim())) {
    console.error(
      goRoot.error?.message || goRoot.stderr || "Go toolchain unavailable.",
    );
    process.exitCode = 1;
    return;
  }
  const biome = path.join(ROOT, "node_modules/.bin/biome");
  const pending = new Map();
  const formatted = new Map();
  const vetQueue = new Set();
  let vetProcess;
  let stopping = false;
  const types =
    role === "api"
      ? null
      : spawn(
          path.join(ROOT, "apps", role, "node_modules/.bin/tsc"),
          [
            "--noEmit",
            "--watch",
            "--preserveWatchOutput",
            "--pretty",
            "false",
            "-p",
            `apps/${role}/tsconfig.json`,
          ],
          { cwd: ROOT, stdio: ["ignore", "pipe", "inherit"] },
        );
  if (types) {
    let diagnostic = false;
    readline.createInterface({ input: types.stdout }).on("line", (line) => {
      if (/\berror TS\d+:/.test(line)) diagnostic = true;
      if (diagnostic) console.error(line);
      if (!line.trim()) diagnostic = false;
    });
  }

  function command(binary, args, cwd = ROOT) {
    const result = spawnSync(binary, args, {
      cwd,
      encoding: "utf8",
      env: { ...process.env, GOPROXY: "off", GOTOOLCHAIN: "local" },
    });
    if (result.status !== 0) {
      process.stderr.write(
        result.error?.message ||
          result.stderr ||
          result.stdout ||
          "Quality check failed\n",
      );
      return false;
    }
    return true;
  }

  function vet(directory) {
    vetQueue.add(directory);
    if (vetProcess) return;
    const next = vetQueue.values().next().value;
    vetQueue.delete(next);
    vetProcess = spawn(go, ["vet", "."], {
      cwd: next,
      stdio: "inherit",
      env: { ...process.env, GOPROXY: "off", GOTOOLCHAIN: "local" },
    });
    vetProcess.on("error", (error) => console.error(error.message));
    vetProcess.on("close", () => {
      vetProcess = null;
      if (vetQueue.size) vet(vetQueue.values().next().value);
    });
  }

  function check(file) {
    pending.delete(file);
    let content;
    try {
      content = fs.readFileSync(file);
    } catch {
      return;
    }
    if (formatted.get(file)?.equals(content)) return;
    const relative = path.relative(ROOT, file);
    if (file.endsWith(".go")) {
      if (
        command(path.join(goRoot.stdout.trim(), "bin", "gofmt"), ["-w", file])
      ) {
        vet(path.dirname(file));
      }
    } else if (
      command(biome, [
        "format",
        "--write",
        "--no-errors-on-unmatched",
        relative,
      ])
    ) {
      command(biome, [
        "lint",
        "--error-on-warnings",
        "--no-errors-on-unmatched",
        relative,
      ]);
    }
    try {
      formatted.set(file, fs.readFileSync(file));
    } catch {
      formatted.delete(file);
    }
  }

  const watcher = watchFiles(
    roots.filter((dir) => fs.existsSync(dir)),
    (file) => {
      if (file.endsWith(".go") !== (role === "api")) return;
      clearTimeout(pending.get(file));
      pending.set(
        file,
        setTimeout(() => check(file), 200),
      );
    },
  );
  function stop() {
    if (stopping) return;
    stopping = true;
    watcher.close();
    for (const timer of pending.values()) clearTimeout(timer);
    vetQueue.clear();
    vetProcess?.kill();
    types?.kill();
  }
  process.once("SIGINT", stop);
  process.once("SIGTERM", stop);
  types?.on("error", (error) => {
    console.error(error.message);
    stop();
    process.exitCode = 1;
  });
  types?.on("exit", (code) => {
    if (!stopping) {
      console.error("Type checking stopped unexpectedly.");
      stop();
      process.exitCode = code || 1;
    }
  });
  console.log(`Watching ${role} source changes. Press Ctrl+C to stop.`);
}

module.exports = { isSource, sourceRoots, watchFiles };
if (require.main === module) run();

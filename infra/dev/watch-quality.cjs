const fs = require("node:fs");
const path = require("node:path");
const { spawn, spawnSync } = require("node:child_process");

const ROOT = path.resolve(__dirname, "../..");
const ROLES = ["customer", "merchant", "captain", "operator"];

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
  const packages = path.join(ROOT, "packages");
  const roots =
    role === "api"
      ? ["backend/internal", "backend/cmd"].map((dir) => path.join(ROOT, dir))
      : [
          path.join(ROOT, "apps", role, "src"),
          ...fs
            .readdirSync(packages)
            .map((name) => path.join(packages, name, "src")),
        ];
  const biome = path.join(ROOT, "node_modules/.bin/biome");
  const pending = new Map();
  const formatted = new Map();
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
          { cwd: ROOT, stdio: "inherit" },
        );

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
      if (command("gofmt", ["-w", file])) {
        command("go", ["vet", "."], path.dirname(file));
      }
    } else if (
      command(biome, [
        "format",
        "--write",
        "--no-errors-on-unmatched",
        relative,
      ])
    ) {
      command(biome, ["lint", "--no-errors-on-unmatched", relative]);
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
      clearTimeout(pending.get(file));
      pending.set(
        file,
        setTimeout(() => check(file), 200),
      );
    },
  );
  function stop() {
    watcher.close();
    for (const timer of pending.values()) clearTimeout(timer);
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
    if (code) {
      stop();
      process.exitCode = code;
    }
  });
  console.log(`Watching ${role} source changes. Press Ctrl+C to stop.`);
}

module.exports = { isSource, watchFiles };
if (require.main === module) run();

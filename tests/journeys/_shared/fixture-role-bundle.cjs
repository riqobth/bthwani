const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

function newestMtime(dir) {
  let latest = 0;
  if (!fs.existsSync(dir)) return latest;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.name === 'node_modules' || entry.name === 'dist' || entry.name === 'coverage') continue;
    // Test files are not inputs to the Web export.
    if (/\.(?:test|spec|checks)\.[cm]?[jt]sx?$/.test(entry.name)) continue;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      latest = Math.max(latest, newestMtime(full));
    } else if (/\.(?:ts|tsx|js|jsx|mjs|cjs|css|json)$/.test(entry.name)) {
      latest = Math.max(latest, fs.statSync(full).mtimeMs);
    }
  }
  return latest;
}

function assertFreshDist(worktree, role, distRoot) {
  const indexHtml = path.join(distRoot, 'index.html');
  assert.ok(fs.existsSync(indexHtml), `Missing built web bundle for ${role}: ${indexHtml}. Run: pnpm --filter @bthwani/${role} run build:web`);
  const distTime = fs.statSync(indexHtml).mtimeMs;
  const latestSrc = Math.max(
    newestMtime(path.join(worktree, 'apps', role, 'src')),
    newestMtime(path.join(worktree, 'packages', 'api-client', 'src')),
    newestMtime(path.join(worktree, 'packages', 'ui-expo', 'src')),
  );
  assert.ok(
    distTime >= latestSrc,
    `Stale built web bundle for ${role}: rebuild before browser verification with: pnpm --filter @bthwani/${role} run build:web`,
  );
}

function assertFixtureOrigin(origin, role) {
  assert.ok(['customer', 'merchant', 'captain', 'operator'].includes(role));
  const url = new URL(origin);
  assert.equal(url.protocol, 'http:');
  assert.ok(url.hostname === '127.0.0.1' || url.hostname === role + '.localhost');
  assert.ok(url.port && url.origin === origin);
}

async function serveFixtureRole(page, origin, role, { gateway = false } = {}) {
  assertFixtureOrigin(origin, role);
  const worktree = process.env.BTHWANI_WORKTREE;
  const root = path.resolve(worktree, 'apps', role, 'dist');
  assertFreshDist(worktree, role, root);
  if (gateway) return;
  await page.route(origin + '/**', route => {
    const pathname = new URL(route.request().url()).pathname;
    if (pathname === '/' || pathname === '/recovery' || pathname === '/settings' ||
        (role === 'customer' && /^\/store\/[1-9][0-9]*$/.test(pathname))) {
      return route.fulfill({ path: path.join(root, 'index.html') });
    }
    if (pathname.startsWith('/_expo/') || pathname.startsWith('/assets/')) {
      const file = path.resolve(root, '.' + pathname);
      assert.ok(file.startsWith(root + path.sep));
      return route.fulfill({ path: file });
    }
    return route.continue();
  });
}
module.exports = { newestMtime, assertFixtureOrigin, serveFixtureRole };

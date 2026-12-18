const assert = require('node:assert/strict');
const path = require('node:path');

async function serveFixtureRole(page, origin, role) {
  assert.match(origin, /^http:\/\/127\.0\.0\.1:[0-9]+$/);
  assert.ok(['customer', 'merchant', 'captain', 'operator'].includes(role));
  const root = path.resolve(process.env.BTHWANI_WORKTREE, 'apps', role, 'dist');
  await page.route(origin + '/**', route => {
    const pathname = new URL(route.request().url()).pathname;
    if (pathname === '/' || (role === 'customer' && /^\/store\/[1-9][0-9]*$/.test(pathname))) {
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
module.exports = { serveFixtureRole };

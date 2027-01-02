// Visible local browser for synthetic development accounts. Credentials stay in
// the protected local state directory and are entered through each app's UI.
const fs = require('node:fs');
const path = require('node:path');

const [state, profile, roleList, playwrightPath] = process.argv.slice(2);
if (!state || !profile || !roleList || !playwrightPath) {
  throw new Error('Local browser state, profile, roles, and Playwright path are required');
}
const { chromium } = require(playwrightPath);
const roles = roleList.split(',').filter((role) => ['customer', 'merchant', 'captain', 'operator'].includes(role));
if (!roles.length) throw new Error('At least one local app role is required');
const port = process.env.BTHWANI_GATEWAY_PORT || '60279';
const readyFile = path.join(state, 'browser-ready.json');
const result = { ready: false, roles: {} };

function saveResult() {
  const temporary = `${readyFile}.${process.pid}.tmp`;
  fs.writeFileSync(temporary, JSON.stringify(result), { mode: 0o600 });
  fs.renameSync(temporary, readyFile);
}

function credentials(role) {
  const accountPath = path.join(state, `${role}.txt`);
  const fields = fs.readFileSync(accountPath, 'utf8').trim().split(/\r?\n/);
  if (fields.length !== 2 || !fields[0] || !fields[1]) {
    throw new Error(`The protected synthetic ${role} account file is invalid`);
  }
  return { identifier: fields[0], password: fields[1] };
}

async function signIn(page, role, url) {
  await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 60_000 });
  const email = page.getByLabel('البريد الإلكتروني', { exact: true });
  const password = page.getByLabel('كلمة المرور', { exact: true });
  await page.waitForFunction(() => Boolean(document.body?.innerText.trim()), undefined, { timeout: 60_000 });
  if (await email.isVisible().catch(() => false)) {
    const account = credentials(role);
    await email.fill(account.identifier);
    await password.fill(account.password);
    await page.getByRole('button', { name: 'دخول', exact: true }).click();
    const loginFailure = page.getByRole('alert').first();
    await Promise.race([
      email.waitFor({ state: 'hidden', timeout: 30_000 }),
      loginFailure.waitFor({ state: 'visible', timeout: 30_000 }).then(() => {
        throw new Error(`The ${role} app reported a sign-in problem`);
      }),
    ]);
  }
  await page.reload({ waitUntil: 'domcontentloaded', timeout: 60_000 });
  await page.waitForFunction(() => Boolean(document.body?.innerText.trim()), undefined, { timeout: 60_000 });
  if (await email.isVisible().catch(() => false)) {
    throw new Error(`The ${role} session did not remain available after reload`);
  }
}

async function main() {
  fs.mkdirSync(profile, { recursive: true, mode: 0o700 });
  fs.chmodSync(profile, 0o700);
  const context = await chromium.launchPersistentContext(profile, {
    executablePath: '/usr/bin/google-chrome',
    headless: process.env.BTHWANI_BROWSER_HEADLESS === '1',
    locale: 'ar',
    args: ['--no-first-run', '--no-default-browser-check'],
  });
  let reusablePages = context.pages();
  for (const role of roles) {
    const origin = `http://${role}.localhost:${port}`;
    const url = role === 'customer' ? `${origin}/?account=1` : origin;
    const existingIndex = reusablePages.findIndex((candidate) => candidate.url().startsWith(origin));
    const page = existingIndex >= 0
      ? reusablePages.splice(existingIndex, 1)[0]
      : reusablePages.shift() || await context.newPage();
    try {
      await signIn(page, role, url);
      result.roles[role] = true;
    } catch (error) {
      result.roles[role] = false;
      console.error(`Local ${role} app opened, but automatic sign-in or reload verification failed: ${error.message}`);
    }
    saveResult();
  }
  await Promise.all(reusablePages.map((page) => page.close()));
  result.ready = true;
  saveResult();
  await new Promise((resolve) => {
    context.once('close', resolve);
    process.once('SIGTERM', () => { void context.close(); });
    process.once('SIGINT', () => { void context.close(); });
  });
  await context.close().catch(() => {});
}

main().catch((error) => {
  console.error(`Local browser could not be started: ${error.message}`);
  result.ready = true;
  saveResult();
  process.exitCode = 1;
});

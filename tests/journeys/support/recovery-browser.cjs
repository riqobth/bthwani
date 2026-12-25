const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const { readFileSync } = require('node:fs');
const { launchBrowser } = require('../_shared/browser-launch.cjs');
const { serveFixtureRole } = require('../_shared/fixture-role-bundle.cjs');
let phase = 'browser startup';
const responses = [];

async function receiveCode(sink, token, email) {
  const endpoint = new URL('/messages', sink);
  endpoint.searchParams.set('to', email);
  for (let attempt = 0; attempt < 60; attempt++) {
    const response = await fetch(endpoint, { headers: { Authorization: 'Bearer ' + token } });
    if (response.ok) {
      const message = await response.text();
      const code = execFileSync('python3', ['-c', `
import email, email.policy, re, sys
message = email.message_from_bytes(sys.stdin.buffer.read(), policy=email.policy.default)
parts = [p.get_content() for p in message.walk() if p.get_content_type() == 'text/plain']
codes = re.findall(r'\\b[0-9]{6,12}\\b', '\\n'.join(parts))
if len(set(codes)) != 1: raise SystemExit(1)
print(codes[0], end='')
`], { input: message, encoding: 'utf8', stdio: ['pipe', 'pipe', 'pipe'] });
      assert.match(code, /^[0-9]{6,12}$/);
      return code;
    }
    assert.equal(response.status, 404);
    await new Promise(resolve => setTimeout(resolve, 250));
  }
  throw new Error('Synthetic recovery message was not delivered');
}

(async () => {
  const [origins, sink, token, accounts] = JSON.parse(readFileSync(0, 'utf8'));
  assert.match(sink, /^http:\/\/127\.0\.0\.1:[0-9]+$/);
  const browser = await launchBrowser();
  const coverage=new BrowserCoverage();
  try {
    for (const [index, role] of ['customer', 'merchant', 'captain', 'operator'].entries()) {
      phase = role + ' entry';
      const origin = origins[role];
      assert.match(origin, new RegExp('^http://' + role + '\\.localhost:[0-9]+$'));
      const [email, password] = accounts[index];
      assert.match(email, /@example\.invalid$/);
      const page = await browser.newPage();
      try {
        page.on('response', response => {
          const pathname = new URL(response.url()).pathname;
          if (pathname.startsWith('/self-service/') || pathname === '/me' || pathname === '/recovery' || pathname === '/settings') {
            responses.push([pathname, response.status()]);
            if (responses.length > 12) responses.shift();
          }
        });
        await serveFixtureRole(page, origin, role, { gateway: true });
        await coverage.start(page,role,origin);
        await page.goto(origin + (role === 'customer' ? '/?account=1' : '/'));
        phase = role + ' recovery entry';
        await page.getByText('نسيت كلمة المرور', { exact: true }).click();
        phase = role + ' email';
        await page.getByLabel('البريد الإلكتروني', { exact: true }).fill(email);
        phase = role + ' send';
        await page.getByText('إرسال رمز الاستعادة', { exact: true }).click();
        const field = page.getByLabel('رمز الاستعادة', { exact: true });
        await field.waitFor();
        const code = await receiveCode(sink, token, email);
        phase = role + ' verify';
        if (index === 0) {
          const wrong = code === '000000' ? '111111' : '000000';
          await field.fill(wrong);
          await page.getByText('التحقق من الرمز', { exact: true }).click();
          await page.getByText('تعذّر التحقق من الرمز. تحقّق منه أو ابدأ الاستعادة مجددًا.', { exact: true }).waitFor();
        }
        await field.fill(code);
        await coverage.checkpoint(page);
        await Promise.all([
          page.waitForResponse(response => response.request().method() === 'POST' &&
            new URL(response.url()).pathname === '/self-service/recovery' && response.status() === 422),
          page.getByText('التحقق من الرمز', { exact: true }).click(),
        ]);
        await page.waitForURL(url => url.origin === origin && url.pathname === '/settings');
        const callback = new URL(page.url());
        assert.match(callback.searchParams.get('flow'), /^[0-9a-f-]{36}$/i);
        phase = role + ' settings form';
        await page.getByText(email, { exact: true }).waitFor();
        phase = role + ' rejected password';
        await page.getByLabel('كلمة المرور الجديدة', { exact: true }).fill('x');
        await page.getByLabel('تأكيد كلمة المرور', { exact: true }).fill('x');
        const [rejected] = await Promise.all([
          page.waitForResponse(response => response.request().method() === 'POST' &&
            new URL(response.url()).pathname === '/self-service/settings'),
          page.getByText('حفظ كلمة المرور', { exact: true }).click(),
        ]);
        assert.equal(rejected.status(), 400);
        await page.getByText('لم يقبل مزوّد الهوية كلمة المرور. اختر كلمة مرور أقوى وحاول مجددًا.', { exact: true }).waitFor();
        await page.getByLabel('كلمة المرور الجديدة', { exact: true }).waitFor();
        assert.equal(await page.evaluate(async () => (await fetch('/sessions/whoami')).status), 200);
        phase = role + ' password';
        await page.getByLabel('كلمة المرور الجديدة', { exact: true }).fill(password);
        await page.getByLabel('تأكيد كلمة المرور', { exact: true }).fill(password);
        await page.getByText('حفظ كلمة المرور', { exact: true }).click();
        await page.getByText('تم تغيير كلمة المرور. سجّل الدخول بكلمة المرور الجديدة.', { exact: true }).waitFor();
        assert.equal(await page.evaluate(async () => (await fetch('/sessions/whoami')).status), 401);
        const settingsUrl = page.url();
        await coverage.checkpoint(page);
        await Promise.all([
          page.waitForURL(url => url.origin === origin && url.pathname === '/', {waitUntil:'load'}),
          page.getByText('متابعة', { exact: true }).click(),
        ]);
        if (index !== 0) await page.getByRole('button', {name:'دخول', exact:true}).waitFor();
        if (index === 0) {
          await coverage.checkpoint(page);await page.goto(settingsUrl);
          await page.getByText('انتهت جلسة الاستعادة أو تغيّر الحساب. ابدأ الاستعادة مجددًا.', { exact: true }).waitFor();
          assert.equal(await page.getByLabel('كلمة المرور الجديدة', { exact: true }).count(), 0);
        }
        console.log('PASS', role, 'browser recovery');
      } finally {
        try { await coverage.finish(page); }
        finally { await page.close(); }
      }
    }
  } finally { await browser.close(); }
})().catch(() => {
  // Browser error messages can contain form values. Keep recovery secrets out of logs.
  console.error('FAIL browser recovery qualification at', phase, JSON.stringify(responses));
  process.exitCode = 1;
});

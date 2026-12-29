// Close an unused synthetic historical month through the Operator journey.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {chromium} = require(process.env.BTHWANI_PLAYWRIGHT_MODULE || path.join(process.cwd(), '.git/bthwani-browser-tools/node_modules/playwright-core'));
const state = process.env.BTHWANI_SYNTHETIC_STATE;
const port = process.env.BTHWANI_PORT || '60279';
if (!state || !/^\d+$/.test(port)) throw Error('Provide synthetic state and local port');

(async () => {
  const browser = await chromium.launch({channel: 'chrome', args: ['--no-sandbox', '--no-proxy-server']});
  try {
    const context = await browser.newContext({locale: 'ar', viewport: {width: 1440, height: 1000}});
    const origin = `http://operator.localhost:${port}`;
    const [identifier, password] = fs.readFileSync(path.join(state, 'operator.txt'), 'utf8').trim().split('\n');
    const flow = await (await context.request.get(origin + '/self-service/login/browser', {headers: {Accept: 'application/json'}})).json();
    const csrf_token = flow.ui.nodes.find(n => n.attributes.name === 'csrf_token').attributes.value;
    const login = await context.request.post(origin + '/self-service/login?flow=' + encodeURIComponent(flow.id), {
      headers: {Accept: 'application/json', Origin: origin, Referer: origin + '/'},
      data: {method: 'password', identifier, password, csrf_token}, maxRedirects: 0,
    });
    assert.ok(login.ok() || login.status() === 303);
    const page = await context.newPage();
    await page.goto(origin + '/#/ledger', {waitUntil: 'domcontentloaded', timeout: 120000});
    const panel = page.locator('.ant-card').filter({hasText: 'إقفال الفترات المحاسبية وقيود التسوية'}).last();
    await panel.getByLabel('الشهر المراد قفله').waitFor({timeout: 60000});
    const month = '2001-01';
    assert.equal(await panel.getByText(month, {exact: true}).count(), 0, 'Reset synthetic profile before repeating');
    await panel.getByLabel('الشهر المراد قفله').fill(month);
    await panel.getByLabel('ملاحظة قفل الفترة').fill('إقفال تجريبي للتحقق');
    await panel.getByRole('button', {name: 'قفل الفترة', exact: true}).click();
    await page.getByRole('button', {name: 'تأكيد القفل'}).click();
    await panel.getByText('تم قفل الفترة المحاسبية ' + month + ' نهائيًا.').waitFor();
    await page.reload();
    await panel.getByText(month, {exact: true}).waitFor({timeout: 60000});
    assert.equal(await panel.evaluate(el => !!el.closest('[dir="rtl"]') || getComputedStyle(el).direction === 'rtl'), true);
    if (process.env.BTHWANI_AXE_PATH) {
      await page.addScriptTag({path: process.env.BTHWANI_AXE_PATH});
      const violations = await panel.evaluate(async el => (await window.axe.run(el, {
        runOnly: {type: 'tag', values: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa']},
      })).violations.map(v => v.id));
      assert.deepEqual(violations, []);
    }
    console.log('PASS Operator period close, durable readback and RTL');
  } finally {
    await browser.close();
  }
})().catch(e => { console.error(e.stack); process.exitCode = 1; });

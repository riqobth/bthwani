// Verify the installation control in an authenticated synthetic Operator preview.
const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {launchBrowser} = require('../_shared/browser-launch.cjs');

async function verify() {
  const [origin,email,password] = JSON.parse(readFileSync(0,'utf8'));
  assert.match(origin,/^http:\/\/operator\.localhost:[0-9]+$/);
  const browser = await launchBrowser();
  try {
    const page = await browser.newPage();
    await page.goto(origin);
    await page.getByLabel('البريد الإلكتروني').fill(email);
    await page.getByLabel('كلمة المرور').fill(password);
    await page.getByRole('button',{name:'دخول',exact:true}).click();
    await page.getByRole('button',{name:'عرض تفاصيل طلبات بانتظار التسوية',exact:true}).waitFor();
    await page.evaluate(()=>{
      const event=new Event('beforeinstallprompt',{cancelable:true});
      Object.assign(event,{prompt:async()=>{window.__promptCalled=true;},userChoice:Promise.resolve({outcome:'dismissed'})});
      window.dispatchEvent(event);
    });
    const install=page.getByRole('button',{name:'تثبيت بثواني للمشغّل',exact:true});
    await install.click();
    await install.waitFor({state:'hidden'});
    assert.equal(await page.evaluate(()=>window.__promptCalled),true);
    console.log('PASS Operator installation control');
  } finally {
    await browser.close();
  }
}
verify().catch(error=>{console.error(error);process.exitCode=1;});

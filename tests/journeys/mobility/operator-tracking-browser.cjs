// Synthetic Operator preview. Supply [origin,email,password] on stdin.
const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {launchBrowser} = require('../_shared/browser-launch.cjs');

async function verify() {
  const [origin,email,password] = JSON.parse(readFileSync(0,'utf8'));
  assert.match(origin,/^http:\/\/operator\.localhost:[0-9]+$/);
  const browser = await launchBrowser();
  try {
    const page = await browser.newPage({viewport:{width:1200,height:850}});
    let reads=0;
    await page.route('**/operator/mobility/rides',route=>{
      assert.equal(route.request().method(),'GET');
      reads++;
      return reads===2 ? route.fulfill({status:503,json:{error:'unavailable'}}) : route.continue();
    });
    await page.goto(origin);
    await page.getByLabel('البريد الإلكتروني').fill(email);
    await page.getByLabel('كلمة المرور').fill(password);
    await page.getByRole('button',{name:'دخول',exact:true}).click();
    await page.getByRole('button',{name:'عرض تفاصيل طلبات بانتظار التسوية',exact:true}).waitFor();
    await page.goto(`${origin}/#/mobility`);
    await page.getByText('رحلات نقل الركاب المستقلة',{exact:true}).waitFor();
    await page.waitForFunction(()=>!document.querySelector('.ant-spin-spinning'));
    await page.getByText('تعذّر تحديث رحلات الركاب. قد تكون القائمة المعروضة قديمة.',{exact:true}).waitFor({timeout:35000});
    await page.getByText('تعذّر تحديث رحلات الركاب. قد تكون القائمة المعروضة قديمة.',{exact:true}).waitFor({state:'hidden',timeout:35000});
    assert.ok(reads>=3,'Polling must recover without a manual refresh');
    await page.evaluate(()=>{window.location.hash='#/ledger';});
    await page.getByRole('heading',{name:'دفتر الأستاذ',exact:true}).waitFor();
    const stoppedAt=reads;
    await new Promise(resolve=>setTimeout(resolve,16000));
    assert.equal(reads,stoppedAt,'Inactive sections must stop polling');
    await page.close();
    console.log('PASS Operator ride monitoring detects failure and automatically recovers');
  } finally {
    await browser.close();
  }
}
verify().catch(error=>{console.error(error);process.exitCode=1;});

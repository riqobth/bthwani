// Verify reuse of a Customer's selected saved address for nearby Store ordering.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require(process.env.BTHWANI_PLAYWRIGHT_MODULE ||
  path.join(process.cwd(), '.git/bthwani-browser-tools/node_modules/playwright-core'));
const origin = 'http://customer.localhost:' + (process.env.BTHWANI_PORT || '60279');
const state = process.env.BTHWANI_SYNTHETIC_STATE;
if (!state) throw Error('Provide BTHWANI_SYNTHETIC_STATE for the local synthetic profile');

(async () => {
  const browser = await chromium.launch({channel:'chrome',args:['--no-sandbox','--no-proxy-server']});
  try {
    const context = await browser.newContext({locale:'ar',viewport:{width:390,height:844},reducedMotion:'reduce'});
    const [identifier,password] = fs.readFileSync(path.join(state,'customer.txt'),'utf8').trim().split('\n');
    const flow = await (await context.request.get(origin+'/self-service/login/browser',{headers:{Accept:'application/json'}})).json();
    const csrf_token = flow.ui.nodes.find(node=>node.attributes.name==='csrf_token').attributes.value;
    const login = await context.request.post(origin+'/self-service/login?flow='+encodeURIComponent(flow.id),{
      headers:{Accept:'application/json',Origin:origin,Referer:origin+'/'},
      data:{method:'password',identifier,password,csrf_token},maxRedirects:0,
    });
    assert.ok(login.ok() || login.status()===303);
    const page = await context.newPage();
    page.setDefaultTimeout(30000);
    await page.goto(origin+'/?account=1&accountSection=addresses');
    await page.getByRole('button',{name:'عنوان توصيل جديد'}).click();
    const label = 'عنوان اختبار ترتيب المتاجر '+Date.now();
    await page.getByLabel('تسمية العنوان').fill(label);
    await page.getByLabel('اسم المستلم المحفوظ').fill('مستلم تجريبي');
    await page.getByRole('button',{name:'استخدام عنوان تجريبي'}).click();
    await page.getByRole('button',{name:'استخدام موقع تجريبي'}).click();
    await page.getByRole('button',{name:'حفظ العنوان'}).click();
    await page.getByText(label,{exact:true}).waitFor();
    await page.goto(origin+'/');
    await page.getByRole('tab',{name:'الأقرب'}).waitFor();
    await page.getByRole('tab',{name:'الأقرب'}).click();
    await page.getByText('موقع ترتيب المتاجر',{exact:true}).waitFor();
    await page.getByRole('button',{name:'إغلاق',exact:true}).click();
    await page.getByRole('button',{name:/الموقع/}).first().click();
    await page.getByRole('button',{name:new RegExp(label)}).click();
    await page.getByRole('tab',{name:'الأقرب'}).click();
    await page.getByText('المسافة من '+label,{exact:false}).waitFor();
    assert.equal(await page.getByText('موقع ترتيب المتاجر',{exact:true}).count(),0);
    assert.equal(await page.locator('html').getAttribute('dir'),'rtl');
    if(process.env.BTHWANI_AXE_PATH){
      await page.addScriptTag({path:process.env.BTHWANI_AXE_PATH});
      const violations=await page.evaluate(async()=>(
        await window.axe.run(document,{runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa']}})
      ).violations.map(item=>item.id));
      assert.deepEqual(violations,[]);
    }
    if(process.env.BTHWANI_NEARBY_SCREENSHOT)await page.screenshot({path:process.env.BTHWANI_NEARBY_SCREENSHOT});
    await page.getByRole('button',{name:'تغيير موقع الترتيب'}).click();
    await page.getByText('موقع ترتيب المتاجر',{exact:true}).waitFor();
    await page.getByRole('button',{name:'إغلاق',exact:true}).click();
    await page.getByRole('button',{name:'إلغاء موقع الترتيب'}).click();
    await page.getByTestId(/^discovery-store-\d+$/).first().click();
    await page.getByTestId('store-handover-choice').waitFor();
    await page.goto(origin+'/?account=1&accountSection=addresses');
    const card=page.locator('[data-testid^="saved-address-"]').filter({hasText:label});
    await card.getByRole('button',{name:'حذف',exact:true}).click();
    await card.getByRole('button',{name:'تأكيد الحذف'}).click();
    await page.getByText(label,{exact:true}).waitFor({state:'detached'});
    console.log('PASS saved address reuse, fallback picker, change and clear nearby origin');
  } finally { await browser.close(); }
})().catch(error=>{console.error(error);process.exitCode=1});

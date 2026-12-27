const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {openOperatorSection}=require('../_shared/operator-navigation.cjs');

async function run(){
 const root=process.env.BTHWANI_SYNTHETIC_LOGIN_DIR,port=process.env.BTHWANI_PREVIEW_PORT||'60279';
 if(!root||!/^\d+$/.test(port))throw new Error('Synthetic preview configuration required');
 const [email,password]=readFileSync(root+'/operator.txt','utf8').trim().split('\n');
 const browser=await launchBrowser();
 try{
  const page=await browser.newPage({viewport:{width:360,height:800}});
  const button=name=>page.getByRole('button',{name,exact:true});
  await page.goto('http://operator.localhost:'+port);
  await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(email);
  await page.getByLabel('كلمة المرور',{exact:true}).fill(password);
  await button('دخول').click();
  await button('فتح القائمة').waitFor({timeout:30000});
  await button('فتح القائمة').click();
  const drawer=page.locator('.ant-drawer-open');
  await drawer.waitFor();
  const box=await drawer.locator('.ant-drawer-content-wrapper').boundingBox();
  assert.ok(box&&box.width<=360,'Navigation drawer must fit the viewport');
  await page.keyboard.press('Escape');
  await drawer.waitFor({state:'hidden'});
  await openOperatorSection(page,'دعم الطلبات');
  await drawer.waitFor({state:'hidden'});
  console.log('PASS operator narrow drawer, dismissal and navigation');
 }finally{await browser.close()}
}
run().catch(e=>{console.error(e.message);process.exitCode=1});

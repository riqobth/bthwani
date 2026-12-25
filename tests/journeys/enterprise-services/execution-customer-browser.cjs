const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
const {default:AxeBuilder}=require('@axe-core/playwright');
const {launchBrowser}=require('../_shared/browser-launch.cjs');
const {serveFixtureRole}=require('../_shared/fixture-role-bundle.cjs');
const {BrowserCoverage}=require('../_shared/browser-coverage.cjs');

function displayedDate(text,label,value){
 assert.ok(typeof value==='string'&&Number.isFinite(Date.parse(value)),'invalid execution timestamp');
 const options={calendar:'gregory',timeZone:'Asia/Aden',year:'numeric',month:'short',day:'numeric',
  hour:'numeric',minute:'2-digit'};
 const expected=[undefined,true,false].map(clock=>new Intl.DateTimeFormat('ar-YE',{
  ...options,...(clock===undefined?{}:{hour12:!clock}),
 }).format(new Date(value)));
 assert.ok(expected.some(date=>text===`${label} · ${date}`),'displayed timestamp differs from the stored event');
}

async function login(page,credentials){
 await page.getByLabel('البريد الإلكتروني',{exact:true}).fill(credentials[0]);
 await page.getByLabel('كلمة المرور',{exact:true}).fill(credentials[1]);
 await page.getByRole('button',{name:'دخول',exact:true}).click();
 await page.getByRole('button',{name:'تسجيل الخروج',exact:true}).waitFor();
 await page.getByRole('button',{name:'طلب خدمة جديدة',exact:true}).waitFor();
}

async function logout(page){
 await page.getByRole('button',{name:'تسجيل الخروج',exact:true}).click();
 await page.getByLabel('البريد الإلكتروني',{exact:true}).waitFor();
}

async function openRequest(page,id){
 await page.getByRole('button',{name:new RegExp(`#${id} ·`)}).click();
 await page.getByText(`طلب الخدمة #${id}`,{exact:true}).waitFor();
}

async function accessibility(page){
 const result=await new AxeBuilder({page}).include('[data-testid="customer-enterprise"]')
  .withTags(['wcag2a','wcag2aa','wcag21a','wcag21aa','wcag22aa']).analyze();
 assert.deepEqual(result.violations.map(v=>({
  id:v.id,nodes:v.nodes.map(n=>({target:n.target,html:n.html,summary:n.failureSummary})),
 })),[]);
 console.log('PASS Customer completed service WCAG 2.2 AA');
}

// The owning fixture provides a completed request and a different Customer.
// The browser uses the real built Customer bundle and authenticated API.
(async()=>{
 const [url,customerCredentials,otherCredentials,rawId]=JSON.parse(readFileSync(0,'utf8'));
 assert.match(url,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
 const id=Number(rawId);
 assert.ok(Number.isSafeInteger(id)&&id>0,'invalid request id');
 assert.ok(Array.isArray(customerCredentials)&&Array.isArray(otherCredentials)&&
  customerCredentials[0]!==otherCredentials[0],'distinct Customer credentials required');
 const browser=await launchBrowser();
 const coverage=new BrowserCoverage();
 try{
  const context=await browser.newContext({viewport:{width:390,height:844}});
  const page=await context.newPage();
  await coverage.start(page,'customer',url);
  await serveFixtureRole(page,url,'customer');
  await page.goto(`${url}/?enterprise=1`);
  await login(page,customerCredentials);
  const api=context.request;
  const path=`${url}/logistics/service-requests/${id}`;
  const response=await api.get(path,{headers:{'X-BTHWANI-Service-Projection':'2'}});
  assert.equal(response.status(),200);
  const row=await response.json();
  assert.equal(row.id,id);
  assert.equal(row.status,'completed');
  assert.ok(row.quote&&row.acceptedQuoteRevision===row.quote.revision,'accepted quote revision mismatch');
  const times=[row.acceptedAt,row.executionStartedAt,row.executionCompletedAt].map(Date.parse);
  assert.ok(times.every(Number.isFinite)&&times[0]<=times[1]&&times[1]<=times[2],
   'execution event timestamps must follow acceptance in order');
  for(const field of ['operatorPersonId','operatorId','commandId','commandKey','operator_person_id','command_key']){
   assert.equal(Object.hasOwn(row,field),false,'operator metadata disclosed to Customer');
  }
  await openRequest(page,id);
  await page.getByText('اكتمل التنفيذ',{exact:true}).waitFor();
  await page.getByText(row.quote.scope,{exact:true}).waitFor();
  await page.getByText(row.policy.quoteTerms,{exact:false}).first().waitFor();
  await page.getByText(row.policy.cancellationTerms,{exact:false}).first().waitFor();
  assert.equal(row.quote.currency,'YER');
  assert.equal(row.quote.amountMinor,1750);
  await page.getByText('17.50 YER',{exact:true}).waitFor();
  for(const [label,value] of [['بدء التنفيذ',row.executionStartedAt],['اكتمال التنفيذ',row.executionCompletedAt]]){
   const event=page.getByText(new RegExp(`^${label} · `));
   await event.waitFor();
   displayedDate(await event.textContent(),label,value);
  }
  assert.equal(await page.getByRole('button',{name:'مراجعة قبول العرض',exact:true}).count(),0);
  assert.equal(await page.getByRole('button',{name:'إلغاء الطلب',exact:true}).count(),0);
  await accessibility(page);
  await logout(page);
  assert.equal(await page.getByText(`طلب الخدمة #${id}`,{exact:true}).count(),0);
  await login(page,otherCredentials);
  assert.equal(await page.getByRole('button',{name:new RegExp(`#${id} ·`)}).count(),0);
  assert.equal(await page.getByText(row.quote.scope,{exact:true}).count(),0);
  assert.equal((await api.get(path)).status(),404);
  for(const document of row.documents){
   assert.equal((await api.get(`${path}/documents/${document.id}`)).status(),404);
  }
  await logout(page);
  await login(page,customerCredentials);
  await openRequest(page,id);
  await page.getByText('اكتمل التنفيذ',{exact:true}).waitFor();
  await page.getByText(row.quote.scope,{exact:true}).waitFor();
  console.log('PASS Customer completed service, accepted quote, timestamps and account isolation');
 }finally{
  try{await coverage.finishAll()}finally{await browser.close()}
 }
})().catch(error=>{console.error(error);process.exitCode=1});

// Verify the local synthetic Operator journey and its protected read contract.
const assert = require("node:assert/strict");
const {chromium,login} = require("./browser-synthetic-session.cjs");
async function audit(page,element){
 await page.addScriptTag({path:process.env.BTHWANI_AXE_PATH});
 const violations=await element.evaluate(async el=>(await window.axe.run(el,{
  runOnly:{type:"tag",values:["wcag2a","wcag2aa","wcag21a","wcag21aa"]}
 })).violations.map(v=>({id:v.id,nodes:v.nodes.map(n=>({target:n.target,html:n.html.slice(0,250)}))})));
 assert.deepEqual(violations,[]);
}

(async () => {
 const browser = await chromium.launch({channel:"chrome",args:["--no-sandbox","--no-proxy-server"]});
 try {
  const {page,origin,context} = await login(browser,"operator");
  const anonymous = await browser.newContext();
  const denied = await anonymous.request.get(`${origin}/operator/system/observability?minutes=1`);
  assert.equal(denied.status(),401);
  await anonymous.close();
  await page.goto(origin);
  await page.getByRole("button",{name:"إدارة المنصة",exact:true}).click();
  await page.getByRole("button",{name:"مراقبة النظام",exact:true}).click();
  await page.getByRole("heading",{name:"حركة الطلبات والأخطاء"}).waitFor();
  const response = await context.request.get(`${origin}/operator/system/observability?minutes=1`);
  assert.equal(response.status(),200);
  assert.equal(response.headers()["cache-control"],"no-store");
  const report = await response.json();
  assert.ok(Array.isArray(report.http) && Array.isArray(report.queries) && Array.isArray(report.jobs));
  assert.ok(Object.hasOwn(report.pool,"limit"));
  for (let batch=0;batch<40;batch++) {
   const reads=await Promise.all(Array.from({length:10},()=>context.request.get(`${origin}/public/cities`)));
   assert.ok(reads.every(response=>response.status()===200));
  }
  // The runtime samples every 15 seconds. Confirm real requests reach history.
  await page.waitForTimeout(17000);
  const collected = await (await context.request.get(`${origin}/operator/system/observability?minutes=1`)).json();
  assert.ok(collected.requests>0);
  assert.ok(collected.timeline.length>0 && collected.timeline.length<=160);
  assert.ok(collected.routes.length>0 && collected.routes.length<=20);
  assert.ok(collected.p95Millis!==null);
  assert.ok(collected.http.some(row=>row.route==="/operator/system/observability"));
  assert.ok(collected.queries.some(row=>row.job));
  const day = await (await context.request.get(`${origin}/operator/system/observability?minutes=1440`)).json();
  assert.ok(day.jobs.some(row=>row.job==="provider_reconciliation" && row.count>0),"Expected real startup job execution");
  assert.ok(day.timeline.some(point=>point.jobs>0),"Expected job execution in the timeline");
  assert.ok(day.dependencies.some(row=>row.name==="identity" && row.count>0),"Expected real identity dependency calls");
  assert.ok(day.timeline.some(point=>point.dependencies>0),"Expected dependency calls in the timeline");
  const dependencyHeading = page.getByRole("heading",{name:"الخدمات المرتبطة"});
  await dependencyHeading.waitFor();
  await dependencyHeading.locator("../../..").getByRole("button",{name:"عرض البيانات"}).click();
  await page.getByText("تفاصيل الخدمات المرتبطة",{exact:true}).waitFor();
  await page.getByRole("columnheader",{name:"الخدمة",exact:true}).waitFor();
  const jobHeading = page.getByRole("heading",{name:"تنفيذ المهام الخلفية"});
  await jobHeading.waitFor();
  if(process.env.BTHWANI_DASHBOARD_CAPTURE_DIR) {
   const path=require("node:path");
   await jobHeading.locator("../../..").screenshot({path:path.join(process.env.BTHWANI_DASHBOARD_CAPTURE_DIR,"dashboard-jobs.png")});
  }
  assert.equal(typeof collected.poolWaitMillis,"number");
  assert.equal(typeof collected.poolWaitCount,"number");
  assert.equal(typeof collected.poolCancelled,"number");
  assert.equal(collected.postgresState,"available");
  assert.ok(collected.webhookQueue !== null,"Restricted queue collector must be available");
  assert.ok(collected.timeline.some(point=>point.webhookQueueAvailable));
  assert.ok(collected.statements.some(row=>row.calls>0));
  assert.ok(Array.isArray(collected.databaseWaits));
  assert.ok(collected.traces.some(trace=>trace.route==="/public/cities" && trace.queries>0),
    "Expected at least one sampled request with correlated database work");
  const invalid = await context.request.get(`${origin}/operator/system/observability?minutes=2`);
  assert.equal(invalid.status(),400);
  await page.getByRole("radio",{name:"5 دقائق"}).check();
  await page.getByRole("button",{name:"تحديث القياسات"}).click();
  await page.getByRole("heading",{name:"قاعدة البيانات والمهام"}).waitFor();
  await page.getByRole("button",{name:"عرض البيانات"}).first().click();
  await page.getByText("بيانات العينات الزمنية",{exact:true}).waitFor();
  assert.equal(await page.locator(".system-details").first().getAttribute("open"),"");
  await page.getByRole("radio",{name:"الأخطاء",exact:true}).check();
  await page.getByRole("radio",{name:"الزمن",exact:true}).check();
  await page.locator(".system-bar-row").first().click();
  await page.getByText("عينات الطلبات التي تشمل هذا المسار",{exact:true}).waitFor();
  await page.getByRole("button",{name:"إغلاق التفاصيل"}).click();
  await page.getByRole("button",{name:/أخطاء الخادم 5xx/}).click();
  await page.getByRole("button",{name:"عرض جميع الحالات"}).click();
  await page.getByRole("button",{name:"عرض البيانات"}).last().click();
  assert.equal(await page.getByText("عمليات قاعدة البيانات والمهام",{exact:true}).count(),1);
  const databaseDetails = page.locator("details").filter({has:page.getByText("عمليات قاعدة البيانات والمهام",{exact:true})});
  if (!(await databaseDetails.evaluate(el=>el.open))) await page.getByText("عمليات قاعدة البيانات والمهام",{exact:true}).click();
  await page.getByRole("heading",{name:"تنفيذ المهام حسب النتيجة"}).waitFor();
  await page.getByRole("button",{name:"عرض",exact:true}).first().click();
  await page.getByText("عينات الطلبات التي تشمل هذا المسار",{exact:true}).waitFor();
  await audit(page,page.locator(".system-dashboard"));
  await page.evaluate(()=>localStorage.setItem("bthwani.operator.color-preference.v1","dark"));
  await page.reload();
  await page.getByRole("heading",{name:"حركة الطلبات والأخطاء"}).waitFor();
  if(process.env.BTHWANI_DASHBOARD_CAPTURE_DIR) {
   const path=require("node:path");
   await page.evaluate(()=>window.scrollTo(0,0));
   await page.screenshot({path:path.join(process.env.BTHWANI_DASHBOARD_CAPTURE_DIR,"dashboard-dark.png")});
  }
  await page.setViewportSize({width:800,height:900});
  await audit(page,page.locator(".system-dashboard"));
  assert.ok(await page.locator(".system-dashboard").evaluate(el=>el.scrollWidth<=el.clientWidth+1),"Dashboard overflows horizontally");
  const reportUrl = "**/operator/system/observability?*";
  await page.route(reportUrl,route=>route.fulfill({status:503,json:{}}));
  await page.getByRole("button",{name:"تحديث القياسات"}).click();
  await page.getByText("تعذر تحميل القياسات",{exact:true}).waitFor();
  await page.unroute(reportUrl);
  await page.getByRole("button",{name:"تحديث القياسات"}).click();
  await page.getByRole("heading",{name:"حركة الطلبات والأخطاء"}).waitFor();
  await page.route(reportUrl,route=>route.fulfill({status:403,json:{}}));
  await page.getByRole("button",{name:"تحديث القياسات"}).click();
  await page.getByText("لا تملك صلاحية مراقبة النظام",{exact:true}).waitFor();
  await page.unroute(reportUrl);
  await page.route(reportUrl,route=>route.fulfill({status:200,json:{
    ...collected,from:collected.to,partial:true,stale:true,requests:0,errors:0,clientErrors:0,p95Millis:null,
    timeline:[],routes:[],http:[],queries:[],traces:[],statements:[],databaseWaits:[],postgresState:"unavailable"
  }}));
  await page.getByRole("button",{name:"تحديث القياسات"}).click();
  await page.getByText("القياسات قديمة أو تعذر جمعها مؤخرًا",{exact:true}).waitFor();
  await page.getByText("لا توجد عينات مكتملة كافية للرسم بعد.").first().waitFor();
  await page.unroute(reportUrl);
  await page.getByRole("button",{name:"تحديث القياسات"}).click();
  await page.getByRole("heading",{name:"حركة الطلبات والأخطاء"}).waitFor();
  await page.unroute(reportUrl);
  await page.route(reportUrl,route=>route.fulfill({status:200,json:{...collected,
    webhookQueue:{oldestDueSeconds:90},timeline:collected.timeline.map(p=>({...p,webhookQueueAvailable:true,webhookOldestDueSeconds:90}))
  }}));
  await page.getByRole("button",{name:"تحديث القياسات"}).click();
  await page.getByText(/أقدم انتظار حالي 90 ثانية/).waitFor();
  const queueHeading=page.getByRole("heading",{name:"انتظار تسليم Webhook"});
  await queueHeading.locator("../../..").getByRole("button",{name:"عرض البيانات"}).click();
  await page.getByText("بيانات العينات الزمنية",{exact:true}).waitFor();
  const tableRegion=page.getByRole("region",{name:"جدول العينات الزمنية"});
  await tableRegion.focus();
  assert.equal(await tableRegion.evaluate(el=>el===document.activeElement),true);
  await page.unroute(reportUrl);
  await page.route(reportUrl,route=>route.fulfill({status:200,json:{...collected,webhookQueue:null}}));
  await page.getByRole("button",{name:"تحديث القياسات"}).click();
  await queueHeading.locator("../../..").getByText("القياس غير متاح",{exact:true}).waitFor();
  await page.unroute(reportUrl);
  await page.route(reportUrl,route=>route.fulfill({status:200,json:{...collected,webhookQueue:{oldestDueSeconds:null}}}));
  await page.getByRole("button",{name:"تحديث القياسات"}).click();
  await queueHeading.locator("../../..").getByText("لا توجد محاولات مستحقة الآن",{exact:true}).waitFor();
  await page.unroute(reportUrl);
  await context.close();
  console.log("PASS Operator system observability, protected API, periods, RTL and axe");
 } finally { await browser.close(); }
})().catch(error=>{console.error(error.message);process.exitCode=1});

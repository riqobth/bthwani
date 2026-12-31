// Verify the local synthetic Operator journey and its protected read contract.
const assert = require("node:assert/strict");
const {chromium,login,audit} = require("./browser-synthetic-session.cjs");

(async () => {
 const browser = await chromium.launch({channel:"chrome",args:["--no-sandbox","--no-proxy-server"]});
 try {
  const {page,origin,context} = await login(browser,"operator");
  const anonymous = await browser.newContext();
  const denied = await anonymous.request.get(origin+"/operator/system/observability?minutes=1");
  assert.equal(denied.status(),401);
  await anonymous.close();
  await page.goto(origin);
  await page.getByRole("button",{name:"إدارة المنصة",exact:true}).click();
  await page.getByRole("button",{name:"مراقبة النظام",exact:true}).click();
  await page.getByText("مسارات API",{exact:true}).waitFor();
  const response = await context.request.get(origin+"/operator/system/observability?minutes=1");
  assert.equal(response.status(),200);
  assert.equal(response.headers()["cache-control"],"no-store");
  const report = await response.json();
  assert.ok(Array.isArray(report.http) && Array.isArray(report.queries));
  assert.ok(Object.hasOwn(report.pool,"limit"));
  for (let batch=0;batch<40;batch++) {
   const reads=await Promise.all(Array.from({length:10},()=>context.request.get(origin+"/public/cities")));
   assert.ok(reads.every(response=>response.status()===200));
  }
  // The runtime samples every 15 seconds. Confirm real requests reach history.
  await page.waitForTimeout(17000);
  const collected = await (await context.request.get(origin+"/operator/system/observability?minutes=1")).json();
  assert.ok(collected.requests>0);
  assert.ok(collected.http.some(row=>row.route==="/operator/system/observability"));
  assert.ok(collected.queries.some(row=>row.job));
  assert.equal(typeof collected.poolWaitMillis,"number");
  assert.equal(typeof collected.poolWaitCount,"number");
  assert.equal(typeof collected.poolCancelled,"number");
  assert.equal(collected.postgresState,"available");
  assert.ok(collected.statements.some(row=>row.calls>0));
  assert.ok(Array.isArray(collected.databaseWaits));
  assert.ok(collected.traces.some(trace=>trace.route==="/public/cities" && trace.queries>0),
    "Expected at least one sampled request with correlated database work");
  const invalid = await context.request.get(origin+"/operator/system/observability?minutes=2");
  assert.equal(invalid.status(),400);
  await page.getByRole("radio",{name:"5 دقائق"}).check();
  await page.getByRole("button",{name:"تحديث القياسات"}).click();
  await page.getByText("عمليات قاعدة البيانات والمهام",{exact:true}).waitFor();
  await page.getByRole("button",{name:"عرض",exact:true}).first().click();
  await page.getByText("عينات الطلبات التي تشمل هذا المسار",{exact:true}).waitFor();
  await audit(page,page.getByText("مسارات API",{exact:true}).locator("..").locator(".."));
  await context.close();
  console.log("PASS Operator system observability, protected API, periods, RTL and axe");
 } finally { await browser.close(); }
})().catch(error=>{console.error(error.message);process.exitCode=1});

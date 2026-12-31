// Verify explicit product search and recovery in the local Customer web app.
const assert = require("node:assert/strict");
const {chromium,audit} = require("./browser-synthetic-session.cjs");

(async () => {
 const browser = await chromium.launch({channel:"chrome",args:["--no-sandbox","--no-proxy-server"]});
 try {
  const context = await browser.newContext({locale:"ar",viewport:{width:390,height:844}});
  const page = await context.newPage();
  const port = process.env.BTHWANI_PORT || "60279";
  let calls = [], pageAttempts = 0;
  await page.route("**/public/discovery/offers?*", async route => {
   const url = new URL(route.request().url());
   calls.push({query:url.searchParams.get("q"),offset:url.searchParams.get("offset")});
   if (url.searchParams.get("q") === "اختبار الصفحات") {
    if (url.searchParams.get("offset") === "0") return route.fulfill({json:Array.from({length:24},(_,i)=>({
     id:i+1,storeId:1,title:`منتج تجريبي ${i+1}`,unit:"قطعة",priceMinor:100,currency:"YER",centralPickup:true,pickupBranchIds:[]
    }))});
    pageAttempts++;
    return route.fulfill({status:pageAttempts===1?503:200,json:pageAttempts===1?{}:[]});
   }
   if (calls.length === 1) return route.fulfill({status:503,json:{}});
   return route.continue();
  });
  await page.goto(`http://customer.localhost:${port}/?browse=1&search=1`);
  await page.getByRole("tab",{name:"المنتجات"}).click({timeout:60000});
  const input = page.getByLabel("البحث عن منتج في جميع المتاجر");
  await input.fill("منتج اختبار لوحة المفاتيح غير موجود");
  await page.waitForTimeout(300);
  assert.equal(calls.length,0,"Typing must not issue a request");
  await input.press("Enter");
  await page.getByText("تعذّر البحث عن المنتجات الآن. أعد المحاولة.").waitFor();
  assert.equal(calls.length,1);
  await input.press("Enter");
  await page.getByText("لا توجد منتجات مطابقة في المتاجر المشاركة.").waitFor();
  assert.deepEqual(calls,[0,1].map(()=>({query:"منتج اختبار لوحة المفاتيح غير موجود",offset:"0"})));
  await audit(page,page.getByTestId("discovery-product-search"));
  if (process.env.BTHWANI_SEARCH_CAPTURE) await page.screenshot({path:process.env.BTHWANI_SEARCH_CAPTURE});
  await page.getByRole("button",{name:"البحث بالباركود",exact:true}).click();
  await page.getByText("البحث بالباركود في المتاجر",{exact:true}).waitFor();
  await page.getByRole("button",{name:"العودة إلى البحث",exact:true}).click();
  assert.equal(await input.inputValue(),"منتج اختبار لوحة المفاتيح غير موجود");
  await input.fill("اختبار الصفحات");
  await input.press("Enter");
  await page.getByRole("button",{name:"النتائج التالية"}).click();
  await page.getByText("تعذّر البحث عن المنتجات الآن. أعد المحاولة.").waitFor();
  await page.getByRole("button",{name:"بحث في كل المتاجر"}).click();
  await page.getByText("لا توجد نتائج إضافية.").waitFor();
  assert.deepEqual(calls.slice(2).map(x=>x.offset),["0","24","24"]);
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
  await context.close();
  console.log("PASS Customer keyboard search, no typing requests, retry, RTL, narrow layout and axe");
 } finally { await browser.close(); }
})().catch(error=>{console.error(error.message);process.exitCode=1;});

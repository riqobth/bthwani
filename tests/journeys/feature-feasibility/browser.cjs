const assert = require('node:assert/strict');
const { AxeBuilder } = require('@axe-core/playwright');
const { launchBrowser } = require('../_shared/browser-launch.cjs');

async function verify() {
  const origin = process.env.BTHWANI_OPERATOR_URL || 'http://127.0.0.1:61103';
  const url = new URL(origin);
  assert.equal(url.protocol, 'http:');
  assert.ok(['127.0.0.1', 'operator.localhost'].includes(url.hostname));
  const browser = await launchBrowser();
  try {
    const context = await browser.newContext({ viewport: { width: 1280, height: 850 } });
    const page = await context.newPage();
    const writes = [];
    await page.route('**/*', route => {
      const request = route.request();
      if (!['fetch', 'xhr'].includes(request.resourceType())) return route.continue();
      const path = new URL(request.url()).pathname;
      if (request.method() !== 'GET') writes.push(path);
      if (path === '/me') return route.fulfill({ json: { personId: 1, merchantState: 'none', captainState: 'none', isOperator: true } });
      if (path === '/operator/store-submissions') return route.fulfill({ json: [] });
      if (path === '/operator/support/cases') return route.fulfill({ json: { items: [], more: false } });
      return route.fulfill({ status: 503, json: {} });
    });
    await page.goto(origin + '/#/delivery-subscriptions');
    await page.getByText('دراسة اشتراك التوصيل', { exact: true }).waitFor();
    await page.getByRole('button',{name:'مقارنة خطة تجريبية ثانية'}).click();
    await page.getByLabel('سعر الخطة الثانية').fill('3000');
    await page.getByRole('img',{name:'رسم صافي التوفير وتكلفة المنصة للخطة الأولى والثانية'}).waitFor();
    await page.getByText(/التعادل للعميل غير ممكن ضمن الحد/).waitFor();
    await page.getByRole('button',{name:'إغلاق المقارنة'}).click();
    if (process.env.BTHWANI_FEASIBILITY_SCREENSHOT) {
      await page.getByRole('region', { name: 'اشتراكات التوصيل' }).screenshot({
        path: process.env.BTHWANI_FEASIBILITY_SCREENSHOT,
      });
    }
    const audit = await new AxeBuilder({ page }).include('[aria-label="اشتراكات التوصيل"]')
      .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa']).analyze();
    assert.deepEqual(audit.violations.map(v => v.id), [], 'feasibility accessibility violations');
    await page.getByLabel('سعر الخطة التجريبي', { exact: true }).fill('1000');
    await page.getByLabel('مدة الخطة بالأيام').fill('90');
    await page.getByLabel('الحد الأدنى لقيمة الطلب').fill('600');
    await page.getByRole('button', { name: 'معاينة صفحة العميل' }).click();
    await page.getByText('معاينة داخلية فقط').waitFor();
    await page.getByRole('button', { name: 'إغلاق معاينة العميل' }).click();
    await page.getByText('هامش المنصة التقديري (وحدة تجريبية)', { exact: true }).waitFor();
    assert.equal(await page.getByRole('button', { name: 'بدء الاشتراك التجريبي' }).isDisabled(), true);
    await page.getByRole('checkbox', { name: 'أوافق على شروط الخطة التجريبية' }).check();
    await page.getByRole('checkbox', { name: 'السماح بتجربة التجديد عند انتهاء المدة' }).check();
    await page.getByRole('button', { name: 'بدء الاشتراك التجريبي' }).click();
    await page.getByRole('button', { name: 'تجربة توصيل طلب' }).click();
    await page.getByText('قيمة الطلب أقل من الحد التجريبي').waitFor();
    await page.getByLabel('قيمة الطلب التجريبي').fill('600');
    await page.getByRole('button', { name: 'تجربة توصيل طلب' }).click();
    await page.getByRole('button', { name: 'إعادة إرسال الطلب الأخير' }).click();
    await page.getByText(/1 من 4 توصيلات/).waitFor();
    await page.getByRole('button', { name: 'جدولة الإلغاء' }).click();
    await page.getByRole('button', { name: 'الانتقال إلى نهاية المدة' }).click();
    await page.getByRole('button', { name: 'تجربة توصيل طلب' }).click();
    await page.getByText('انتهت مدة الخطة').waitFor();
    assert.equal(await page.getByRole('button', { name: 'تجربة التجديد' }).count(), 0);
    await page.getByRole('button', { name: 'إعادة دورة الاشتراك' }).click();
    await page.getByRole('checkbox', { name: 'أوافق على شروط الخطة التجريبية' }).check();
    await page.getByRole('checkbox', { name: 'السماح بتجربة التجديد عند انتهاء المدة' }).check();
    await page.getByRole('button', { name: 'بدء الاشتراك التجريبي' }).click();
    await page.getByRole('button', { name: 'الانتقال إلى نهاية المدة' }).click();
    await page.getByRole('checkbox', { name: 'أؤكد شروط التجديد التجريبي' }).check();
    await page.getByRole('button', { name: 'تجربة التجديد' }).click();
    await page.getByText(/0 من 4 توصيلات/).waitFor();
    await page.goto(origin + '/#/feature-feasibility');
    await page.getByText('دراسات محلية تجريبية', { exact: true }).waitFor();
    await page.getByRole('radio', { name: 'عجلة الجوائز' }).click();
    await page.getByLabel('رقم السحب من 0 إلى 9999').fill('9999');
    await page.getByRole('button', { name: 'إجراء سحب تجريبي' }).click();
    await page.getByText('customer-1', { exact: true }).waitFor();
    await page.getByLabel('معرّف المشارك التجريبي').fill('customer-1');
    await page.getByRole('button', { name: 'إجراء سحب تجريبي' }).click();
    await page.getByText('شارك هذا المستخدم في الفترة الحالية').waitFor();
    await page.getByLabel('معرّف المشارك التجريبي').fill('customer-2');
    await page.getByRole('button',{name:'سحب عشوائي تجريبي'}).click();
    await page.getByText('customer-2',{exact:true}).waitFor();
    await page.getByRole('radio', { name: 'الإعلانات المبوبة' }).click();
    await page.getByRole('button', { name: 'حفظ المسودة' }).click();
    await page.getByRole('button', { name: 'إرسال للمراجعة' }).click();
    await page.getByRole('button', { name: 'قبول المشغّل' }).click();
    await page.getByRole('button', { name: 'إرسال استفسار تجريبي' }).click();
    await page.getByRole('button', { name: 'الانتقال إلى انتهاء المدة' }).click();
    await page.getByRole('button', { name: 'إنهاء الإعلان' }).click();
    await page.getByText(/منتهي · سلع/).waitFor();
    await page.getByRole('radio', { name: 'الذكاء المدفوع' }).click();
    await page.getByLabel('سعر الخطة الشهري المقترح').fill('400');
    await page.getByText('الهامش قبل المصاريف الأخرى', { exact: true }).waitFor();
    await page.getByRole('button', { name: 'إعادة تقدير الخطة' }).click();
    assert.equal(await page.getByLabel('سعر الخطة الشهري المقترح').inputValue(), '500');
    await page.getByRole('button', { name: 'حجز طلب' }).click();
    await page.getByRole('button', { name: 'تسجيل نتيجة مجهولة' }).click();
    await page.getByText(/request-1 · مجهول/).waitFor();
    await page.getByRole('button', { name: 'مطابقة التكلفة' }).click();
    await page.getByText(/request-1 · تمت المطابقة/).waitFor();
    await page.getByRole('button', { name: 'إيقاف الطلبات الجديدة' }).click();
    await page.getByLabel('معرّف الطلب').fill('request-2');
    await page.getByRole('button', { name: 'حجز طلب' }).click();
    await page.getByText('الميزانية لا تسمح بطلب جديد').waitFor();
    await page.setViewportSize({ width: 390, height: 844 });
    await page.emulateMedia({ colorScheme: 'dark' });
    await page.getByRole('button', { name: 'فتح اشتراكات التوصيل في التسويق' }).click();
    await page.getByRole('region', { name: 'اشتراكات التوصيل' }).waitFor();
    await page.goto(origin + '/#/marketing-overview');
    await page.getByRole('button', { name: 'فتح اشتراكات التوصيل' }).click();
    await page.getByRole('region', { name: 'اشتراكات التوصيل' }).waitFor();
    assert.deepEqual(writes, [], 'studies must not send writes');
    console.log('PASS Operator feasibility studies, local state, compact layout and no writes');
  } finally {
    await browser.close();
  }
}
verify().catch(error => { console.error(error.message); process.exitCode = 1; });

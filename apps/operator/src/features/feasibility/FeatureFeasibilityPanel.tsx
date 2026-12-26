import { useState, type ReactNode } from 'react';
import { Alert, Button, Card, Checkbox, Input, InputNumber, Radio, Select, Space, Statistic, Typography } from 'antd';
import {
  budgetUsed, changeListing, createBudget, createListing, drawWheel, estimateDelivery, estimateWheel, estimateIntelligencePlan,
  cancelDeliveryPlan, startDeliveryPlan, useDeliveryPlan as consumeDeliveryPlan,
  listingCategories, markUnknown, reserveBudget, settleBudget, stopBudget, wheelPrizes,
  type Budget, type Listing, type ListingAction, type ListingCategory,
} from './feasibility';

const grid = { display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(min(100%, 165px), 1fr))', gap: 16 };
const units = 'وحدة تجريبية';

function Field({ label, id, children }: { label: string; id: string; children: ReactNode }) {
  return <div><label htmlFor={id} style={{ display: 'block', marginBottom: 6 }}>{label}</label>{children}</div>;
}

function NumberField({ label, id, value, max, onChange }: {
  label: string; id: string; value: number; max: number; onChange: (value: number) => void;
}) {
  return <Field label={label} id={id}><InputNumber id={id} min={0} max={max} precision={0} value={value}
    onChange={v => { if (typeof v === 'number' && Number.isSafeInteger(v) && v >= 0 && v <= max) onChange(v); }}
    style={{ width: '100%' }} /></Field>;
}

function attempt<T>(action: () => T, success: (value: T) => void, onError: (message: string) => void) {
  try { success(action()); onError(''); }
  catch (error) { onError(error instanceof Error ? error.message : 'تعذر إكمال التجربة'); }
}

const initialDelivery = { price: 1200, fee: 400, cost: 250, included: 4, used: 3 };
function DeliveryStudy() {
  const [input, setInput] = useState(initialDelivery);
  const [subscription, setSubscription] = useState<ReturnType<typeof startDeliveryPlan> | null>(null);
  const [consent, setConsent] = useState(false);
  const [eligible, setEligible] = useState(true);
  const [day, setDay] = useState(0);
  const [error, setError] = useState('');
  const result = input.included > 0 ? estimateDelivery(input) : null;
  const fields: [keyof typeof input, string, number][] = [
    ['price', 'سعر الشهر', 1_000_000], ['fee', 'رسم التوصيل المعتاد', 1_000_000],
    ['cost', 'تكلفة التوصيل على المنصة', 1_000_000], ['included', 'التوصيلات المشمولة', 1000],
    ['used', 'التوصيلات المطلوبة خلال الشهر', 1000],
  ];
  function update(action: () => ReturnType<typeof startDeliveryPlan>) {
    attempt(action, setSubscription, setError);
  }
  return <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
    <Typography.Paragraph>خطة شهرية اختيارية لتوصيل طلبات مؤهلة عبر المنصة. تبقى الطلبات الزائدة برسومها المعتادة. التجديد يحتاج موافقة واضحة.</Typography.Paragraph>
    <div style={grid}>{fields.map(([key, label, max]) => <NumberField key={key} id={'delivery-' + key}
      label={label} max={max} value={input[key]} onChange={value => setInput(old => ({ ...old, [key]: value }))} />)}</div>
    {result ? <div style={grid}>
      <Card size="small"><Statistic title="التوصيلات المشمولة فعليًا" value={result.covered} /></Card>
      <Card size="small"><Statistic title={'توفير العميل (' + units + ')'} value={result.savings} /></Card>
      <Card size="small"><Statistic title={'هامش المنصة التقديري (' + units + ')'} value={result.margin} /></Card>
      <Card size="small"><Statistic title={'أقصى تكلفة للخطة (' + units + ')'} value={result.maximumCost} /></Card>
    </div> : <Alert type="warning" title="أدخل عددًا موجبًا للتوصيلات المشمولة" />}
    <Button onClick={() => setInput(initialDelivery)}>إعادة القيم المقترحة</Button>
    <Card size="small" title="تجربة دورة الاشتراك">
      <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
        <Typography.Text>تُحفظ شروط الخطة عند بدء التجربة لمدة 30 يومًا. الإلغاء يوقف التجديد عند نهاية المدة.</Typography.Text>
        {!subscription ? <>
          <Checkbox checked={consent} onChange={event => setConsent(event.target.checked)}>أوافق على شروط الخطة التجريبية</Checkbox>
          <Button type="primary" disabled={!consent || !result}
            onClick={() => update(() => startDeliveryPlan(input, consent, day))}>بدء الاشتراك التجريبي</Button>
        </> : <>
          <Typography.Text>اليوم {day} · {subscription.state === 'active' ? 'نشط' : 'الإلغاء مجدول'} ·
            {' '}{subscription.orders.length} من {subscription.plan.included} توصيلات</Typography.Text>
          <Checkbox checked={eligible} onChange={event => setEligible(event.target.checked)}>الطلب مؤهل لتوصيل المنصة</Checkbox>
          <Space wrap>
            <Button onClick={() => update(() => consumeDeliveryPlan(subscription, `order-${subscription.orders.length + 1}`, day, eligible))}>
              تجربة توصيل طلب
            </Button>
            <Button disabled={!subscription.orders.length}
              onClick={() => {
                const last = subscription.orders.at(-1);
                if (last) update(() => consumeDeliveryPlan(subscription, last, day, eligible));
              }}>
              إعادة إرسال الطلب الأخير
            </Button>
            <Button onClick={() => update(() => cancelDeliveryPlan(subscription, day))}>جدولة الإلغاء</Button>
            <Button onClick={() => setDay(subscription.endsDay)}>الانتقال إلى نهاية المدة</Button>
          </Space>
        </>}
        {error ? <Alert type="warning" showIcon title={error} /> : null}
        <Button onClick={() => { setSubscription(null); setConsent(false); setEligible(true); setDay(0); setError(''); }}>
          إعادة دورة الاشتراك
        </Button>
      </Space>
    </Card>
  </Space>;
}

const initialWheel = { spent: 0, draws: [] as { participant: string; prize: number }[] };
function WheelStudy() {
  const [budget, setBudget] = useState(1000);
  const [participants, setParticipants] = useState(100);
  const [participant, setParticipant] = useState('customer-1');
  const [roll, setRoll] = useState(0);
  const [wheel, setWheel] = useState(initialWheel);
  const [error, setError] = useState('');
  const estimate = estimateWheel(participants);
  function spin() {
    attempt(() => drawWheel(wheel, participant, roll, budget), next => {
      setWheel(next);
      const last = next.draws[next.draws.length - 1];
      if (last) setParticipant('customer-' + (next.draws.length + 1));
    }, setError);
  }
  function randomRoll() {
    const sample = new Uint32Array(1);
    const ceiling = Math.floor(0x1_0000_0000 / 10000) * 10000;
    do { crypto.getRandomValues(sample); } while ((sample[0] ?? ceiling) >= ceiling);
    setRoll((sample[0] ?? 0) % 10000);
  }
  return <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
    <Typography.Paragraph>عجلة مجانية بمشاركة واحدة لكل عميل في فترة التجربة. تُفحص الميزانية قبل السحب لتغطية أكبر جائزة محتملة. الجوائز هنا قيم افتراضية.</Typography.Paragraph>
    <div style={grid}>
      <NumberField id="wheel-budget" label={'ميزانية الجوائز (' + units + ')'} value={budget} max={1_000_000}
        onChange={value => { setBudget(value); setWheel(initialWheel); setError(''); }} />
      <NumberField id="wheel-participants" label="المشاركون المتوقعون" value={participants} max={1_000_000} onChange={setParticipants} />
      <Field id="wheel-participant" label="معرّف المشارك التجريبي"><Input id="wheel-participant" dir="ltr" value={participant}
        onChange={event => setParticipant(event.target.value)} maxLength={64} /></Field>
      <NumberField id="wheel-roll" label="رقم السحب من 0 إلى 9999" value={roll} max={9999} onChange={setRoll} />
    </div>
    <Typography.Text>الاحتمالات المقترحة {wheelPrizes.map((p, i) =>
      <span key={p.until}>{i ? ' · ' : ''}{p.amount} وحدة ({(p.until - (wheelPrizes[i - 1]?.until ?? 0)) / 100}٪)</span>)}</Typography.Text>
    <div style={grid}>
      <Card size="small"><Statistic title="التكلفة المتوقعة للمشاركات" value={estimate.expected} /></Card>
      <Card size="small"><Statistic title="أقصى تكلفة محتملة" value={estimate.maximum} /></Card>
    </div>
    {estimate.expected > budget ? <Alert type="warning" showIcon title="التكلفة المتوقعة تتجاوز ميزانية الجوائز" /> : null}
    <Space wrap><Button onClick={randomRoll}>توليد رقم تجريبي</Button><Button type="primary" onClick={spin}>إجراء سحب تجريبي</Button>
      <Button onClick={() => { setWheel(initialWheel); setParticipant('customer-1'); setRoll(0); setError(''); }}>إعادة التجربة</Button></Space>
    {error ? <Alert type="warning" showIcon title={error} /> : null}
    <div style={grid}><Card size="small"><Statistic title="عدد المشاركات" value={wheel.draws.length} /></Card>
      <Card size="small"><Statistic title={'المتبقي (' + units + ')'} value={budget - wheel.spent} /></Card></div>
    {wheel.draws.length ? <ul>{wheel.draws.map(draw => <li key={draw.participant}><bdi>{draw.participant}</bdi> · {draw.prize} وحدة</li>)}</ul> : null}
  </Space>;
}

const categoryLabels: Record<ListingCategory, string> = {
  goods: 'سلع', vehicles: 'مركبات', property: 'عقارات', services: 'خدمات',
};
const stateLabels: Record<Listing['state'], string> = {
  draft: 'مسودة', pending: 'بانتظار المراجعة', published: 'منشور تجريبيًا', rejected: 'معاد للتعديل', expired: 'منتهي',
};
function ClassifiedStudy() {
  const [title, setTitle] = useState('دراجة للبيع');
  const [city, setCity] = useState('الرياض');
  const [category, setCategory] = useState<ListingCategory>('goods');
  const [listing, setListing] = useState<Listing | null>(null);
  const [day, setDay] = useState(0);
  const [error, setError] = useState('');
  const editable = !listing || listing.state === 'draft' || listing.state === 'rejected';
  function save() {
    attempt(() => createListing({ title, city, category }, listing?.expiresDay ?? day + 7), setListing, setError);
  }
  function action(kind: ListingAction) {
    if (listing) attempt(() => changeListing(listing, kind, day), setListing, setError);
  }
  function reset() { setListing(null); setDay(0); setTitle('دراجة للبيع'); setCity('الرياض'); setCategory('goods'); setError(''); }
  return <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
    <Typography.Paragraph>إعلان مستقل عن سلة المتجر. يراجعه المشغّل قبل ظهوره، ويستقبل استفسارات حتى انتهاء المدة. لا تنشئ التجربة عملية شراء أو تنشر بيانات عامة.</Typography.Paragraph>
    <div style={grid}>
      <Field label="عنوان الإعلان" id="listing-title"><Input id="listing-title" value={title} disabled={!editable}
        maxLength={100} onChange={event => setTitle(event.target.value)} /></Field>
      <Field label="المدينة" id="listing-city"><Input id="listing-city" value={city} disabled={!editable}
        maxLength={60} onChange={event => setCity(event.target.value)} /></Field>
      <Field label="الفئة" id="listing-category"><Select id="listing-category" value={category} disabled={!editable}
        style={{ width: '100%' }} options={listingCategories.map(value => ({ value, label: categoryLabels[value] }))}
        onChange={setCategory} /></Field>
    </div>
    {listing ? <Card size="small" title={listing.title}>
      <Space orientation="vertical"><span>{stateLabels[listing.state]} · {categoryLabels[listing.category]} · {listing.city}</span>
        <span>اليوم {day} من 7 · الاستفسارات {listing.inquiries}</span></Space>
    </Card> : null}
    <Space wrap>
      {editable ? <Button type="primary" onClick={save}>حفظ المسودة</Button> : null}
      {listing?.state === 'draft' ? <Button onClick={() => action('submit')}>إرسال للمراجعة</Button> : null}
      {listing?.state === 'pending' ? <><Button type="primary" onClick={() => action('approve')}>قبول المشغّل</Button>
        <Button danger onClick={() => action('reject')}>إعادة للتعديل</Button></> : null}
      {listing?.state === 'published' && day < listing.expiresDay ? <Button onClick={() => action('inquire')}>إرسال استفسار تجريبي</Button> : null}
      {listing?.state === 'published' && day < listing.expiresDay ? <Button onClick={() => { setDay(listing.expiresDay); setError(''); }}>الانتقال إلى انتهاء المدة</Button> : null}
      {listing?.state === 'published' && day >= listing.expiresDay ? <Button onClick={() => action('expire')}>إنهاء الإعلان</Button> : null}
      <Button onClick={reset}>إعادة التجربة</Button>
    </Space>
    {error ? <Alert type="warning" showIcon title={error} /> : null}
  </Space>;
}

function IntelligenceStudy() {
  const [plan, setPlan] = useState({ monthlyFee: 500, subscribers: 10, requestsPerSubscriber: 20, maxRequestCost: 15 });
  const estimate = estimateIntelligencePlan(plan);
  const planFields: [keyof typeof plan, string, number][] = [
    ['monthlyFee', 'سعر الخطة الشهري المقترح', 1_000_000], ['subscribers', 'المشتركون المتوقعون', 10_000],
    ['requestsPerSubscriber', 'الطلبات لكل مشترك', 100], ['maxRequestCost', 'أقصى تكلفة للطلب', 10_000],
  ];
  const [limit, setLimit] = useState(100);
  const [budget, setBudget] = useState<Budget>(() => createBudget(100));
  const [id, setId] = useState('request-1');
  const [reservation, setReservation] = useState(40);
  const [actual, setActual] = useState(25);
  const [error, setError] = useState('');
  function update(action: () => Budget) { attempt(action, setBudget, setError); }
  function reset(value = limit) { setLimit(value); setBudget(createBudget(value)); setId('request-1'); setError(''); }
  return <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
    <Typography.Paragraph>اقتراح خطة مدفوعة اختيارية للمساعدة بالذكاء مع حد للطلبات. تبقى الوظائف الأساسية متاحة دونها. لا يجري الاتصال بأي نموذج أو تحصيل أي مبلغ.</Typography.Paragraph>
    <Card size="small" title="تقدير الخطة المدفوعة">
      <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
        <Typography.Text>جميع الأسعار والتكاليف بوحدات تجريبية. يوافق العميل على السعر والحدود قبل أي تفعيل فعلي.</Typography.Text>
        <div style={grid}>{planFields.map(([key, label, max]) => <NumberField key={key} id={`ai-plan-${key}`}
          label={label} max={max} value={plan[key]} onChange={value => {
            if (key !== 'requestsPerSubscriber' || value > 0) setPlan(old => ({ ...old, [key]: value }));
          }} />)}</div>
        <div style={grid}>
          <Card size="small"><Statistic title="الإيراد المقترح" value={estimate.revenue} /></Card>
          <Card size="small"><Statistic title="أقصى تكلفة للمزود" value={estimate.maximumCost} /></Card>
          <Card size="small"><Statistic title="الهامش قبل المصاريف الأخرى" value={estimate.contribution} /></Card>
        </div>
        <Button onClick={() => setPlan({ monthlyFee: 500, subscribers: 10, requestsPerSubscriber: 20, maxRequestCost: 15 })}>
          إعادة تقدير الخطة
        </Button>
      </Space>
    </Card>
    <Typography.Text strong>تجربة حجز تكلفة المزود</Typography.Text>
    <Typography.Text>عند غياب نتيجة المزود يبقى الحجز قائمًا حتى المطابقة.</Typography.Text>
    <div style={grid}>
      <NumberField id="ai-limit" label={'حد الميزانية (' + units + ')'} value={limit} max={1_000_000} onChange={reset} />
      <Field id="ai-id" label="معرّف الطلب"><Input id="ai-id" dir="ltr" maxLength={64} value={id}
        onChange={event => setId(event.target.value)} /></Field>
      <NumberField id="ai-reserve" label="أقصى تكلفة للطلب" value={reservation} max={1_000_000} onChange={setReservation} />
      <NumberField id="ai-actual" label="التكلفة المؤكدة عند المطابقة" value={actual} max={1_000_000} onChange={setActual} />
    </div>
    <Space wrap>
      <Button type="primary" onClick={() => update(() => reserveBudget(budget, id, reservation))}>حجز طلب</Button>
      <Button onClick={() => update(() => markUnknown(budget, id))}>تسجيل نتيجة مجهولة</Button>
      <Button onClick={() => update(() => settleBudget(budget, id, actual))}>مطابقة التكلفة</Button>
      <Button danger onClick={() => update(() => stopBudget(budget))}>إيقاف الطلبات الجديدة</Button>
      <Button onClick={() => reset()}>إعادة التجربة</Button>
    </Space>
    {error ? <Alert type="warning" showIcon title={error} /> : null}
    {budget.stopped ? <Alert type="warning" showIcon title="الطلبات الجديدة متوقفة" /> : null}
    <div style={grid}>
      <Card size="small"><Statistic title="المحجوز والمستهلك" value={budgetUsed(budget)} /></Card>
      <Card size="small"><Statistic title="الميزانية المتبقية" value={budget.limit - budgetUsed(budget)} /></Card>
    </div>
    {budget.requests.length ? <ul>{budget.requests.map(request => <li key={request.id}>
      <bdi>{request.id}</bdi> · {request.state === 'reserved' ? 'محجوز' : request.state === 'unknown' ? 'مجهول' : 'تمت المطابقة'}
      {' · '}{request.actual ?? request.reserved} وحدة
    </li>)}</ul> : null}
  </Space>;
}

export function FeatureFeasibilityPanel() {
  const [study, setStudy] = useState<'delivery' | 'wheel' | 'classified' | 'intelligence'>('delivery');
  return <section aria-label="دراسات الجدوى"><Space orientation="vertical" size="middle" style={{ width: '100%' }}>
    <Alert type="info" showIcon title="دراسات محلية تجريبية"
      description="تتغير القيم داخل هذه الصفحة فقط. لا تنشر التجارب عروضًا أو إعلانات، ولا تشغّل دفعًا أو مزود ذكاء." />
    <Radio.Group aria-label="نوع الدراسة" style={{ width: '100%' }} value={study} onChange={event => setStudy(event.target.value)}>
      <div style={grid}>
        <Radio value="delivery">اشتراك التوصيل</Radio>
        <Radio value="wheel">عجلة الجوائز</Radio>
        <Radio value="classified">الإعلانات المبوبة</Radio>
        <Radio value="intelligence">الذكاء المدفوع</Radio>
      </div>
    </Radio.Group>
    <div hidden={study !== 'delivery'}><DeliveryStudy /></div>
    <div hidden={study !== 'wheel'}><WheelStudy /></div>
    <div hidden={study !== 'classified'}><ClassifiedStudy /></div>
    <div hidden={study !== 'intelligence'}><IntelligenceStudy /></div>
  </Space></section>;
}

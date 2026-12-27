import { useState, type ReactNode } from 'react';
import type {Session} from '@bthwani/api-client';
import {DeliveryStudyPlans} from './DeliveryStudyPlans';
import {useNavigate} from 'react-router';
import { Alert, Button, Card, Checkbox, Input, InputNumber, Radio, Select, Space, Statistic, Typography, theme as antTheme } from 'antd';
import {
  budgetUsed, changeListing, createBudget, createListing, drawWheel, estimateDelivery, deliveryBreakEven, estimateWheel, estimateIntelligencePlan,
  cancelDeliveryPlan, renewDeliveryPlan, startDeliveryPlan, useDeliveryPlan as consumeDeliveryPlan,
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

const initialDelivery = { price: 1200, fee: 400, cost: 250, included: 4, used: 3, durationDays: 30, minimumSubtotal: 0 };
const studyStores = [
  { id: 'restaurant-1', label: 'مطعم تجريبي ١' },
  { id: 'restaurant-2', label: 'مطعم تجريبي ٢' },
  { id: 'store-1', label: 'متجر تجريبي ١' },
];
function DeliveryChart({first,second}:{first:typeof initialDelivery;second:typeof initialDelivery}){
  const {token}=antTheme.useToken();
  const count=Math.max(first.included,second.included);
  const estimates=[first,second].map(plan=>Array.from({length:count+1},(_,used)=>estimateDelivery({...plan,used})));
  const series=estimates.flatMap((values,index)=>[
    {id:index===0?'first-savings':'second-savings',color:index===0?token.colorPrimary:token.colorSuccess,
      label:index===0?'توفير الخطة الأولى':'توفير الخطة الثانية',dashed:false,values:values.map(v=>v.savings)},
    {id:index===0?'first-cost':'second-cost',color:index===0?token.colorPrimary:token.colorSuccess,
      label:index===0?'تكلفة الخطة الأولى':'تكلفة الخطة الثانية',dashed:true,values:values.map(v=>v.covered*(index===0?first.cost:second.cost))},
  ]);
  const all=series.flatMap(s=>s.values);
  const min=Math.min(0,...all),max=Math.max(0,...all);
  const x=(n:number)=>12+396*n/count;
  const y=(n:number)=>12+146*(max-n)/(max-min||1);
  return <Space orientation="vertical" style={{width:'100%'}}>
    <Typography.Text strong>توفير العميل وتكلفة المنصة حسب عدد التوصيلات</Typography.Text>
    <svg viewBox="0 0 420 170" role="img" aria-label="رسم صافي التوفير وتكلفة المنصة للخطة الأولى والثانية"
      style={{width:'100%',maxHeight:240}}>
      <line x1="12" x2="408" y1={y(0)} y2={y(0)} stroke={token.colorBorder} strokeDasharray="4 4"/>
      {series.map(s=><polyline key={s.id} fill="none" stroke={s.color} strokeWidth="2.5" strokeDasharray={s.dashed?'6 4':undefined}
        points={s.values.map((value,n)=>`${x(n)},${y(value)}`).join(' ')}/>)}
    </svg>
    <Typography.Text type="secondary">المحور الأفقي عدد التوصيلات من 0 إلى {count}، وخط الصفر يحدد التعادل. الخطوط المتقطعة تمثل التكلفة.</Typography.Text>
    <Space wrap>{series.map(s=><Typography.Text key={s.id}>
      <span style={{display:'inline-block',width:16,borderTop:`3px ${s.dashed?'dashed':'solid'} ${s.color}`,marginInlineEnd:6}}/>
      {s.label}
    </Typography.Text>)}</Space>
  </Space>;
}
function DeliveryStudy() {
  const [input, setInput] = useState(initialDelivery);
  const [comparison, setComparison] = useState(false);
  const [alternative, setAlternative] = useState({price:1800,included:6});
  const [stores, setStores] = useState<string[]>(['restaurant-1', 'store-1']);
  const [subscription, setSubscription] = useState<ReturnType<typeof startDeliveryPlan> | null>(null);
  const [consent, setConsent] = useState(false);
  const [renewalConsent, setRenewalConsent] = useState(false);
  const [renewalConfirmed, setRenewalConfirmed] = useState(false);
  const [eligible, setEligible] = useState(true);
  const [orderStore, setOrderStore] = useState('restaurant-1');
  const [subtotal, setSubtotal] = useState(500);
  const [preview, setPreview] = useState(false);
  const [day, setDay] = useState(0);
  const [error, setError] = useState('');
  const result = input.included > 0 ? estimateDelivery(input) : null;
  const fields: [keyof typeof input, string, number][] = [
    ['price', 'سعر الخطة التجريبي', 1_000_000], ['fee', 'رسم التوصيل المعتاد', 1_000_000],
    ['cost', 'تكلفة التوصيل على المنصة', 1_000_000], ['included', 'التوصيلات المشمولة', 1000],
    ['used', 'التوصيلات المطلوبة خلال المدة', 1000], ['durationDays', 'مدة الخطة بالأيام', 365],
    ['minimumSubtotal', 'الحد الأدنى لقيمة الطلب', 1_000_000],
  ];
  const validPlan = !!result && input.durationDays > 0 && stores.length > 0;
  function changePlan(action: () => void) {
    action(); setConsent(false); setRenewalConsent(false);
  }
  function update(action: () => ReturnType<typeof startDeliveryPlan>) {
    attempt(action, setSubscription, setError);
  }
  return <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
    <Typography.Paragraph>قارن خطة اختيارية لتوصيل طلبات متاجر محددة عبر المنصة. تبقى الطلبات غير المشمولة برسومها المعتادة. القيم والمتاجر هنا تجريبية.</Typography.Paragraph>
    <div style={{...grid, gridTemplateColumns:'repeat(auto-fit, minmax(min(100%, 240px), 1fr))'}}>{fields.map(([key, label, max]) => <NumberField key={key} id={'delivery-' + key}
      label={label} max={max} value={input[key]} onChange={value => changePlan(() => setInput(old => ({ ...old, [key]: value })))} />)}</div>
    <fieldset style={{ border: 0, padding: 0, margin: 0 }}>
      <legend>المتاجر المشمولة في التجربة</legend>
      <Space wrap>{studyStores.map(store => <Checkbox key={store.id} checked={stores.includes(store.id)}
        onChange={event => {
          const checked = event.target.checked;
          changePlan(() => setStores(old => checked ? [...old, store.id] : old.filter(id => id !== store.id)));
        }}>{store.label}</Checkbox>)}</Space>
    </fieldset>
    {input.durationDays===0||!stores.length?<Alert type="warning" showIcon
      title="حدد مدة موجبة ومتجرًا واحدًا على الأقل لبدء التجربة."/>:null}
    {result ? <div style={grid}>
      <Card size="small"><Statistic title="التوصيلات المشمولة فعليًا" value={result.covered} /></Card>
      <Card size="small"><Statistic title={'توفير العميل (' + units + ')'} value={result.savings} /></Card>
      <Card size="small"><Statistic title={'هامش المنصة التقديري (' + units + ')'} value={result.margin} /></Card>
      <Card size="small"><Statistic title={'أقصى تكلفة للخطة (' + units + ')'} value={result.maximumCost} /></Card>
    </div> : <Alert type="warning" title="أدخل عددًا موجبًا للتوصيلات المشمولة" />}
    <Button aria-expanded={comparison} onClick={()=>setComparison(value=>!value)}>
      {comparison?'إغلاق المقارنة':'مقارنة خطة تجريبية ثانية'}
    </Button>
    {comparison&&result?<Card size="small" title="مقارنة الخطط">
      <Space orientation="vertical" style={{width:'100%'}}>
        <Typography.Text>تستخدم الخطتان الرسم والتكلفة والمدة والطلب المتوقع نفسها.</Typography.Text>
        <div style={grid}>
          <NumberField label="سعر الخطة الثانية" id="alternative-price" value={alternative.price} max={1_000_000}
            onChange={price=>setAlternative(old=>({...old,price}))}/>
          <NumberField label="توصيلات الخطة الثانية" id="alternative-included" value={alternative.included} max={1000}
            onChange={included=>setAlternative(old=>({...old,included}))}/>
        </div>
        {alternative.included>0?([['الخطة الأولى',input],['الخطة الثانية',{...input,...alternative}]] as const).map(([label,plan])=>{
          const estimate=estimateDelivery(plan);
          const threshold=deliveryBreakEven(plan.price,plan.fee,plan.included);
          return <Card key={label} size="small" title={label}>
            <Typography.Text>التعادل للعميل {threshold===null?'غير ممكن ضمن الحد':threshold+' توصيلات'}</Typography.Text><br/>
            <Typography.Text>صافي التوفير {estimate.savings} · هامش المنصة {estimate.margin} · أقصى تكلفة {estimate.maximumCost} ({units})</Typography.Text>
          </Card>;
        }):<Alert type="warning" title="أدخل عددًا موجبًا لتوصيلات الخطة الثانية"/>}
        {alternative.included>0?<DeliveryChart first={input} second={{...input,...alternative}}/>:null}
      </Space>
    </Card>:null}
    <Space wrap>
      <Button onClick={() => changePlan(() => { setInput(initialDelivery); setStores(['restaurant-1', 'store-1']); })}>إعادة القيم المقترحة</Button>
      <Button aria-expanded={preview} onClick={() => setPreview(value => !value)}>{preview ? 'إغلاق معاينة العميل' : 'معاينة صفحة العميل'}</Button>
    </Space>
    {preview ? <Card size="small" title="معاينة صفحة العميل" >
      <Space orientation="vertical" size="small">
        <Alert type="info" title="معاينة داخلية فقط" description="هذه الخطة غير منشورة ولا يمكن الاشتراك بها." />
        <Typography.Title level={4} style={{ margin: 0 }}>اشتراك التوصيل</Typography.Title>
        <Typography.Text>{input.included} توصيلات خلال {input.durationDays} يومًا · {units} {input.price}</Typography.Text>
        <Typography.Text>الحد الأدنى للطلب {input.minimumSubtotal} {units}</Typography.Text>
        <Typography.Text>المتاجر المشمولة في المعاينة</Typography.Text>
        {stores.length ? <ul>{studyStores.filter(store => stores.includes(store.id)).map(store => <li key={store.id}>{store.label}</li>)}</ul>
          : <Typography.Text type="secondary">لم تُحدد متاجر.</Typography.Text>}
        <Typography.Text type="secondary">{renewalConsent
          ? 'التجديد في التجربة يحتاج تأكيد الشروط عند نهاية المدة.'
          : 'تنتهي الخطة التجريبية عند نهاية المدة دون تجديد.'}</Typography.Text>
      </Space>
    </Card> : null}
    <Card size="small" title="تجربة دورة الاشتراك">
      <Space orientation="vertical" size="middle" style={{ width: '100%' }}>
        <Typography.Text>تُحفظ شروط الخطة عند بدء التجربة. الإلغاء يوقف التجديد عند نهاية المدة.</Typography.Text>
        {!subscription ? <>
          <Checkbox checked={consent} onChange={event => setConsent(event.target.checked)}>أوافق على شروط الخطة التجريبية</Checkbox>
          <Checkbox checked={renewalConsent} onChange={event => setRenewalConsent(event.target.checked)}>السماح بتجربة التجديد عند انتهاء المدة</Checkbox>
          <Button type="primary" disabled={!consent || !validPlan}
            onClick={() => update(() => startDeliveryPlan({ ...input, storeIds: stores }, consent, day, renewalConsent))}>بدء الاشتراك التجريبي</Button>
        </> : <>
          <Typography.Text>اليوم {day} · {subscription.state === 'active' ? 'نشط' : 'الإلغاء مجدول'} ·
            {' '}{subscription.orders.length} من {subscription.plan.included} توصيلات</Typography.Text>
          <Checkbox checked={eligible} onChange={event => setEligible(event.target.checked)}>الطلب مؤهل لتوصيل المنصة</Checkbox>
          <Field label="متجر الطلب التجريبي" id="delivery-order-store">
            <Select id="delivery-order-store" value={orderStore} onChange={setOrderStore}
              options={studyStores.map(store => ({ value: store.id, label: store.label }))} style={{ width: '100%' }} />
          </Field>
          <NumberField label="قيمة الطلب التجريبي" id="delivery-order-subtotal" value={subtotal} max={1_000_000} onChange={setSubtotal} />
          {day >= subscription.endsDay && subscription.state === 'active' && subscription.renewalConsent ? <>
            <Checkbox checked={renewalConfirmed} onChange={event => setRenewalConfirmed(event.target.checked)}>أؤكد شروط التجديد التجريبي</Checkbox>
            <Button disabled={!renewalConfirmed} onClick={() => {
              update(() => renewDeliveryPlan(subscription, day, renewalConfirmed)); setRenewalConfirmed(false);
            }}>تجربة التجديد</Button>
          </> : null}
          <Space wrap>
            <Button onClick={() => update(() => consumeDeliveryPlan(subscription, `order-${subscription.orders.length + 1}`, day, eligible,
              { storeId: orderStore, subtotal }))}>
              تجربة توصيل طلب
            </Button>
            <Button disabled={!subscription.orders.length}
              onClick={() => {
                const last = subscription.orders.at(-1);
                if (last) update(() => consumeDeliveryPlan(subscription, last, day, eligible, { storeId: orderStore, subtotal }));
              }}>
              إعادة إرسال الطلب الأخير
            </Button>
            <Button onClick={() => update(() => cancelDeliveryPlan(subscription, day))}>جدولة الإلغاء</Button>
            <Button onClick={() => setDay(subscription.endsDay)}>الانتقال إلى نهاية المدة</Button>
          </Space>
        </>}
        {error ? <Alert type="warning" showIcon title={error} /> : null}
        <Button onClick={() => { setSubscription(null); setConsent(false); setRenewalConsent(false); setRenewalConfirmed(false);
          setEligible(true); setOrderStore('restaurant-1'); setSubtotal(500); setDay(0); setError(''); }}>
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
  function spin(value=roll) {
    attempt(() => drawWheel(wheel, participant, value, budget), next => {
      setWheel(next);
      const last = next.draws[next.draws.length - 1];
      if (last) setParticipant('customer-' + (next.draws.length + 1));
    }, setError);
  }
  function randomRoll() {
    const sample = new Uint32Array(1);
    const ceiling = Math.floor(0x1_0000_0000 / 10000) * 10000;
    do { crypto.getRandomValues(sample); } while ((sample[0] ?? ceiling) >= ceiling);
    const value=(sample[0] ?? 0) % 10000;
    setRoll(value);
    return value;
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
    <Space wrap><Button onClick={randomRoll}>توليد رقم تجريبي</Button><Button type="primary" onClick={()=>spin()}>إجراء سحب تجريبي</Button>
      <Button onClick={()=>spin(randomRoll())}>سحب عشوائي تجريبي</Button>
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

export function DeliverySubscriptionStudy({session}:{session:Session}) {
  return <section aria-label="اشتراكات التوصيل"><Space orientation="vertical" size="middle" style={{width:'100%'}}>
    <Alert type="info" showIcon title="دراسة اشتراك التوصيل"
      description="هذه تجربة محلية ببيانات افتراضية دون دفع حقيقي." />
    <DeliveryStudyPlans session={session}/>
    <DeliveryStudy/>
  </Space></section>;
}

export function FeatureFeasibilityPanel() {
  const navigate=useNavigate();
  const [study, setStudy] = useState<'wheel' | 'classified' | 'intelligence'>('wheel');
  return <section aria-label="دراسات الجدوى"><Space orientation="vertical" size="middle" style={{ width: '100%' }}>
    <Alert type="info" showIcon title="دراسات محلية تجريبية"
      description="تتغير القيم داخل هذه الصفحة فقط. لا تنشر التجارب عروضًا أو إعلانات، ولا تشغّل دفعًا أو مزود ذكاء." />
    <Radio.Group aria-label="نوع الدراسة" style={{ width: '100%' }} value={study} onChange={event => setStudy(event.target.value)}>
      <div style={grid}>
        <Radio value="wheel">عجلة الجوائز</Radio>
        <Radio value="classified">الإعلانات المبوبة</Radio>
        <Radio value="intelligence">الذكاء المدفوع</Radio>
      </div>
    </Radio.Group>
    <Button onClick={()=>navigate('/delivery-subscriptions')}>فتح اشتراكات التوصيل في التسويق</Button>
    <div hidden={study !== 'wheel'}><WheelStudy /></div>
    <div hidden={study !== 'classified'}><ClassifiedStudy /></div>
    <div hidden={study !== 'intelligence'}><IntelligenceStudy /></div>
  </Space></section>;
}
